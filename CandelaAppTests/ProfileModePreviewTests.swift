import CandelaKit
import CoreGraphics
import Foundation
import Testing

@MainActor @Suite("Profile resolution confirmation")
struct ProfileModePreviewTests {
  @MainActor private final class Rig: ModeConfirmationPresenting {
    let id: CGDirectDisplayID = 7701
    let gate = DisplayReconfigurationGate()
    let world = FakeDisplayWorld()
    let hardware: FakeSynthesisDisplayConfigurator
    let modes: DisplayModeCoordinator
    let original = DisplayMode(ioModeID: 1, logicalWidth: 1920, logicalHeight: 1080,
                               pixelWidth: 3840, pixelHeight: 2160, refreshHz: 60, isNative: true)
    let target = DisplayMode(ioModeID: 2, logicalWidth: 1920, logicalHeight: 1080,
                             pixelWidth: 3840, pixelHeight: 2160, refreshHz: 59.94, isNative: true)
    var presented: ModeConfirmationContent?

    init(countdownInterval: Duration = .seconds(1)) {
      hardware = FakeSynthesisDisplayConfigurator(world)
      hardware.updatesCurrentModeOnApply = true
      let identity = DisplayConfigIdentity(vendor: 1, model: 24, serial: 7701, isBuiltIn: false)
      world.attach(ConfiguredDisplay(id: id, identity: identity, name: "Desk", isBuiltIn: false),
                   modes: [original, target], current: original)
      modes = DisplayModeCoordinator(
        gate: gate, configurator: hardware, persistence: ModePersistence(defaults: InMemoryDefaults()),
        notificationCenter: NotificationCenter(), countdownInterval: countdownInterval)
      modes.confirmation = self
    }

    func presentConfirmation(_ content: ModeConfirmationContent) { presented = content }
    func dismissConfirmation() { presented = nil }

    func begin() async throws -> (Task<Void, Error>, DisplayModeCoordinator.Preview) {
      let task = Task { try await modes.previewForProfile(target, on: id) { true } }
      for _ in 0 ..< 2_000 where modes.preview == nil || modes.isApplying {
        try await Task.sleep(for: .milliseconds(1))
      }
      let preview = try #require(modes.preview)
      #expect(preview.isCountingDown)
      #expect(presented == .preview(id))
      #expect(await gate.holder == .displayModes)
      return (task, preview)
    }
  }

  @Test func rateOnlyChangeWaitsForKeepAndReleasesTheClaim() async throws {
    let rig = Rig()
    let (task, preview) = try await rig.begin()
    #expect(rig.hardware.applies.count == 1)
    #expect(await rig.modes.confirm(preview) == .committed)
    try await task.value
    #expect(rig.hardware.applies.count == 2)
    #expect(rig.world.currentMode(for: rig.id) == rig.target)
    #expect(await rig.gate.holder == nil)
    #expect(rig.presented == nil)
  }

