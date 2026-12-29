import CandelaKit
import Foundation
import ServiceManagement
import Testing

@MainActor
struct LidSleepControllerTests {
  @Test func missingHelperReturnsUnavailableOnTheMainActor() async {
    // Use a real XPC failure. A fake that replies inline on the main actor
    // would miss an isolation assertion in the error callback.
    let connection = NSXPCConnection(machServiceName: "com.rydersel.Candela.tests.\(UUID().uuidString)")
    let result: LidSleepStatus = await withCheckedContinuation { continuation in
      LidSleepController.sendRequest(.status, over: connection) { status in
        MainActor.preconditionIsolated()
        continuation.resume(returning: status)
      }
    }
    #expect(result.failure == .unavailable)
  }

  @Test func displayTimerExpiryRechecksTheLidWithoutOpeningTheMenu() {
    let rig = Rig()
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), lidSleep: rig.controller, keepAwake: rig.keepAwake)
    let end = Date().addingTimeInterval(60)
    rig.deadline = end
    rig.controller.refresh(keepAwake: model.keepAwake)
    #expect(model.isKeepAwakeOn)
    rig.deadline = nil
    model.keepAwake.expireIfNeeded(at: end)
    #expect(!model.isKeepAwakeOn)
    #expect(model.keepAwakeEndTime == nil)
  }

  @Test func approvalAfterRevocationRechecksTheExistingTimerWithoutRestartingIt() async throws {
    let rig = Rig()
    var approved = true
    var finish: (@MainActor (Bool) -> Void)?
    var reads = 0
    let controller = LidSleepController(
      serviceStatus: { approved ? .enabled : .requiresApproval },
      openAutomationApproval: { finish = $0 },
      register: { Issue.record("Already registered") },
      send: { request, reply in
        guard case .status = request else {
          Issue.record("Only read back the helper's current timer")
          return reply(LidSleepStatus(failure: .unavailable))
        }
        reads += 1
        reply(rig.response(to: request))
      })
    rig.deadline = Date().addingTimeInterval(1200)
    controller.refresh(keepAwake: rig.keepAwake)
    approved = false
    controller.refresh(keepAwake: rig.keepAwake)
    #expect(controller.needsApproval && controller.isOn)
    await controller.setIncluded(true, keepAwake: rig.keepAwake)
    let done = try #require(finish)
    rig.deadline = nil
    approved = true
    done(true)
    #expect(reads == 2)
    #expect(!controller.isOn && !controller.needsApproval)
  }

  @Test func statusWireFormatDistinguishesLegacyAndCurrentDaemons() {
    let deadline = Date().addingTimeInterval(25)
    let legacy = LidSleepStatus.decode(deadline: deadline, code: 0)
    #expect(!legacy.supportsAutomation)
    #expect(legacy.deadline == deadline)
    #expect(legacy.failure == nil)
    let current = LidSleepStatus.decode(deadline: deadline, code: LidSleepIPC.automationStatus)
    #expect(current.supportsAutomation)
    #expect(current.deadline == deadline)
    #expect(current.failure == nil)
    #expect(LidSleepStatus.decode(deadline: nil, code: -999).failure == .unavailable)
  }

  @Test func setupFromSettingsRegistersAndRequestsApprovalWithoutStartingAHold() async {
    var status = SMAppService.Status.notRegistered
    var steps: [String] = []
    let controller = LidSleepController(serviceStatus: { status },
      confirmAutomation: { updating in
        #expect(!updating)
        steps.append("confirm")
        return true
      }, unregister: { Issue.record("Initial setup must not unregister") },
      openAutomationApproval: { _ in steps.append("guide") },
      register: { steps.append("register"); status = .requiresApproval },
      send: { request, reply in
        guard case .status = request else {
          Issue.record("Setup must never start a hold")
          return reply(LidSleepStatus(failure: .unavailable))
        }
        reply(LidSleepStatus(supportsAutomation: true))
      })
    await controller.checkSetup()
    #expect(controller.setupState == .needsSetup)
    await controller.setupForAutomation()
    #expect(controller.setupState == .needsApproval)
    #expect(steps == ["confirm", "register", "guide"])
    status = .enabled
    await controller.checkSetup()
    #expect(controller.setupState == .ready)
    #expect(controller.automationAvailable)
    #expect(!controller.isOn)
  }

  @Test func registrationAloneDoesNotPermitAutomationOrAnAutomaticUpgrade() async {
    var steps: [String] = []
    var updated = false
    let controller = LidSleepController(serviceStatus: { .enabled },
      confirmAutomation: { updating in
        #expect(updating)
        steps.append("confirm")
        return true
      },
      unregister: { steps.append("unregister") },
      register: { steps.append("register"); updated = true },
      send: { request, reply in
        guard case .status = request else {
          Issue.record("Legacy helpers can only receive status checks during setup")
          return reply(LidSleepStatus(failure: .unavailable))
        }
        reply(LidSleepStatus(supportsAutomation: updated))
      })
    #expect(!controller.automationAvailable)
    await controller.checkSetup()
    #expect(controller.setupState == .needsUpdate)
    var refused: LidSleepStatus?
    controller.automation(until: Date().addingTimeInterval(60), renewing: false) { refused = $0 }
    #expect(refused?.failure == .unavailable)
    #expect(steps.isEmpty)
    await controller.setupForAutomation()
    #expect(steps == ["confirm", "unregister", "register"])
    #expect(controller.setupState == .ready)
    #expect(controller.automationAvailable)
    #expect(!controller.isOn)
  }

  @Test(arguments: [LidSleepStatus(deadline: Date().addingTimeInterval(120)),
                    LidSleepStatus(failure: .unavailable), LidSleepStatus(failure: .restoreFailed),
                    LidSleepStatus(supportsAutomation: true)])
  func updateRechecksTheManualHoldAndHelperAfterConfirmation(changed: LidSleepStatus) async {
    var result = LidSleepStatus()
    let controller = LidSleepController(serviceStatus: { .enabled },
      confirmAutomation: { _ in result = changed; return true },
      unregister: { Issue.record("Do not unregister after a changed status") },
      register: { Issue.record("Do not register after a changed status") },
      send: { _, reply in reply(result) })
    await controller.checkSetup()
    await controller.setupForAutomation()
    #expect(!controller.isOn)
    #expect(!controller.isBusy)
    if changed.deadline != nil { #expect(controller.errorMessage != nil) }
  }

  @Test func replacementRecoversFromARegistrationRaceWithoutRepeatingApproval() async {
    var status = SMAppService.Status.enabled
    var attempts = 0
    var confirmations = 0
    let controller = LidSleepController(serviceStatus: { status },
      confirmAutomation: { _ in confirmations += 1; return true },
      unregister: { status = .notRegistered },
      register: {
        attempts += 1
        if attempts == 1 { throw NSError(domain: NSPOSIXErrorDomain, code: 1) }
        status = .enabled
      },
      send: { _, reply in reply(LidSleepStatus(supportsAutomation: attempts == 2)) })
    await controller.checkSetup()
    await controller.setupForAutomation()
    #expect(attempts == 2)
    #expect(confirmations == 1)
    #expect(controller.automationAvailable)
    #expect(controller.errorMessage == nil)
    #expect(!controller.isOn)
  }

  @Test func replacementDoesNotRetryWhenApprovalIsPending() async {
    var status = SMAppService.Status.enabled
    var attempts = 0
    var guided = false
    let controller = LidSleepController(serviceStatus: { status },
      confirmAutomation: { _ in true },
      unregister: { status = .notRegistered },
      openAutomationApproval: { _ in guided = true },
      register: {
        attempts += 1
        status = .requiresApproval
        throw NSError(domain: NSPOSIXErrorDomain, code: 1)
      },
      send: { _, reply in reply(LidSleepStatus()) })
    await controller.checkSetup()
    await controller.setupForAutomation()
    #expect(attempts == 1)
    #expect(guided)
    #expect(!controller.automationAvailable)
  }

  @Test func cancelledUpdateLeavesTheLegacyHelperInPlace() async {
    let controller = LidSleepController(serviceStatus: { .enabled },
      confirmAutomation: { _ in false },
      unregister: { Issue.record("Cancelled update cannot unregister the helper") },
      register: { Issue.record("Cancelled update cannot re-register the helper") },
      send: { _, reply in reply(LidSleepStatus()) })
    await controller.checkSetup()
    await controller.setupForAutomation()
    #expect(controller.setupState == .needsUpdate)
    #expect(!controller.isBusy)
  }

  @Test func cancellingTheFirstUseExplanationDoesNotRegisterTheHelper() async {
    let rig = Rig()
    var explained = false
    let controller = LidSleepController(serviceStatus: { .notRegistered },
      confirmSetup: {
        explained = true
        return false
      },
      register: { Issue.record("Cancelled setup must not register the helper") },
      openApprovalSettings: { _ in Issue.record("Cancelled setup must not open System Settings") },
      send: { _, reply in
        Issue.record("Cancelled setup must not start a hold")
        reply(LidSleepStatus())
      })
    await controller.setIncluded(true, keepAwake: rig.keepAwake)
    #expect(explained)
    #expect(!controller.isOn)
    #expect(!rig.keepAwake.isOn)
  }

  @Test(arguments: [SMAppService.Status.notRegistered, .notFound])
  func confirmingSetupRegistersThenOpensApprovalSettings(initialStatus: SMAppService.Status) async {
    let rig = Rig()
    var registered = false
    var steps: [String] = []
    let controller = LidSleepController(serviceStatus: { registered ? .requiresApproval : initialStatus },
      confirmSetup: {
        steps.append("explanation")
        return true
      },
      register: {
        steps.append("register")
        registered = true
      },
      openApprovalSettings: { _ in steps.append("settings") },
      send: { _, reply in
        Issue.record("Candela must wait for approval before starting a hold")
        reply(LidSleepStatus())
      })
    await controller.setIncluded(true, keepAwake: rig.keepAwake)
    #expect(steps == ["explanation", "register", "settings"])
    #expect(controller.needsApproval)
    #expect(!rig.keepAwake.isOn)
  }

  @Test func retryingWhileApprovalIsPendingOpensSystemSettings() async {
    let rig = Rig()
    var openedSettings = false
    let controller = LidSleepController(serviceStatus: { .requiresApproval },
      confirmSetup: {
        Issue.record("An already registered helper does not need setup again")
        return false
      },
      register: { Issue.record("An already registered helper does not need registration again") },
      openApprovalSettings: { _ in openedSettings = true },
      send: { _, reply in
        Issue.record("The app must wait for macOS approval before starting a hold")
        reply(LidSleepStatus())
      })
    await controller.setIncluded(true, keepAwake: rig.keepAwake)
    #expect(openedSettings)
    #expect(controller.needsApproval)
    #expect(!rig.keepAwake.isOn)
  }

  @Test func approvalStartsTheOriginalHoldAndReportsItsDeadline() async throws {
    let rig = Rig()
    let deadline = Date().addingTimeInterval(1800)
    #expect(rig.keepAwake.start(until: deadline))
    var approved = false
    var finishApproval: (@MainActor (Bool) -> Void)?
    var announced: Date?
    let controller = LidSleepController(
      serviceStatus: { approved ? .enabled : .requiresApproval }, register: {},
      openApprovalSettings: { finishApproval = $0 },
      showFeedback: { feedback in
        if case .started(let deadline) = feedback { announced = deadline }
      },
      send: { request, reply in reply(rig.response(to: request)) })

    await controller.setIncluded(true, keepAwake: rig.keepAwake)
    #expect(rig.deadline == nil)
    approved = true
    let finish = try #require(finishApproval)
    finish(true)
    #expect(controller.isOn)
    #expect(rig.deadline == deadline)
    #expect(rig.keepAwake.expiresAt == deadline)
    #expect(announced == deadline)
  }

  @Test(arguments: [false, true])
  func approvalRespectsAShorterTimerChosenDuringSetup(expired: Bool) async throws {
    let rig = Rig()
    rig.keepAwake.start(for: 7200)
    var approved = false
    var finishApproval: (@MainActor (Bool) -> Void)?
    let controller = LidSleepController(
      serviceStatus: { approved ? .enabled : .requiresApproval }, register: {},
      openApprovalSettings: { finishApproval = $0 },
      send: { request, reply in reply(rig.response(to: request)) })

    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), lidSleep: controller, keepAwake: rig.keepAwake)
    await controller.setIncluded(true, keepAwake: model.keepAwake)
    rig.keepAwake.start(for: 900)
    let shortened = try #require(rig.keepAwake.expiresAt)
    if expired { model.keepAwake.expireIfNeeded(at: shortened) }
    approved = true
    let finish = try #require(finishApproval)
    finish(true)
    #expect(rig.keepAwake.expiresAt == (expired ? nil : shortened))
    #expect(rig.deadline == (expired ? nil : shortened))
  }

  @Test func dismissingTheApprovalGuideDiscardsThePendingHold() async throws {
    let rig = Rig()
    var approved = false
    var finishApproval: (@MainActor (Bool) -> Void)?
    let controller = LidSleepController(
      serviceStatus: { approved ? .enabled : .requiresApproval }, register: {},
      openApprovalSettings: { finishApproval = $0 },
      send: { request, reply in reply(rig.response(to: request)) })

    await controller.setIncluded(true, keepAwake: rig.keepAwake)
    let finish = try #require(finishApproval)
    finish(false)
    approved = true
    finish(true)
    #expect(rig.deadline == nil)
    #expect(!rig.keepAwake.isOn)
  }

  @Test func turningOffBeforeApprovalCancelsThePendingLidHold() async throws {
    let rig = Rig()
    rig.keepAwake.setOn(true)
    var approved = false
    var finishApproval: (@MainActor (Bool) -> Void)?
    let controller = LidSleepController(
      serviceStatus: { approved ? .enabled : .requiresApproval }, register: {},
      openApprovalSettings: { finishApproval = $0 },
      send: { request, reply in reply(rig.response(to: request)) })

    await controller.setIncluded(true, keepAwake: rig.keepAwake)
    let finish = try #require(finishApproval)
    await controller.endKeepAwake(rig.keepAwake)
    approved = true
    finish(true)
    #expect(rig.deadline == nil)
    #expect(!rig.keepAwake.isOn)
    #expect(!controller.isOn)
  }

  @Test func statusChecksTheHelperWithoutReinstatingTheDisplayHold() async {
    let rig = Rig()
    rig.deadline = Date().addingTimeInterval(60)
    #expect(await rig.controller.manualStatus() == true)
    #expect(!rig.keepAwake.isOn)
    #expect(!rig.controller.isOn)
    rig.deadline = Date().addingTimeInterval(-1)
    #expect(await rig.controller.manualStatus() == false)
    rig.deadline = nil
    #expect(await rig.controller.manualStatus() == false)
    let offline = LidSleepController(serviceStatus: { .enabled }, register: {},
      send: { _, reply in reply(LidSleepStatus(failure: .unavailable)) })
    #expect(await offline.manualStatus() == nil)
  }

  @Test func anApprovedToggleStartsInPlaceAndWaitsForTheHelperReply() throws {
    let rig = Rig()
    var replyFromHelper: LidSleepController.Reply?
    var requestedDeadline: Date?
    var closedForSetup = false
    let controller = LidSleepController(serviceStatus: { .enabled }, register: {}, send: { request, reply in
      if case .start(let deadline) = request { requestedDeadline = deadline }
      replyFromHelper = reply
    })

    controller.setIncluded(true, keepAwake: rig.keepAwake, closeForSetup: { closedForSetup = true })
    #expect(!closedForSetup)
    #expect(controller.isBusy)
    #expect(!controller.isOn)
    let deadline = try #require(requestedDeadline)
    let reply = try #require(replyFromHelper)
    reply(LidSleepStatus(deadline: deadline))
    #expect(controller.isOn)
    #expect(rig.keepAwake.expiresAt == deadline)
    #expect(!controller.isBusy)
  }

  @Test func helperRepliesCanBeDeliveredDuringNativeMenuTracking() {
    let runLoop = RunLoop.main
    let mode = RunLoop.Mode.eventTracking
    let deadline = Date().addingTimeInterval(1)
    var delivered = false
    PanelMenu.performDuringTracking { delivered = true }
    while !delivered && Date() < deadline {
      guard runLoop.run(mode: mode, before: deadline) else { break }
    }
    #expect(delivered)
  }

  @Test func enablingLidClosedWhileOffStartsBothHoldsWithOneDeadline() async throws {
    let rig = Rig()
    let before = Date()
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake)
    let end = try #require(rig.deadline)
    #expect(rig.controller.isOn)
    #expect(rig.keepAwake.isOn)
    #expect(rig.keepAwake.expiresAt == end)
    #expect(end >= before.addingTimeInterval(3600))
    #expect(end <= Date().addingTimeInterval(3600))
  }

  @Test func enablingLidClosedUsesTheSelectedDuration() async throws {
    let rig = Rig()
    let before = Date()
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake, duration: .twoHours)
    let end = try #require(rig.deadline)
    #expect(end >= before.addingTimeInterval(7200))
    #expect(end <= Date().addingTimeInterval(7200))
    #expect(rig.keepAwake.expiresAt == end)
  }

  @Test func aRefusedStartLeavesKeepAwakeOff() async {
    let rig = Rig()
    rig.failure = .alreadyDisabled
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake)
    #expect(!rig.controller.isOn)
    #expect(!rig.keepAwake.isOn)
  }

  @Test func addingTheModifierPreservesAnExistingDeadline() async {
    let rig = Rig()
    let end = Date().addingTimeInterval(1800)
    #expect(rig.keepAwake.start(until: end))
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake)
    #expect(rig.deadline == end)
    #expect(rig.keepAwake.expiresAt == end)
  }

  @Test func addingTheModifierToAnIndefiniteHoldStartsAOneHourTimer() async throws {
    let rig = Rig()
    rig.keepAwake.setOn(true)
    let now = Date()
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake)
    let end = try #require(rig.deadline)
    #expect(end >= now.addingTimeInterval(3600))
    #expect(end <= Date().addingTimeInterval(3600))
    #expect(rig.keepAwake.expiresAt == end)
  }

  @Test func aRefusedModifierLeavesAnExistingDisplayHoldAlone() async {
    let rig = Rig()
    let end = Date().addingTimeInterval(1800)
    rig.failure = .alreadyDisabled
    #expect(rig.keepAwake.start(until: end))
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake)
    #expect(!rig.controller.isOn)
    #expect(rig.keepAwake.expiresAt == end)
  }

  @Test func changingTheEndTimeUpdatesBothHolds() async {
    let rig = Rig()
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake)
    let end = Date().addingTimeInterval(1800)
    #expect(await rig.controller.start(until: end, keepAwake: rig.keepAwake) == nil)
    #expect(rig.deadline == end)
    #expect(rig.keepAwake.expiresAt == end)
  }

  @Test func turningOffTheModifierPreservesTheDisplayHold() async {
    let rig = Rig()
    let end = Date().addingTimeInterval(1800)
    #expect(rig.keepAwake.start(until: end))
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake)
    await rig.controller.setIncluded(false, keepAwake: rig.keepAwake)
    #expect(!rig.controller.isOn)
    #expect(rig.deadline == nil)
    #expect(rig.keepAwake.expiresAt == end)
  }

  @Test func theModifierStaysSelectedUntilTheHelperConfirmsRestore() async {
    let rig = Rig()
    let end = Date().addingTimeInterval(1800)
    #expect(rig.keepAwake.start(until: end))
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake)
    rig.stopFailure = .unavailable
    await rig.controller.setIncluded(false, keepAwake: rig.keepAwake)
    #expect(rig.controller.isOn)
    #expect(rig.deadline == end)
    rig.stopFailure = nil
    await rig.controller.setIncluded(false, keepAwake: rig.keepAwake)
    #expect(!rig.controller.isOn)
    #expect(rig.deadline == nil)
    #expect(rig.keepAwake.expiresAt == end)
  }

  @Test func failedLidRestoreKeepsTheMenuIndicatorActiveUntilRecovery() async {
    let rig = Rig()
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), lidSleep: rig.controller, keepAwake: rig.keepAwake)
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake)
    rig.stopFailure = .restoreFailed
    await rig.controller.endKeepAwake(rig.keepAwake)
    #expect(!rig.keepAwake.isOn)
    #expect(rig.controller.isRestoring)
    #expect(model.hasAwakeHold)
    rig.stopFailure = nil
    rig.deadline = nil
    rig.controller.refresh(keepAwake: rig.keepAwake)
    #expect(!model.hasAwakeHold)
  }

  @Test func turningOffKeepAwakeEndsBothHolds() async {
    let rig = Rig()
    await rig.controller.setIncluded(true, keepAwake: rig.keepAwake)
    #expect(await rig.controller.start(until: Date().addingTimeInterval(1800), keepAwake: rig.keepAwake) == nil)
    await rig.controller.endKeepAwake(rig.keepAwake)
    #expect(!rig.controller.isOn)
    #expect(rig.deadline == nil)
    #expect(!rig.keepAwake.isOn)
  }

  @MainActor private final class Rig {
    let keepAwake = KeepAwake(holder: TestPowerAssertion(), clockNotifications: NotificationCenter())
    var deadline: Date?
    var failure: LidSleepFailure?
    var stopFailure: LidSleepFailure?
    lazy var controller = LidSleepController(serviceStatus: { .enabled }, register: {}, send: { [unowned self] request, reply in
      reply(response(to: request))
    })

    func response(to request: LidSleepController.Request) -> LidSleepStatus {
      switch request {
      case .start(let date):
        if let failure { return LidSleepStatus(failure: failure) }
        deadline = date
      case .stop:
        if let stopFailure { return LidSleepStatus(failure: stopFailure) }
        deadline = nil
      case .automation: Issue.record("Manual controls must not change automation leases")
      case .status: break
      }
      return LidSleepStatus(deadline: deadline)
    }
  }
}

extension LidSleepController {
  func setIncluded(_ included: Bool, keepAwake: KeepAwake, duration: KeepAwakeDuration = .untilTurnedOff) async {
    await withCheckedContinuation { continuation in
      setIncluded(included, keepAwake: keepAwake, duration: duration, closeForSetup: {},
                  completion: { continuation.resume() })
    }
  }

  func endKeepAwake(_ keepAwake: KeepAwake) async {
    await withCheckedContinuation { continuation in
      endKeepAwake(keepAwake, completion: { continuation.resume() })
    }
  }
}

final class TestPowerAssertion: PowerAssertionHolding {
  func createPreventDisplaySleep(named name: String) -> UInt32? { 1 }
  func release(_ id: UInt32) {}
}
