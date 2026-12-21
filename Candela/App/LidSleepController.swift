import CandelaKit
import Foundation
import IOKit
import Observation
import os
import ServiceManagement

@MainActor @Observable
final class LidSleepController {
  enum SetupState: String, Equatable { case checking, needsSetup, needsApproval, needsUpdate, ready, unavailable }
  enum Request { case status, start(Date), stop, automation(Date?, renewing: Bool) }
  enum Feedback { case started(Date), failed(String) }

  typealias Reply = @MainActor @Sendable (LidSleepStatus) -> Void

  private struct StartIntent {
    let id = UUID()
    let keepAwake: KeepAwake
    let seconds: TimeInterval

    // Setup may stay open while the user shortens the timer.
    @MainActor var deadline: Date {
      keepAwake.expiresAt ?? Date().addingTimeInterval(seconds)
    }
  }

  static let defaultDuration = KeepAwakeDuration.oneHour
  static let helperService = SMAppService.daemon(plistName: LidSleepIPC.plistName)
  private static let log = Logger(subsystem: "com.rydersel.Candela", category: "LidSleep")

  private(set) var setupState: SetupState = .checking
  private(set) var deadline: Date?
  private(set) var needsApproval = false
  private(set) var isBusy = false
  private(set) var isRestoring = false
  private(set) var errorMessage: String?

  var isOn: Bool { deadline != nil || isRestoring }

  @ObservationIgnored private let serviceStatus: () -> SMAppService.Status
  @ObservationIgnored private let confirmSetup: @MainActor () async -> Bool
  @ObservationIgnored private let confirmAutomation: @MainActor (Bool) async -> Bool
  @ObservationIgnored private let unregister: @MainActor () async throws -> Void
  @ObservationIgnored private let openAutomationApproval: @MainActor (@escaping @MainActor (Bool) -> Void) -> Void
  @ObservationIgnored private let register: () throws -> Void
  @ObservationIgnored private let openApprovalSettings: @MainActor (@escaping @MainActor (Bool) -> Void) -> Void
  @ObservationIgnored private let showFeedback: @MainActor (Feedback) -> Void
  @ObservationIgnored private let send: @MainActor (Request, @escaping Reply) -> Void
  @ObservationIgnored private var pendingStart: StartIntent?
  @ObservationIgnored private var menuTimer: Timer?
  @ObservationIgnored private var operation = 0

  init(serviceStatus: @escaping () -> SMAppService.Status,
       confirmSetup: @escaping @MainActor () async -> Bool = { false },
       confirmAutomation: @escaping @MainActor (Bool) async -> Bool = { _ in false },
       unregister: @escaping @MainActor () async throws -> Void = {},
       openAutomationApproval: @escaping @MainActor (@escaping @MainActor (Bool) -> Void) -> Void = { _ in },
       register: @escaping () throws -> Void,
       openApprovalSettings: @escaping @MainActor (@escaping @MainActor (Bool) -> Void) -> Void = { _ in },
       showFeedback: @escaping @MainActor (Feedback) -> Void = { _ in },
       send: @escaping @MainActor (Request, @escaping Reply) -> Void) {
    self.serviceStatus = serviceStatus
    self.confirmSetup = confirmSetup
    self.confirmAutomation = confirmAutomation
    self.unregister = unregister
    self.openAutomationApproval = openAutomationApproval
    self.register = register
    self.openApprovalSettings = openApprovalSettings
    self.showFeedback = showFeedback
    self.send = send
  }

  var automationAvailable: Bool { setupState == .ready && serviceStatus() == .enabled }

  private func inspectRegistration() -> Bool {
    let status = serviceStatus()
    let approvalRequired = status == .requiresApproval
    if needsApproval != approvalRequired { needsApproval = approvalRequired }
    switch status {
    case .enabled: return true
    case .notRegistered, .notFound: setupState = .needsSetup
    case .requiresApproval: setupState = .needsApproval
    default: setupState = .unavailable
    }
    return false
  }

  private func inspectHelper(_ result: LidSleepStatus) {
    let state: SetupState = result.failure != nil ? .unavailable : (result.supportsAutomation ? .ready : .needsUpdate)
    if setupState != state { setupState = state }
  }

  private func queryStatus() async -> LidSleepStatus {
    await withCheckedContinuation { continuation in
      send(.status) { continuation.resume(returning: $0) }
    }
  }

  /// Read-only check. Registration alone cannot establish that the running
  /// daemon understands leases. Never start a manual hold from Settings.
  func checkSetup() async {
    guard !isBusy, inspectRegistration() else { return }
    let revision = operation
    let result = await queryStatus()
    guard revision == operation, !isBusy, inspectRegistration() else { return }
    inspectHelper(result)
  }