  @Test func countdownRestoresWithoutAnAnswer() async {
    let rig = Rig(countdownInterval: .milliseconds(2))
    await #expect(throws: AutomationError.self) {
      try await rig.modes.previewForProfile(rig.target, on: rig.id) { true }
    }
    #expect(rig.hardware.restores.map(\.mode) == [rig.original])
    #expect(rig.world.currentMode(for: rig.id) == rig.original)
    #expect(await rig.gate.holder == nil)
  }

  @Test func failedCountdownRestoreEndsProfileAndLeavesManualRecovery() async throws {
    let rig = Rig(countdownInterval: .milliseconds(2))
    rig.hardware.modeApplyFailures = [nil, DisplayConfigError(cgErrorCode: 1000)]
    await #expect(throws: AutomationError.self) {
      try await rig.modes.previewForProfile(rig.target, on: rig.id) { true }
    }
    let recovery = try #require(rig.modes.preview)
    #expect(!recovery.isCountingDown)
    #expect(recovery.failure != nil)
    #expect(await rig.gate.holder == .displayModes)
    #expect(await rig.modes.revert(recovery) == .reverted)
    #expect(await rig.gate.holder == nil)
  }

  @Test func anotherSelectionCannotConfirmTheProfile() async throws {
    let rig = Rig()
    let (task, _) = try await rig.begin()
    rig.modes.select(rig.target, on: rig.id, from: .settings, surface: .settingsBanner)
    await #expect(throws: AutomationError.self) { try await task.value }
    let replacement = try #require(rig.modes.preview)
    #expect(replacement.surface == .settingsBanner)
    #expect(await rig.modes.revert(replacement) == .reverted)
  }

  @Test func revertingEndsTheRequest() async throws {
    let rig = Rig()
    let (task, preview) = try await rig.begin()
    #expect(await rig.modes.revert(preview) == .reverted)
    await #expect(throws: AutomationError.self) { try await task.value }
    #expect(rig.world.currentMode(for: rig.id) == rig.original)
    #expect(await rig.gate.holder == nil)
  }

  @Test func cancellationRestoresOnlyThePendingPreview() async throws {
    let rig = Rig()
    let (task, _) = try await rig.begin()
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(rig.hardware.restores.map(\.mode) == [rig.original])
    #expect(await rig.gate.holder == nil)
  }

  @Test func departureCannotRestoreOntoNewHardware() async throws {
    let rig = Rig()
    let (task, _) = try await rig.begin()
    rig.world.detach(rig.id)
    rig.modes.handleDisplaysChanged(observedLive: [])
    await #expect(throws: AutomationError.self) { try await task.value }
    #expect(rig.hardware.restores.isEmpty)
    #expect(await rig.gate.holder == nil)
  }

  @Test(arguments: [true, false])
  func delayedAnswerCannotResolveAnotherDisplaysIdenticalPreview(keeping: Bool) async throws {
    let rig = Rig()
    let (first, stale) = try await rig.begin()
    rig.world.detach(rig.id)
    rig.modes.handleDisplaysChanged(observedLive: [])
    await #expect(throws: AutomationError.self) { try await first.value }

    let replacement = DisplayConfigIdentity(vendor: 1, model: 24, serial: 7702, isBuiltIn: false)
    rig.world.attach(ConfiguredDisplay(id: rig.id, identity: replacement, name: "Other", isBuiltIn: false),
                     modes: [rig.original, rig.target], current: rig.original)
    rig.modes.handleDisplaysChanged(observedLive: [rig.id])
    let (second, fresh) = try await rig.begin()
    let outcome = keeping ? await rig.modes.confirm(stale) : await rig.modes.revert(stale)
    #expect(outcome == .stale)
    #expect(rig.modes.preview?.isCountingDown == true)
    #expect(rig.modes.previewStatus(for: rig.id)?.state == "verified")
    #expect(await rig.modes.revert(fresh) == .reverted)
    await #expect(throws: AutomationError.self) { try await second.value }
  }

  @Test func staleRateAtKeepDoesNotCommit() async throws {
    let rig = Rig()
    let (task, preview) = try await rig.begin()
    rig.world.setCurrentMode(rig.original, for: rig.id)
    #expect(await rig.modes.confirm(preview) == .reverted)
    await #expect(throws: AutomationError.self) { try await task.value }
    #expect(rig.hardware.restores.map(\.mode) == [rig.original])
  }

  @Test func commandReturnsBeforeKeepAndChecksTheExactRate() async throws {
    let rig = Rig()
    try rig.modes.requestProfilePreview(rig.target, on: rig.id) { true }
    let queued = try #require(rig.modes.previewStatus(for: rig.id))
    #expect(queued.state == "requested")
    for _ in 0 ..< 2_000 where rig.modes.preview == nil || rig.modes.isApplying {
      try await Task.sleep(for: .milliseconds(1))
    }
    let preview = try #require(rig.modes.preview)
    rig.world.setCurrentMode(rig.original, for: rig.id)
    #expect(await rig.modes.confirm(preview) == .reverted)
    #expect(rig.modes.previewStatus(for: rig.id)?.id == queued.id)
    #expect(rig.hardware.restores.map(\.mode) == [rig.original])
    #expect(await rig.gate.holder == nil)
  }

  @Test func expiredAuthorityOrMissingConfirmationCannotStart() async {
    let rig = Rig()
    var checks = 0
    await #expect(throws: AutomationError.self) {
      try await rig.modes.previewForProfile(rig.target, on: rig.id) {
        checks += 1
        return checks == 1
      }
    }
    #expect(checks >= 2)
    rig.modes.confirmation = nil
    await #expect(throws: AutomationError.self) {
      try await rig.modes.previewForProfile(rig.target, on: rig.id) { true }
    }
    #expect(rig.hardware.applies.isEmpty)
    #expect(await rig.gate.holder == nil)
  }

  @Test func failedStartDoesNotWaitForAConfirmation() async {
    let rig = Rig()
    rig.hardware.refusesModeApplies = true
    await #expect(throws: AutomationError.self) {
      try await rig.modes.previewForProfile(rig.target, on: rig.id) { true }
    }
    #expect(rig.modes.preview == nil)
    #expect(await rig.gate.holder == nil)
  }
}
