import AppKit
import CandelaKit
import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import Observation
import os

/// Process-local holds, separate from the menu's Keep Awake switch. Each
/// assertion expires in powerd too, even if the app stops servicing timers.
@MainActor @Observable
final class AwakeSessions {
  struct Session: Codable, Identifiable, Sendable {
    let id: String
    let name: String
    let display: Bool
    let lidClosed: Bool
    let startedAt: Date
    let deadline: Date
    var endedAt: Date?
    var reason: String?
  }

  struct Power {
    enum Source: String { case ac, battery, ups, unknown }
    let source: Source
    var batteryPercent: Int?
    var isCharging: Bool?

    static func current() -> Self {
      guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let type = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue()
      else { return Power(source: .unknown) }
      let source: Source = switch type as String {
      case kIOPMACPowerKey: .ac
      case kIOPMBatteryPowerKey: .battery
      case kIOPMUPSPowerKey: .ups
      default: .unknown
      }
      var result = Power(source: source)
      guard let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
      else { return result }
      for item in sources {
        guard let info = IOPSGetPowerSourceDescription(blob, item)?.takeUnretainedValue() as? [String: Any],
              info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
        result.isCharging = info[kIOPSIsChargingKey] as? Bool
        if let charge = info[kIOPSCurrentCapacityKey] as? Int,
           let full = info[kIOPSMaxCapacityKey] as? Int,
           full > 0, (0...full).contains(charge) {
          result.batteryPercent = Int(100 * Double(charge) / Double(full))
        }
        break
      }
      return result
    }

    var supply: Supply {
      switch source {
      case .ac: .ac
      case .battery: batteryPercent.map(Supply.battery) ?? .unknown
      case .unknown, .ups: .unknown
      }
    }

    func status(lidClosed: Bool?) -> [String: Any] {
      ["source": source.rawValue, "batteryPercent": batteryPercent as Any? ?? NSNull(),
       "isCharging": isCharging as Any? ?? NSNull(), "lidClosed": lidClosed as Any? ?? NSNull()]
    }
  }

  enum Supply: Equatable {
    case ac, battery(Int), unknown

    static func current() -> Self { Power.current().supply }
  }

  private struct Hold {
    let assertion: IOPMAssertionID
    let expires: ContinuousClock.Instant
    let key: String?
    let duration: TimeInterval
    // The helper can approve a job while its caller is still suspended.
    // A retry with the same key can claim it too. Once a caller returns,
    // the session is independent of the connection.
    var pendingCallers: [@MainActor () -> Bool]?
  }

  private struct Lease {
    let deadline: Date
    let renewAt: ContinuousClock.Instant
    let expires: ContinuousClock.Instant
  }

  private(set) var active: [Session] = []
  private(set) var history: [Session] = []
  private(set) var errorMessage: String?
  var lidAvailable: Bool { lidSleep?.automationAvailable == true }

  private let lidSleep: LidSleepController?
  private let policy: () -> AutomationPolicy
  private let now: () -> Date
  private let clock: () -> ContinuousClock.Instant
  private let supply: () -> Supply
  private let acquire: (Bool, TimeInterval) -> IOPMAssertionID?
  private let release: (IOPMAssertionID) -> Void

  @ObservationIgnored private var holds: [String: Hold] = [:]
  @ObservationIgnored private var lease: Lease?
  @ObservationIgnored private var awaitingRelease: [Session] = []
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var busy = false
  @ObservationIgnored private var waiters: [@MainActor () -> Void] = []

  init(lidSleep: LidSleepController?, policy: @escaping () -> AutomationPolicy,
       now: @escaping () -> Date = Date.init,
       clock: @escaping () -> ContinuousClock.Instant = { .now },
       supply: @escaping () -> Supply = Supply.current,
       acquire: @escaping (Bool, TimeInterval) -> IOPMAssertionID? = AwakeSessions.makeAssertion,
       release: @escaping (IOPMAssertionID) -> Void = { IOPMAssertionRelease($0) }) {
    self.lidSleep = lidSleep
    self.policy = policy
    self.now = now
    self.clock = clock
    self.supply = supply
    self.acquire = acquire
    self.release = release
  }