  /// Only an explicit Settings action may replace an existing daemon. Recheck
  /// after confirmation since a manual session could have started meanwhile.
  func setupForAutomation() async {
    guard !isBusy else { return }
    guard pendingStart == nil else {
      errorMessage = "Finish the Keep Awake setup from Candela’s menu first."
      return
    }
    let requestedUpdate = setupState == .needsUpdate
    isBusy = true
    operation += 1
    errorMessage = nil
    defer { isBusy = false }

    if inspectRegistration() {
      inspectHelper(await queryStatus())
      guard requestedUpdate, setupState == .needsUpdate else { return }
    }
    if setupState == .needsSetup || setupState == .needsUpdate {
      let updating = setupState == .needsUpdate
      guard await confirmAutomation(updating) else { return }
      if updating {
        guard inspectRegistration() else { return }
        let result = await queryStatus()
        inspectHelper(result)
        guard setupState == .needsUpdate else { return }
        guard result.deadline == nil, !isRestoring else {
          errorMessage = "End lid-closed Keep Awake before updating the helper."
          return
        }
        do {
          // The async API waits for the old daemon to terminate.
          try await unregister()
        } catch {
          errorMessage = "Candela couldn’t remove the previous helper. Try again."
          _ = inspectRegistration()
          return
        }
      }
      do {
        try register()
      } catch {
        let failure = error as NSError
        Self.log.error("Helper registration failed: \(failure.domain, privacy: .public) \(failure.code)")
        let status = serviceStatus()
        // During replacement macOS can still report the old item as disabled
        // immediately after the asynchronous unregister completes. Retry that
        // transition once. Never retry a denial or a pending approval.
        if updating, failure.code == 1, status == .notRegistered || status == .notFound {
          try? await Task.sleep(for: .seconds(1))
          let current = serviceStatus()
          if !Task.isCancelled, current == .notRegistered || current == .notFound {
            do {
              try register()
            } catch {
              let retry = error as NSError
              Self.log.error("Helper update retry failed: \(retry.domain, privacy: .public) \(retry.code)")
            }
          }
        }
        let final = serviceStatus()
        if final != .enabled && final != .requiresApproval {
          errorMessage = "Candela couldn’t set up the helper. Keep your lid open and try Set Up Helper again."
        }
      }
      if inspectRegistration() {
        inspectHelper(await queryStatus())
        return
      }
    }
    if setupState == .needsApproval {
      openAutomationApproval { [weak self] _ in
        Task { await self?.checkSetup() }
      }
    }
  }

  /// Noninteractive requests can never register, upgrade or start a manual hold.
  func automation(until deadline: Date?, renewing: Bool) async -> LidSleepStatus {
    guard automationAvailable else { return LidSleepStatus(failure: .unavailable) }
    return await withCheckedContinuation { continuation in
      send(.automation(deadline, renewing: renewing)) { continuation.resume(returning: $0) }
    }
  }

  /// Query the helper without refreshing the menu or starting a display hold.
  /// A missing reply must never be reported as permission to assume sleep.
  func manualStatus() async -> Bool? {
    guard !isBusy else { return nil }
    guard serviceStatus() == .enabled else { return isOn ? nil : false }
    let result = await queryStatus()
    guard result.failure == nil else { return nil }
    return result.deadline.map { $0 > Date() } ?? false
  }

