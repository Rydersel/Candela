import Foundation
import os

/// Whether the tap watchdog's ping can be delivered. While the screens sleep, the
/// screen is locked or the session is switched out, the system drops the ping,
/// so the watchdog is blind and the active tap must not be left running.
struct TapDeliveryState: Sendable, Equatable {
  enum Signal: Sendable, Hashable {
    case screensSlept, screensWoke
    case locked, unlocked
    case sessionResigned, sessionActivated

    /// The person is back: the moment a held recovery launch arms again.
    var isReturn: Bool { self == .screensWoke || self == .unlocked || self == .sessionActivated }
  }

  enum Transition: Sendable, Equatable {
    case suspended, resumed
  }

  /// One polled reading of the three flags. nil is unknown and keeps the flag
  /// as the notifications left it: a reading may only move a flag on evidence.
  struct Reading: Sendable, Equatable {
    var screensAsleep: Bool?
    var locked: Bool?
    var sessionInactive: Bool?

    /// A missing or malformed session must never authorize a manual retry.
    var activeSession: Bool { locked == false && sessionInactive == false }

    /// `session` is `CGSessionCopyCurrentDictionary`, nil when unreadable.
    /// `displaysAsleep` is `CGDisplayIsAsleep` per online display [MEASURED
    /// 2026-12-15: all three physical displays read asleep during OS display
    /// sleep, four runs, and awake after]. A display that never reports sleep
    /// (virtual, wireless) makes a mixed reading, which proves nothing.
    init(session: [String: Any]?, displaysAsleep: [Bool]) {
      if let session {
        // [MEASURED 2026-12-15] The key is present only while locked.
        if let value = session["CGSSessionScreenIsLocked"] {
          locked = value as? Bool
        } else if session["kCGSSessionOnConsoleKey"] as? Bool == true {
          locked = false
        }
        sessionInactive = (session["kCGSSessionOnConsoleKey"] as? Bool).map { !$0 }
      }
      if !displaysAsleep.isEmpty {
        if displaysAsleep.allSatisfy({ $0 }) { screensAsleep = true }
        if displaysAsleep.allSatisfy({ !$0 }) { screensAsleep = false }
      }
    }
  }

  enum SuspensionRelease: Sendable, Equatable {
    case releaseQuietly, relaunch
  }

  /// Releasing the tap does not clear an established wedge, and nothing watches
  /// once it is released, so the release is quiet only on proof that input is
  /// flowing: a ping answered and none outstanding. In the post-resume grace the
  /// prober posts no ping, so "none outstanding" proves nothing there.
  /// Otherwise the process relaunches, and the new one starts suspended.
  static func onSuspension(pingConfirmed: Bool, pingOutstanding: Bool) -> SuspensionRelease {
    pingConfirmed && !pingOutstanding ? .releaseQuietly : .relaunch
  }

  /// After a resume, how long the prober holds its ping: delivery is not proven
  /// to come back at the notification itself.
  static let resumeGrace: TimeInterval = 10

  private(set) var screensAsleep: Bool
  private(set) var locked: Bool
  private(set) var sessionInactive: Bool
  private(set) var resumedAt: Date?
  private(set) var signalCount: UInt64 = 0

  init(screensAsleep: Bool = false, locked: Bool = false, sessionInactive: Bool = false) {
    self.screensAsleep = screensAsleep
    self.locked = locked
    self.sessionInactive = sessionInactive
  }

  var suspended: Bool { screensAsleep || locked || sessionInactive }

  /// Open, and past the grace in which delivery may still be catching up.
  func settled(at now: Date) -> Bool {
    guard !suspended else { return false }
    return resumedAt.map { now.timeIntervalSince($0) >= Self.resumeGrace } ?? true
  }

  @discardableResult
  mutating func note(_ signal: Signal, at now: Date) -> Transition? {
    signalCount &+= 1
    var next = (screensAsleep, locked, sessionInactive)
    switch signal {
    case .screensSlept: next.0 = true
    case .screensWoke: next.0 = false
    case .locked: next.1 = true
    case .unlocked: next.1 = false
    case .sessionResigned: next.2 = true
    case .sessionActivated: next.2 = false
    }
    return reconcile(screensAsleep: next.0, locked: next.1, sessionInactive: next.2, at: now)
  }

  /// Corrects the flags from a polled reading, so a missed notification cannot
  /// leave the gate suspended for good.
  @discardableResult
  mutating func reconcile(_ reading: Reading, at now: Date) -> Transition? {
    reconcile(
      screensAsleep: reading.screensAsleep, locked: reading.locked,
      sessionInactive: reading.sessionInactive, at: now)
  }

  @discardableResult
  mutating func reconcile(
    screensAsleep: Bool?, locked: Bool?, sessionInactive: Bool?, at now: Date
  ) -> Transition? {
    let wasSuspended = suspended
    if let screensAsleep { self.screensAsleep = screensAsleep }
    if let locked { self.locked = locked }
    if let sessionInactive { self.sessionInactive = sessionInactive }
    switch (wasSuspended, suspended) {
    case (false, true): return .suspended
    case (true, false): resumedAt = now; return .resumed
    default: return nil
    }
  }
}

/// Written by the app's observers on any thread, read by the watchdog's prober.
final class TapDeliveryGate: Sendable {
  private let state = OSAllocatedUnfairLock(initialState: TapDeliveryState())
  private let pingConfirmed = OSAllocatedUnfairLock(initialState: false)

  var snapshot: TapDeliveryState { state.withLock { $0 } }

  /// Whether any tap in this process has had a ping delivered. The tap is
  /// rebuilt at every resume, so its own record starts empty each time.
  var pingEverConfirmed: Bool { pingConfirmed.withLock { $0 } }

  func notePingConfirmed() {
    pingConfirmed.withLock { $0 = true }
  }

  func note(_ signal: TapDeliveryState.Signal, at now: Date = Date()) -> TapDeliveryState.Transition? {
    log(state.withLock { $0.note(signal, at: now) }, cause: String(describing: signal))
  }

  /// A lock or sleep notification arriving during a system query wins
  /// over the older sample. Never hold the watchdog lock across that query.
  func reconcile(_ reading: TapDeliveryState.Reading, since signalCount: UInt64,
                 at now: Date = Date()) -> TapDeliveryState.Transition? {
    log(state.withLock {
      guard $0.signalCount == signalCount else { return nil }
      return $0.reconcile(reading, at: now)
    }, cause: "reconcile")
  }

  private func log(_ transition: TapDeliveryState.Transition?, cause: String) -> TapDeliveryState.Transition? {
    if let transition {
      MediaKeyEventTap.watchdogLog.notice(
        "ping delivery \(String(describing: transition), privacy: .public) on \(cause, privacy: .public)"
      )
    }
    return transition
  }
}