  private nonisolated static func makeAssertion(display: Bool, seconds: TimeInterval) -> IOPMAssertionID? {
    var id: IOPMAssertionID = 0
    let type = display ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
    let result = IOPMAssertionCreateWithDescription(type as CFString, "Candela Automation" as CFString,
      nil, nil, nil, seconds, kIOPMAssertionTimeoutActionRelease as CFString, &id)
    return result == kIOReturnSuccess ? id : nil
  }

  // A helper reply may arrive while a nested menu loop is starving tasks.
  // Queue the changes themselves, never hand the gate to a suspended caller.
  private func serialized<T: Sendable>(
    _ change: @escaping @MainActor (@escaping @MainActor (T) -> Void) -> Void
  ) async -> T {
    await withCheckedContinuation { continuation in
      let run = { @MainActor [self] in
        change { result in
          self.leave()
          continuation.resume(returning: result)
        }
      }
      if busy { waiters.append(run) }
      else { busy = true; run() }
    }
  }

  private func leave() {
    if !waiters.isEmpty { return waiters.removeFirst()() }
    busy = false
    schedule()
  }

  private func schedule() {
    timer?.invalidate()
    timer = nil
    guard !active.isEmpty || lease != nil else { return }
    let next = active.map(\.deadline).min()
    let interval = min(5, max(0.01, next?.timeIntervalSince(now()) ?? 5))
    let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
      // Keep the whole tick on the tracking loop. Any ongoing change
      // reschedules the timer when its last helper request completes.
      MainActor.assumeIsolated {
        guard let self, !self.busy else { return }
        self.busy = true
        self.reconcile { self.leave() }
      }
    }
    self.timer = timer
    RunLoop.main.add(timer, forMode: .common)
    RunLoop.main.add(timer, forMode: .eventTracking)
  }

  private func denial(seconds: TimeInterval, display: Bool, lidClosed: Bool, power: Supply) -> AutomationError? {
    let limits = policy()
    guard limits.enabled, limits.awake, !display || limits.displayAwake,
          !lidClosed || limits.lidClosed else {
      return AutomationError("permission_denied", "Allow the requested Keep Awake options in Automation settings.")
    }
    guard seconds.isFinite, seconds > 0, seconds <= Double(limits.maxHours) * 3600,
          seconds <= TimedControlDeadline.maximumInterval else {
      return AutomationError("duration_limit", "Choose a positive duration within the maximum in Automation settings.")
    }
    if lidClosed && !lidAvailable {
      return AutomationError("lid_unavailable", "Check the background helper in Candela Settings → Automation on a MacBook.")
    }
    switch power {
    case .ac: return nil
    case .unknown: return AutomationError("power_unknown", "Candela couldn’t confirm the power source.")
    case .battery(let level):
      if limits.requireAC { return AutomationError("ac_required", "Connect your Mac to power.") }
      if level <= limits.minimumBattery {
        return AutomationError("low_battery", "The battery is at or below the limit in Automation settings.")
      }
      return nil
    }
  }

  func start(name: String, seconds: TimeInterval, display: Bool, lidClosed: Bool,
             key: String? = nil, isConnected: @escaping @MainActor () -> Bool = { true }) async throws -> Session {
    // A run-loop callback has no access to the original Task's cancellation.
    let cancelled = OSAllocatedUnfairLock(initialState: false)
    let result: Result<Session, Error> = await withTaskCancellationHandler {
      await serialized { [self] finish in
        reconcile { [self] in
          do {
            try begin(name: name, seconds: seconds, display: display, lidClosed: lidClosed, key: key,
                      connected: { !cancelled.withLock { $0 } && isConnected() }, finish: finish)
          } catch { finish(.failure(error)) }
        }
      }
    } onCancel: { cancelled.withLock { $0 = true } }
    let item = try result.get()
    // Menu tracking can delay this continuation past a timeout or a stop.
    guard !Task.isCancelled, isConnected() else {
      cancelled.withLock { $0 = true }
      if holds[item.id]?.pendingCallers != nil { await refresh() }
      throw AutomationError("interrupted", "The caller disconnected before Keep Awake could start.")
    }
    guard let hold = holds[item.id] else {
      throw AutomationError("interrupted", "The session ended during setup.")
    }
    guard item.deadline > now(), hold.expires > clock() else {
      await refresh()
      throw AutomationError("expired", "The session expired during setup.")
    }
    holds[item.id]?.pendingCallers = nil
    return item
  }

  private func begin(name: String, seconds: TimeInterval, display: Bool, lidClosed: Bool, key: String?,
                     connected: @escaping @MainActor () -> Bool,
                     finish: @escaping @MainActor (Result<Session, Error>) -> Void) throws {
    func checkCaller() throws {
      guard connected() else {
        throw AutomationError("interrupted", "The caller disconnected before Keep Awake could start.")
      }
    }
    // A prior job's helper request can outlast this client's timeout.
    try checkCaller()
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name.utf8.count <= 256,
          name.rangeOfCharacter(from: .controlCharacters) == nil,
          key.map({ !$0.isEmpty && $0.utf8.count <= 256 }) ?? true else {
      throw AutomationError("invalid_argument", "Use a short session name and a nonempty key if supplied.")
    }
    if let failure = denial(seconds: seconds, display: display, lidClosed: lidClosed, power: supply()) {
      throw failure
    }
    if lidClosed, lease != nil, !active.contains(where: \.lidClosed) {
      throw AutomationError("lid_unavailable", errorMessage ?? "Waiting for the previous lid hold to end.")
    }
    if let key, let item = active.first(where: { holds[$0.id]?.key == key }) {
      guard item.name == name, item.display == display, item.lidClosed == lidClosed,
            holds[item.id]?.duration == seconds else {
        throw AutomationError("key_conflict", "This key belongs to a different session.")
      }
      holds[item.id]?.pendingCallers?.append(connected)
      return finish(.success(item))
    }
    guard active.count < 64 else { throw AutomationError("session_limit", "End an active session first.") }
    let start = now()
    let expires = clock().advanced(by: .seconds(seconds))
    let item = Session(id: UUID().uuidString, name: name, display: display, lidClosed: lidClosed,
                       startedAt: start, deadline: start.addingTimeInterval(seconds))
    guard let assertion = acquire(display, seconds) else {
      throw AutomationError("assertion_failed", "macOS refused the Keep Awake request.")
    }
    func accept(_ failure: AutomationError?) {
      do {
        if let failure { throw failure }
        if lidClosed, let error = denial(seconds: seconds, display: display, lidClosed: true, power: supply()) {
          throw error
        }
        // Power management and the helper can both take time. Roll back
        // only this proposed hold. An idempotent retry returns above.
        try checkCaller()
        guard now() < item.deadline, clock() < expires else {
          throw AutomationError("expired", "The session expired during setup.")
        }
      } catch {
        release(assertion)
        if lidClosed { return reconcile { finish(.failure(error)) } }
        return finish(.failure(error))
      }
      holds[item.id] = Hold(assertion: assertion, expires: expires, key: key, duration: seconds,
                            pendingCallers: [connected])
      active.append(item)
      finish(.success(item))
    }
    if lidClosed { updateLease(adding: item, completion: accept) }
    else { accept(nil) }
  }

  func stop(id: String) async throws {
    let failure: AutomationError? = await serialized { [self] finish in
      if let item = active.first(where: { $0.id == id }) {
        end(item, reason: "Stopped")
      } else if !awaitingRelease.contains(where: { $0.id == id }) {
        if history.contains(where: { $0.id == id }) { return finish(nil) }
        return finish(AutomationError("not_found", "No active session has that ID."))
      }
      reconcile { [self] in
        if awaitingRelease.contains(where: { $0.id == id }) {
          return finish(AutomationError("lid_unavailable", errorMessage ?? "Waiting for lid-closed Keep Awake to end."))
        }
        finish(nil)
      }
    }
    if let failure { throw failure }
  }

  func stopAll() async {
    await serialized { [self] finish in
      for item in active { end(item, reason: "Stopped") }
      reconcile { finish(()) }
    }
  }

  func refresh() async {
    await serialized { [self] finish in reconcile { finish(()) } }
  }

  private func end(_ item: Session, reason: String) {
    guard let hold = holds.removeValue(forKey: item.id) else { return }
    release(hold.assertion)
    active.removeAll { $0.id == item.id }
    var finished = item
    finished.endedAt = now()
    finished.reason = reason
    if item.lidClosed { awaitingRelease.append(finished) }
    else { record(finished) }
  }

  private func record(_ finished: Session) {
    history.insert(finished, at: 0)
    if history.count > 20 { history.removeLast() }
  }

  private func reconcile(completion: @escaping @MainActor () -> Void) {
    if !active.isEmpty {
      let power = supply()
      for item in active {
        guard let hold = holds[item.id] else { continue }
        if item.deadline <= now() || hold.expires <= clock() {
          end(item, reason: "Expired")
        } else if let callers = hold.pendingCallers, !callers.contains(where: { $0() }) {
          end(item, reason: "Caller disconnected")
        } else if let failure = denial(seconds: hold.duration, display: item.display,
                                       lidClosed: item.lidClosed, power: power) {
          end(item, reason: failure.message)
        }
      }
    }
    func finish() {
      // Never acknowledge a stop from history before the helper has either
      // released the lease, shortened it for the remaining jobs, or timed out.
      if lease == nil || active.contains(where: \.lidClosed) {
        for item in awaitingRelease { record(item) }
        awaitingRelease.removeAll()
      }
      completion()
    }
    updateLease { [self] error in
      guard let error else { return finish() }
      let renewing = active.contains(where: \.lidClosed)
      for item in active where item.lidClosed { end(item, reason: error.localizedDescription) }
      errorMessage = error.localizedDescription
      guard renewing else { return finish() }
      // A lost renewal reply may still have extended the helper's lease.
      updateLease { [self] error in
        if let error { errorMessage = error.localizedDescription }
        finish()
      }
    }
  }

  private func updateLease(adding proposed: Session? = nil,
                           completion: @escaping @MainActor (AutomationError?) -> Void) {
    guard let lidSleep else { return completion(nil) }
    let latest = (active.filter(\.lidClosed).map(\.deadline) + [proposed?.deadline].compactMap { $0 }).max()
    let sent = clock()
    let sentAt = now()
    if let latest {
      if let lease, lease.deadline <= latest, sent < lease.renewAt,
         lease.deadline == latest || lease.deadline.timeIntervalSince(now()) > 25 { return completion(nil) }
    } else if lease == nil {
      return completion(nil)
    }
    lidSleep.automation(until: latest, renewing: lease != nil) { [self] result in
      completion(receiveLease(result, requested: latest, sent: sent, sentAt: sentAt))
    }
  }

  private func receiveLease(_ result: LidSleepStatus, requested latest: Date?,
                            sent: ContinuousClock.Instant, sentAt: Date) -> AutomationError? {
    guard result.failure == nil, (latest != nil) == (result.deadline != nil) else {
      if let latest, result.failure == .unavailable {
        // A timeout cannot tell whether the helper applied the request. Stop
        // conservatively even when the first start never got a reply.
        lease = Lease(deadline: latest, renewAt: sent,
                      expires: clock().advanced(by: .seconds(LidSleepIPC.leaseSeconds)))
      } else if latest == nil, result.failure == .unavailable, let lease, lease.expires <= clock() {
        self.lease = nil
        errorMessage = nil
        return nil
      }
      let message = switch result.failure {
      case .alreadyDisabled: "Sleep is already disabled outside Candela."
      case .restoreFailed: "Candela couldn’t restore sleep yet. The helper will retry."
      default: "Candela couldn’t confirm lid-closed Keep Awake. Check the background helper."
      }
      return AutomationError("lid_unavailable", message)
    }
    // Renew from send time, even if the wall clock moved back. A missed
    // release is bounded from reply time to allow for time spent in XPC.
    lease = result.deadline.map {
      let interval = max(1, min(20, $0.timeIntervalSince(sentAt) / 2))
      return Lease(deadline: $0, renewAt: sent.advanced(by: .seconds(interval)),
                   expires: clock().advanced(by: .seconds(LidSleepIPC.leaseSeconds)))
    }
    errorMessage = nil
    return nil
  }
}