  static var isLidClosed: Bool? {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != IO_OBJECT_NULL else { return nil }
    defer { IOObjectRelease(root) }
    return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)?
      .takeRetainedValue() as? Bool
  }

  static func forThisMac() -> LidSleepController? {
    guard isLidClosed != nil else { return nil }
    let service = helperService
    let feedbackWindow = ShortcutFeedbackWindow()
    return LidSleepController(
      serviceStatus: { service.status }, confirmSetup: LidSleepSetup.confirm,
      confirmAutomation: { await LidSleepSetup.confirmAutomation(updating: $0) },
      unregister: { try await SMAppService.daemon(plistName: LidSleepIPC.plistName).unregister() },
      openAutomationApproval: { finish in
        PermissionGuide.shared.show(.backgroundActivity, startsHold: false, onFinish: finish)
      },
      register: { try service.register() },
      openApprovalSettings: { finish in
        PermissionGuide.shared.show(.backgroundActivity, onFinish: finish)
      },
      showFeedback: { feedback in
        let message: String
        switch feedback {
        case .started(let deadline):
          message = "Your Mac will stay awake until \(CompactEndTimeText.string(deadline))."
        case .failed(let error):
          message = error
        }
        feedbackWindow.show(message, on: nil, placement: .bottomTrailing)
      },
      send: Self.sendRequest)
  }

  /// Manual setup starts from the menu’s lid switch.
  private func prepareToStart(_ initialStatus: SMAppService.Status) async -> Bool {
    var status = initialStatus
    Self.log.info("Preparing lid-closed Keep Awake, helper status \(status.rawValue)")
    // Service Management can report a missing record before this bundle has
    // registered its embedded daemon. Both statuses need first-use setup.
    if status == .notRegistered || status == .notFound {
      isBusy = true
      defer { isBusy = false }
      guard await confirmSetup() else { return false }
      do {
        try register()
        status = serviceStatus()
      } catch {
        status = serviceStatus()
        if status != .requiresApproval && status != .enabled {
          let failure = error as NSError
          Self.log.error("Lid sleep helper registration failed: \(failure.domain, privacy: .public) \(failure.code)")
          errorMessage = "Candela couldn’t set up lid-closed Keep Awake. Try again."
          return false
        }
      }
    }
    needsApproval = status == .requiresApproval
    if status == .enabled { return true }
    if needsApproval {
      showApprovalGuide()
    } else {
      errorMessage = "The background helper is unavailable. Try opening Candela again."
    }
    return false
  }

  func setIncluded(
    _ included: Bool, keepAwake: KeepAwake, duration: KeepAwakeDuration = .untilTurnedOff,
    closeForSetup: @MainActor () -> Void, completion: @escaping @MainActor () -> Void = {}
  ) {
    if !included { pendingStart = nil }
    guard !isBusy else { completion(); return }
    if included && isOn && needsApproval {
      // The existing timer may have ended while background activity was
      // disabled. Recover access without authorizing a new timer.
      closeForSetup()
      openAutomationApproval { [weak self, weak keepAwake] approved in
        guard approved, let keepAwake else { return }
        self?.refresh(keepAwake: keepAwake)
      }
      completion()
      return
    }
    guard included != isOn else { completion(); return }
    if !included {
      stop(completion: completion)
      return
    }

    let intent = StartIntent(keepAwake: keepAwake,
                             seconds: duration.seconds ?? Self.defaultDuration.seconds!)
    let status = serviceStatus()
    if status == .enabled {
      pendingStart = nil
      needsApproval = false
      activate(intent, completion: completion)
      return
    }

    errorMessage = nil
    pendingStart = intent
    closeForSetup()
    Task {
      guard pendingStart?.id == intent.id else { completion(); return }
      let ready = await prepareToStart(status)
      guard pendingStart?.id == intent.id else { completion(); return }
      if ready {
        pendingStart = nil
        activate(intent, completion: completion)
      } else {
        if !needsApproval { pendingStart = nil }
        if let errorMessage { showFeedback(.failed(errorMessage)) }
        completion()
      }
    }
  }

  private func showApprovalGuide() {
    guard let id = pendingStart?.id else { return }
    openApprovalSettings { [weak self] approved in
      guard let self, let intent = pendingStart, intent.id == id else { return }
      pendingStart = nil
      guard approved, serviceStatus() == .enabled else { return }
      needsApproval = false
      activate(intent, completion: {})
    }
  }

  private func activate(_ intent: StartIntent, completion: @escaping @MainActor () -> Void) {
    start(until: intent.deadline, keepAwake: intent.keepAwake) { error in
      if let error {
        self.showFeedback(.failed(error))
      } else if let deadline = self.deadline {
        self.showFeedback(.started(deadline))
      }
      completion()
    }
  }

  func beginWatchingMenu(keepAwake: KeepAwake) {
    refresh(keepAwake: keepAwake)
    guard menuTimer == nil else { return }
    let timer = Timer(timeInterval: 2, repeats: true) { [weak self, weak keepAwake] _ in
      MainActor.assumeIsolated {
        guard let self, let keepAwake, self.isOn else { return }
        self.refresh(keepAwake: keepAwake)
      }
    }
    menuTimer = timer
    RunLoop.main.add(timer, forMode: .common)
    RunLoop.main.add(timer, forMode: .eventTracking)
  }

  func endWatchingMenu() {
    menuTimer?.invalidate()
    menuTimer = nil
  }

  func refresh(keepAwake: KeepAwake) {
    guard !isBusy else { return }
    guard inspectRegistration() else { return }

    operation += 1
    let revision = operation
    send(.status) { [weak self] result in
      guard let self, revision == operation else { return }
      inspectHelper(result)
      if let message = update(from: result), errorMessage != message { errorMessage = message }
      if let deadline = result.deadline, keepAwake.expiresAt != deadline {
        // The helper can still be holding a session when Candela relaunches.
        _ = KeepAwakeDuration.start(keepAwake, until: deadline)
      }
    }
  }

  func start(until deadline: Date, keepAwake: KeepAwake) async -> String? {
    await withCheckedContinuation { continuation in
      start(until: deadline, keepAwake: keepAwake) { continuation.resume(returning: $0) }
    }
  }

  func start(until deadline: Date, keepAwake: KeepAwake, completion: @escaping @MainActor (String?) -> Void) {
    guard TimedControlDeadline.isValid(deadline, now: Date()) else {
      completion("Choose a future time within the next year.")
      return
    }
    perform(.start(deadline)) { error in
      if let error {
        self.errorMessage = error
        completion(error)
      } else if KeepAwakeDuration.start(keepAwake, until: deadline) {
        completion(nil)
      } else {
        self.stop {
          let error = self.errorMessage ?? "macOS couldn’t keep the display awake. Try again."
          self.errorMessage = error
          completion(error)
        }
      }
    }
  }

  func displayTimerExpired(_ hold: KeepAwake) {
    // Finishing setup after expiry must never start a new timer.
    pendingStart = nil
    if isOn { refresh(keepAwake: hold) }
  }

  func endKeepAwake(_ keepAwake: KeepAwake, completion: @escaping @MainActor () -> Void = {}) {
    pendingStart = nil
    // A status reply already in flight must not restart the display hold.
    operation += 1
    keepAwake.setOn(false)
    if isOn { stop(completion: completion) } else { completion() }
  }

  private func stop(completion: @escaping @MainActor () -> Void) {
    perform(.stop) { error in
      self.errorMessage = error
      completion()
    }
  }

  private func perform(_ request: Request, completion: @escaping @MainActor (String?) -> Void) {
    guard !isBusy else { completion("Wait for the current change to finish."); return }
    guard serviceStatus() == .enabled else {
      completion("Allow Candela in System Settings and try again.")
      return
    }
    operation += 1
    isBusy = true
    errorMessage = nil
    send(request) { result in
      let error = self.update(from: result)
      self.isBusy = false
      completion(error)
    }
  }

  private func update(from result: LidSleepStatus) -> String? {
    if result.failure != .unavailable {
      if deadline != result.deadline { deadline = result.deadline }
      let restoring = result.failure == .restoreFailed
      if isRestoring != restoring { isRestoring = restoring }
      if result.failure == nil, errorMessage != nil { errorMessage = nil }
    }
    switch result.failure {
    case nil: return nil
    case .invalidDeadline: return "Choose a future time within the next year."
    case .alreadyDisabled: return "Sleep is already disabled outside Candela."
    case .startFailed: return "macOS couldn’t keep the Mac awake with the lid closed. Try again."
    case .restoreFailed: return "Candela couldn’t restore sleep yet. It will retry."
    case .unavailable: return "Candela couldn’t reach the background helper. Try again."
    }
  }

  private static func sendRequest(_ request: Request, reply: @escaping Reply) {
    let connection = NSXPCConnection(machServiceName: LidSleepIPC.serviceName, options: .privileged)
    connection.setCodeSigningRequirement(LidSleepIPC.helperRequirement)
    sendRequest(request, over: connection, reply: reply)
  }

  static func sendRequest(_ request: Request, over connection: NSXPCConnection, reply: @escaping Reply) {
    connection.remoteObjectInterface = NSXPCInterface(with: LidSleepService.self)
    connection.resume()
    var delivered = false
    let deliver: Reply = { result in
      guard !delivered else { return }
      delivered = true
      connection.invalidate()
      reply(result)
    }
    let finish: @Sendable (LidSleepStatus) -> Void = { result in
      PanelMenu.performDuringTracking { deliver(result) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
      deliver(LidSleepStatus(failure: .unavailable))
    }
    // XPC invokes errors on its own queue. Only the delivery block above
    // runs on the main actor, including when the helper is unreachable.
    let proxy = connection.remoteObjectProxyWithErrorHandler { @Sendable _ in
      finish(LidSleepStatus(failure: .unavailable))
    }
    guard let service = proxy as? LidSleepService else {
      finish(LidSleepStatus(failure: .unavailable))
      return
    }
    let response: @Sendable (Date?, Int) -> Void = { deadline, code in
      finish(LidSleepStatus.decode(deadline: deadline, code: code))
    }
    switch request {
    case .status: service.status(reply: response)
    case .start(let deadline): service.start(until: deadline, reply: response)
    case .stop: service.stop(reply: response)
    case .automation(let deadline, let renewing):
      service.automation(until: deadline, renewing: renewing, reply: response)
    }
  }
}
