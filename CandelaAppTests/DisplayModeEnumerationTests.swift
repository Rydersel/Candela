import CandelaKit
import CoreGraphics
import Foundation
import Testing

/// What one catalog refresh and one arrival cost in enumerations, and that the
/// values they produce are unchanged by the counting.
///
/// Enumeration is the expensive call on real hardware: `CGDisplayCopyAllDisplayModes`
/// plus the CGS revelation pass, per display. Measured 2026-09-09, one Dell mode
/// apply and its revert produced 16 catalog refreshes and 64 full enumerations.
@MainActor
@Suite("Display mode enumeration cost")
struct DisplayModeEnumerationTests {
  private static let panelID: CGDirectDisplayID = 12
  private static let native = DisplayMode(
    ioModeID: 1, logicalWidth: 3440, logicalHeight: 1440,
    pixelWidth: 3440, pixelHeight: 1440, refreshHz: 175, isNative: true
  )
  private static let smaller = DisplayMode(
    ioModeID: 2, logicalWidth: 2560, logicalHeight: 1080,
    pixelWidth: 2560, pixelHeight: 1080, refreshHz: 175, isNative: false
  )
  private static let secondID: CGDirectDisplayID = 13
  private static let secondIdentity = DisplayConfigIdentity(
    vendor: 0x10AC, model: 9, serial: 13, isBuiltIn: false)

  /// A coordinator with no `SynthesisCoordinator` and its own defaults suite, so
  /// the stored-mode half of a reapply can be counted alone. Not the shape the
  /// app runs: `AppModel` attaches synthesis to every coordinator, and that
  /// shape is counted over `SynthesisFixture` below.
  private struct Rig {
    let world: FakeDisplayWorld
    let configurator: FakeSynthesisDisplayConfigurator
    let modes: DisplayModeCoordinator
    let persistence: ModePersistence
    let identity: DisplayConfigIdentity
    let gate: DisplayReconfigurationGate
  }

  private static func rig(countdownInterval: Duration = .seconds(1)) -> Rig {
    let world = FakeDisplayWorld()
    let identity = DisplayConfigIdentity(vendor: 0x3669, model: 9, serial: 9, isBuiltIn: false)
    world.attach(
      ConfiguredDisplay(id: panelID, identity: identity, name: "MAG341C", isBuiltIn: false),
      modes: [native, smaller], current: native,
      nativePixels: (width: 3440, height: 1440)
    )
    let configurator = FakeSynthesisDisplayConfigurator(world)
    let persistence = ModePersistence(defaults: InMemoryDefaults())
    let gate = DisplayReconfigurationGate()
    let modes = DisplayModeCoordinator(
      gate: gate,
      configurator: configurator,
      persistence: persistence,
      notificationCenter: NotificationCenter(),
      countdownInterval: countdownInterval
    )
    return Rig(
      world: world, configurator: configurator, modes: modes,
      persistence: persistence, identity: identity, gate: gate
    )
  }

  private func settle(_ rig: Rig) async {
    // Wait for preceding selections and screen-change callbacks on the queue.
    await rig.modes.releaseReconfigurationClaimIfIdle()
  }

  @Test func liveRollbackPrecedesCountdownDelivery() {
    var status = DisplayModeCoordinator.PreviewStatus(displayID: Self.panelID, id: "request",
      mode: Self.smaller, state: "verified", changedAt: Date())
    func state(_ live: DisplayMode?) -> String? {
      DisplayCommands.preview(status, live: live)?["state"] as? String
    }
    #expect(state(Self.smaller) == "verified")
    #expect(state(Self.native) == "transitioning")
    #expect(state(nil) == "transitioning")
    status.state = "reverted"
    #expect(state(Self.native) == "reverted")
  }

  @Test func liveReadsShareOneTopologyCheckAndObserveChangesBeforeTheNextNotification() {
    let rig = Self.rig()
    let ids = [Self.panelID, Self.secondID]
    rig.world.attach(ConfiguredDisplay(id: Self.secondID, identity: Self.secondIdentity,
      name: "Second", isBuiltIn: false), modes: [Self.native, Self.smaller], current: Self.native)
    rig.world.forgetEnumerations()
    let coldReads = rig.world.onlineListReads
    let cold = rig.modes.liveReadings(for: ids)
    #expect(cold[Self.panelID]?.mode == Self.native)
    #expect(cold[Self.secondID]?.preview == nil)
    #expect(rig.world.onlineListReads == coldReads)
    #expect(rig.world.enumerations == [.modes, .modes])

    for id in ids { rig.modes.refreshCatalog(for: id) }
    rig.world.forgetEnumerations()
    let warmReads = rig.world.onlineListReads
    let warm = rig.modes.liveReadings(for: ids)
    #expect(warm[Self.panelID]?.mode == Self.native)
    #expect(warm[Self.secondID]?.mode == Self.native)
    #expect(rig.world.onlineListReads == warmReads + 1)
    #expect(rig.world.enumerations.isEmpty)

    rig.world.setCurrentMode(Self.smaller, for: Self.panelID)
    rig.world.setCurrentMode(nil, for: Self.secondID)
    let changed = rig.modes.liveReadings(for: ids)
    #expect(changed[Self.panelID]?.mode == Self.smaller)
    #expect(changed[Self.secondID]?.mode == nil)
    #expect(rig.world.enumerations == [.modes])
  }

  @Test func liveReadCannotReuseAnIdenticalModeAfterIdentityOrMirrorChanges() {
    let rig = Self.rig()
    let id = Self.panelID
    rig.modes.refreshCatalog(for: id)
    for replacement in [
      ConfiguredDisplay(id: id, identity: Self.secondIdentity, name: "MAG341C", isBuiltIn: false),
      ConfiguredDisplay(id: id, identity: rig.identity, name: "MAG341C", isBuiltIn: false,
                        mirrorsDisplay: Self.secondID, isInMirrorSet: true),
    ] {
      rig.world.attach(replacement, modes: [Self.native], current: Self.native)
      rig.world.forgetEnumerations()
      #expect(rig.modes.liveReadings(for: [id])[id]?.mode == Self.native)
      #expect(rig.world.enumerations == [.modes])
    }
  }

  @Test func automationRevokedDuringGateClaimLeavesDisplayAlone() async {
    let rig = Self.rig()
    let id = Self.panelID
    var checks = 0
    rig.modes.selectFromList(Self.smaller, on: id, from: .panel, surface: .floatingPanel,
                             currentModeID: Self.native.ioModeID, automationAllowed: {
      checks += 1
      return checks == 1
    })
    await settle(rig)
    #expect(checks == 2)
    #expect(rig.modes.previewStatus(for: id)?.state == "refused")
    #expect(rig.world.applies.isEmpty)
    #expect(rig.modes.preview == nil)
  }

  @Test func reconfigurationRefreshesReadbackAndOnlyPromotesWithVerifiedTiming() async throws {
    let rig = Self.rig()
    let id = Self.panelID
    let third = DisplayMode(ioModeID: 7, logicalWidth: 1920, logicalHeight: 1080,
      pixelWidth: 3840, pixelHeight: 2160, refreshHz: 175, isNative: false)
    rig.configurator.nextModeApplyFailure = DisplayConfigError(unhonouredCommit: .init(
      requested: Self.smaller, achieved: Self.native, selection: .init(id: 2, count: 2, variable: false)))
    rig.modes.select(Self.smaller, on: id, from: .panel, surface: .floatingPanel)
    let request = try #require(rig.modes.previewStatus(for: id))
    #expect(request.state == "requested")
    await settle(rig)
    #expect(rig.modes.previewStatus(for: id)?.state == "failed")
    rig.world.setCurrentMode(third, for: id)
    rig.modes.handleDisplaysChanged(observedLive: [id])
    await settle(rig)
    #expect(rig.modes.preview?.unhonouredCommit?.achieved == third)
    #expect(rig.modes.preview?.canKeep == false)
    let mismatch = rig.modes.diagnosticsResolutionField(for: id, scrub: { $0 }).value
    #expect(mismatch.contains("reported 3440 × 1440"))
    #expect(mismatch.contains("fixed refresh"))
    #expect(mismatch.contains("selected mode 2"))
    #expect(mismatch.contains("2 matches"))
    #expect(mismatch.contains("at report time mode 7, 1920 × 1080"))
    #expect(mismatch.contains("reported mode 1"))
    #expect(rig.modes.preview?.unhonouredCommit?.selection?.id == 2)
    #expect(mismatch.contains("recheck 1 reported 1920 × 1080, framebuffer 3840 × 2160"))

    rig.world.setCurrentMode(Self.smaller, for: id)
    rig.configurator.scanoutRead = { _ in ScanoutTiming(width: 3440, height: 1440, refreshHz: 60) }
    rig.modes.handleDisplaysChanged(observedLive: [id])
    await settle(rig)
    #expect(rig.modes.preview?.canKeep == false)
    rig.configurator.scanoutRead = nil
    rig.modes.handleDisplaysChanged(observedLive: [id])
    await settle(rig)
    #expect(rig.modes.preview?.canKeep == false)

    rig.configurator.scanoutRead = { _ in ScanoutTiming(width: 3440, height: 1440, refreshHz: 175) }
    rig.modes.handleDisplaysChanged(observedLive: [id])
    await settle(rig)
    let current = try #require(rig.modes.preview)
    #expect(current.canKeep)
    #expect(current.secondsRemaining == 30)
    #expect(rig.modes.previewStatus(for: id)?.state == "verified")
    #expect(rig.modes.previewStatus(for: id)?.id == request.id)
    #expect(await rig.modes.confirm(current) == .committed)
    #expect(rig.modes.previewStatus(for: id)?.state == "kept")
    #expect(rig.modes.resolutionProblem(for: id)?.ending == "verified on recheck and kept")
    let result = rig.modes.diagnosticsResolutionField(for: id, scrub: { $0 }).value
    #expect(result.contains("recheck 4 reported 2560 × 1080"))
    #expect(result.contains("driven 3440 x 1440 at 175.000 Hz, verified"))
  }

  @Test func recoveredPreviewCannotKeepAfterRollingBack() async throws {
    let rig = Self.rig()
    let id = Self.panelID
    rig.configurator.nextModeApplyFailure = DisplayConfigError(unhonouredCommit: .init(
      requested: Self.smaller, achieved: Self.native, selection: .init(id: 2, count: 2, variable: false)))
    rig.modes.select(Self.smaller, on: id, from: .panel, surface: .floatingPanel)
    await settle(rig)
    rig.world.setCurrentMode(Self.smaller, for: id)
    rig.modes.handleDisplaysChanged(observedLive: [id])
    await settle(rig)
    let recovered = try #require(rig.modes.preview)
    #expect(recovered.canKeep)

    rig.world.setCurrentMode(Self.native, for: id)
    guard case .failed = await rig.modes.confirm(recovered) else {
      Issue.record("Keep should refuse to reapply a transient mode")
      return
    }
    #expect(rig.world.applies.count == 1)
    let rejected = try #require(rig.modes.preview)
    #expect(!rejected.canKeep)
    #expect(rejected.isCountingDown)
    #expect(rig.modes.previewStatus(for: id)?.state == "failed")
    #expect(rig.modes.resolutionProblem(for: id)?.commit.selection?.id == 2)
    #expect(await rig.modes.revert(rejected) == .reverted)
  }

  @Test(arguments: [true, false])
  func countdownReportsRecoveryWithoutAnotherScreenNotification(lands: Bool) async throws {
    let rig = Self.rig(countdownInterval: .milliseconds(40))
    let id = Self.panelID
    rig.configurator.nextModeApplyFailure = .init(unhonouredCommit:
      .init(requested: Self.smaller, achieved: Self.native))
    rig.modes.select(Self.smaller, on: id, from: .panel, surface: .floatingPanel)
    await settle(rig)
    let recovery = try #require(rig.modes.preview)
    #expect(!recovery.canKeep)
    if lands { rig.world.setCurrentMode(Self.smaller, for: id) }
    for _ in 0..<500 {
      guard let preview = rig.modes.preview, !preview.canKeep, preview.secondsRemaining > 26 else { break }
      try await Task.sleep(for: .milliseconds(5))
    }
    let preview = try #require(rig.modes.preview)
    #expect(preview.canKeep == lands)
    #expect(preview.requestID == recovery.requestID)
    #expect(rig.modes.previewStatus(for: id)?.state == (lands ? "verified" : "failed"))
    #expect(rig.modes.resolutionProblem(for: id)?.recheck?.verified == lands)
    #expect(rig.world.applies.count == 1)
    #expect(await rig.modes.revert(preview) == .reverted)
  }

  @Test func recoveryExplainsARefreshVariantMismatchAtTheSameNominalRate() {
    for variable in [false, true] {
      let other = DisplayMode(ioModeID: 69, logicalWidth: 2560, logicalHeight: 1080,
        pixelWidth: 2560, pixelHeight: 1080, refreshHz: 175, isNative: false)
      let failure = DisplayConfigError.UnhonouredCommit(
        requested: Self.smaller, achieved: other, selection: .init(id: 2, count: 2, variable: variable))
      let instruction = DisplayModeCopy.recoveryInstruction(for: failure)
      #expect(instruction.contains(variable ? "variable refresh" : "fixed refresh"))
      #expect(instruction.contains("Revert"))
    }
  }

  @Test func diagnosticsDistinguishLateLandingFromTheChoiceToRevert() async throws {
    let rig = Self.rig()
    let id = Self.panelID
    rig.configurator.nextModeApplyFailure = DisplayConfigError(unhonouredCommit: .init(
      requested: Self.smaller, achieved: nil))
    rig.modes.select(Self.smaller, on: id, from: .panel, surface: .floatingPanel)
    await settle(rig)
    rig.world.setCurrentMode(Self.smaller, for: id)
    rig.modes.handleDisplaysChanged(observedLive: [id])
    await settle(rig)
    let preview = try #require(rig.modes.preview)
    #expect(preview.canKeep)
    #expect(await rig.modes.revert(preview) == .reverted)
    let result = rig.modes.diagnosticsResolutionField(for: id, scrub: { $0 }).value
    #expect(result.contains("reported nothing readable"))
    #expect(result.contains("recheck 1 reported 2560 × 1080"))
    #expect(result.contains("verified · reverted by the person"))
  }

  @Test func scanoutFailurePreservesRevealedProvenanceOfRawReadback() async {
    let rig = Self.rig()
    let id = Self.panelID
    let target = DisplayMode(ioModeID: 15, logicalWidth: 3440, logicalHeight: 1440,
      pixelWidth: 6880, pixelHeight: 2880, refreshHz: 120, isNative: false, provenance: .coreGraphicsServices)
    let raw = DisplayMode(ioModeID: 15, logicalWidth: 3440, logicalHeight: 1440,
      pixelWidth: 6880, pixelHeight: 2880, refreshHz: 120, isNative: false)
    rig.configurator.nextModeApplyFailure = DisplayConfigError(unhonouredCommit: .init(
      requested: target, achieved: raw, scanoutTiming: .init(width: 2560, height: 1440, refreshHz: 120)))
    rig.modes.select(target, on: id, from: .panel, surface: .floatingPanel)
    await settle(rig)
    rig.modes.handleDisplaysChanged(observedLive: [id])
    await settle(rig)
    #expect(rig.modes.preview == nil)
    let report = rig.modes.diagnosticsResolutionField(for: id, scrub: { $0 }).value
    let geometry = "3440 × 1440, framebuffer 6880 × 2880, 120 Hz, HiDPI, revealed"
    #expect(report.contains("requested \(geometry) · reported \(geometry)"))
    #expect(report.contains("scan-out timing check, driven 2560 x 1440 at 120.000 Hz"))
    #expect(report.contains("restored automatically"))
    #expect(!report.contains("recheck"))
  }

  @Test func twinDisplaysDoNotSharePreviewStatusAndAStalePreviewCannotStayVerified() async throws {
    let rig = Self.rig()
    let id = Self.panelID
    rig.world.attach(ConfiguredDisplay(id: Self.secondID, identity: rig.identity, name: "Twin", isBuiltIn: false),
      modes: [Self.native, Self.smaller], current: Self.native, nativePixels: (width: 3440, height: 1440))
    rig.modes.select(Self.smaller, on: id, from: .panel, surface: .floatingPanel)
    await settle(rig)
    let preview = try #require(rig.modes.preview)
    #expect(rig.modes.previewStatus(for: id)?.state == "verified")
    #expect(rig.modes.previewStatus(for: Self.secondID) == nil)
    rig.world.attach(ConfiguredDisplay(id: id, identity: Self.secondIdentity, name: "Other", isBuiltIn: false),
      modes: [Self.native, Self.smaller], current: Self.native, nativePixels: (width: 3440, height: 1440))
    #expect(rig.modes.liveReadings(for: [id])[id]?.preview == nil)
    #expect(await rig.modes.confirm(preview) == .stale)
    #expect(rig.modes.preview == nil)
    rig.world.attach(ConfiguredDisplay(id: id, identity: rig.identity, name: "Panel", isBuiltIn: false),
      modes: [Self.native, Self.smaller], current: Self.native, nativePixels: (width: 3440, height: 1440))
    rig.modes.refreshCatalog(for: id)
    #expect(rig.modes.previewStatus(for: id)?.state == "failed")
  }

  @Test func diagnosticsKeepLastFailedPreviewDespiteLaterSuccessAndReplug() async throws {
    let rig = Self.rig()
    let id = Self.panelID
    let target = DisplayMode(ioModeID: 15, logicalWidth: 3008, logicalHeight: 1692,
      pixelWidth: 6016, pixelHeight: 3384, refreshHz: 240, isNative: false, provenance: .coreGraphicsServices)
    #expect(rig.modes.diagnosticsResolutionField(for: id, scrub: { $0 }).value == "none recorded")
    rig.configurator.nextModeApplyFailure = DisplayConfigError(unhonouredCommit: .init(
      requested: target, achieved: Self.native))
    rig.modes.select(target, on: id, from: .settings, surface: .guidedSetup)
    await settle(rig)
    let field = rig.modes.diagnosticsResolutionField(for: id, scrub: { $0 })
    #expect(field.name == "last resolution problem")
    #expect(field.value.contains("guided setup · framebuffer readback"))
    #expect(field.value.contains("3008 × 1692, framebuffer 6016 × 3384"))
    #expect(field.value.contains("240 Hz, HiDPI, revealed"))
    #expect(field.value.contains("reported 3440 × 1440"))
    #expect(field.value.contains("still outstanding"))
    let recovery = try #require(rig.modes.preview)
    #expect(await rig.modes.revert(recovery) == .reverted)
    #expect(rig.modes.previewStatus(for: id)?.state == "reverted")
    rig.modes.select(Self.smaller, on: id, from: .panel, surface: .floatingPanel)
    await settle(rig)
    let preview = try #require(rig.modes.preview)
    #expect(rig.modes.previewStatus(for: id)?.state == "verified")
    #expect(await rig.modes.confirm(preview) == .committed)
    rig.world.attach(ConfiguredDisplay(id: Self.secondID, identity: rig.identity, name: "Panel", isBuiltIn: false),
      modes: [Self.native, Self.smaller], current: Self.smaller, nativePixels: (width: 3440, height: 1440))
    let again = rig.modes.diagnosticsResolutionField(for: Self.secondID, scrub: { $0 })
    #expect(again.value.contains("reverted by the person"))
    #expect(again.value.contains("3008 × 1692"))
  }

  private static let local4K = DisplayMode(ioModeID: 96, logicalWidth: 3008, logicalHeight: 1692,
    pixelWidth: 6016, pixelHeight: 3384, refreshHz: 240, isNative: false)

  private static func remote1080p(hz: Double) -> DisplayMode {
    DisplayMode(ioModeID: 88, logicalWidth: 1920, logicalHeight: 1080,
      pixelWidth: 3840, pixelHeight: 2160, refreshHz: hz, isNative: false)
  }

  @Test(arguments: [false, true])
  func diagnosticsCompareFailedPreviewWithLaterSystemSettingsMode(reverse: Bool) async throws {
    let rig = Self.rig()
    let id = Self.panelID
    let remote = Self.remote1080p(hz: 60)
    let prior = reverse ? Self.local4K : remote
    let requested = reverse ? remote : Self.local4K
    rig.world.attach(ConfiguredDisplay(id: id, identity: rig.identity, name: "4K OLED", isBuiltIn: false),
      modes: [prior, requested], current: prior, nativePixels: (width: 3840, height: 2160))
    rig.modes.refreshCatalog(for: id)
    rig.configurator.nextModeApplyFailure = DisplayConfigError(unhonouredCommit:
      .init(requested: requested, achieved: prior, selection: .init(id: requested.ioModeID, count: 1, variable: nil)))
    rig.modes.select(requested, on: id, from: .panel, surface: .floatingPanel)
    await settle(rig)
    let recovery = try #require(rig.modes.preview)
    #expect(await rig.modes.revert(recovery) == .reverted)

    // System Settings changes the active mode without replacing the failed preview record.
    rig.world.setCurrentMode(requested, for: id)
    let screen = try #require(rig.modes.diagnosticsResolutionProblem(for: id))
    let report = rig.modes.diagnosticsResolutionField(for: id, scrub: { $0 }).value
    #expect(screen == report)
    #expect(screen.contains("selected mode \(requested.ioModeID)"))
    #expect(screen.contains("reported mode \(prior.ioModeID)"))
    #expect(screen.contains("reverted by the person"))
    #expect(screen.contains("at report time mode \(requested.ioModeID), \(DisplayModeCopy.size(requested))"))
  }

  @Test func remoteAndLocalModesKeepTheirOwnRefreshRatesThroughARoundTrip() async throws {
    let rig = Self.rig()
    rig.configurator.updatesCurrentModeOnApply = true
    let id = Self.panelID
    let remote = Self.remote1080p(hz: 60)
    let local = Self.local4K
    rig.world.attach(ConfiguredDisplay(id: id, identity: rig.identity, name: "4K OLED", isBuiltIn: false),
      modes: [local, remote], current: local, nativePixels: (width: 3840, height: 2160))
    for mode in [remote, local] {
      rig.modes.refreshCatalog(for: id)
      rig.modes.select(mode, on: id, from: .panel, surface: .floatingPanel)
      await settle(rig)
      let preview = try #require(rig.modes.preview)
      #expect(preview.canKeep)
      #expect(await rig.modes.confirm(preview) == .committed)
      #expect(rig.configurator.currentMode(for: id) == mode)
    }
  }

  @Test(arguments: [false, true], [60.0, 240.0])
  func rejectedHighRefreshSizeNeverSilentlyChangesRate(reverse: Bool, smallHz: Double) async throws {
    let rig = Self.rig()
    let id = Self.panelID
    let small = Self.remote1080p(hz: smallHz)
    let large = Self.local4K
    let prior = reverse ? large : small
    let requested = reverse ? small : large
    let alternate = DisplayMode(ioModeID: 23, logicalWidth: requested.logicalWidth,
      logicalHeight: requested.logicalHeight, pixelWidth: requested.pixelWidth,
      pixelHeight: requested.pixelHeight, refreshHz: requested.refreshHz == 240 ? 60 : 240, isNative: false)
    rig.world.attach(ConfiguredDisplay(id: id, identity: rig.identity, name: "4K OLED", isBuiltIn: false),
      modes: [prior, requested, alternate], current: prior, nativePixels: (width: 3840, height: 2160))
    rig.modes.refreshCatalog(for: id)
    rig.configurator.nextModeApplyFailure = DisplayConfigError(unhonouredCommit:
      .init(requested: requested, achieved: prior))
    rig.modes.select(requested, on: id, from: .panel, surface: .floatingPanel)
    await settle(rig)
    rig.world.setCurrentMode(prior, for: id)
    rig.modes.handleDisplaysChanged(observedLive: [id])
    await settle(rig)
    let recovery = try #require(rig.modes.preview)
    let mismatch = try #require(recovery.unhonouredCommit)
    #expect(mismatch.requested == requested)
    #expect(mismatch.achieved == prior)
    #expect(!recovery.canKeep)
    #expect(DisplayModeCopy.recoveryInstruction(for: mismatch).contains("System Settings"))
    #expect(await rig.modes.revert(recovery) == .reverted)
    #expect(rig.configurator.currentMode(for: id) == prior)
    #expect(!rig.world.applies.contains { $0.mode == alternate })
  }

  @Test("One catalog refresh enumerates the display once")
  func refreshEnumeratesOnce() throws {
    let rig = Self.rig()

    rig.world.forgetEnumerations()
    rig.modes.refreshCatalog(for: Self.panelID)

    #expect(rig.world.enumerations == [.snapshot])

    // The saving is only worth anything if the catalog is the same catalog.
    let catalog = try #require(rig.modes.catalogs[Self.panelID])
    #expect(catalog.current == Self.native)
    #expect(catalog.nativePixels?.width == 3440)
    #expect(catalog.nativePixels?.height == 1440)
    #expect(catalog.all == DisplayModeCatalog.full([Self.native, Self.smaller]))
    #expect(catalog.withheldForWireTiming == 0)
  }

  /// The stored-mode half alone, with no synthesis attached: nothing stored
  /// means nothing to ask the display about, so it is asked nothing.
  @Test("The stored-mode reapply enumerates not at all when nothing is stored")
  func storedModeReapplyWithNothingStoredDoesNotEnumerate() async {
    let rig = Self.rig()

    rig.world.forgetEnumerations()
    await rig.modes.reapplyStoredModes()

    #expect(rig.world.enumerations.isEmpty)
    #expect(rig.world.applies.isEmpty)
  }

  /// The stored descriptor is the mode the display already runs, so no apply and
  /// no refresh follow: what is left is the one enumeration the decision needs.
  @Test("The stored-mode reapply enumerates once when a mode is stored")
  func storedModeReapplyEnumeratesOnce() async {
    let rig = Self.rig()
    rig.persistence.setEnabled(true, for: rig.identity)
    rig.persistence.store(Self.native.descriptor, for: rig.identity)

    rig.world.forgetEnumerations()
    await rig.modes.reapplyStoredModes()

    #expect(rig.world.enumerations == [.snapshot])
    #expect(rig.world.applies.isEmpty)
  }

  @Test func storedModeScanoutMismatchRestoresTheCapturedMode() async throws {
    let rig = Self.rig()
    rig.persistence.setEnabled(true, for: rig.identity)
    rig.persistence.store(Self.smaller.descriptor, for: rig.identity)
    rig.configurator.nextModeApplyFailure = DisplayConfigError(unhonouredCommit: .init(
      requested: Self.smaller, achieved: Self.smaller,
      scanoutTiming: ScanoutTiming(width: 1280, height: 1024, refreshHz: 175)))
    await rig.modes.reapplyStoredModes()
    #expect(rig.world.applies.map { $0.mode.ioModeID } == [2, 1])
    let diagnostics = rig.modes.diagnosticsResolutionField(for: Self.panelID, scrub: { $0 })
    #expect(diagnostics.value.contains("scan-out timing check"))
    #expect(diagnostics.value.contains("1280 x 1024 at 175.000 Hz"))
    #expect(diagnostics.value.contains("restored automatically"))
    let report = try #require(rig.modes.report(for: Self.panelID))
    guard case let .failed(error) = report.notice else {
      Issue.record("An unsafe scan-out must remain a reported failure after recovery")
      return
    }
    #expect(error.unhonouredCommit?.fallbackRestored == true)
  }

  @Test func aMismatchReadingOnTheCapturedModeStillRestoresItAndReleasesTheGate() async throws {
    let rig = Self.rig()
    rig.persistence.setEnabled(true, for: rig.identity)
    rig.persistence.store(Self.smaller.descriptor, for: rig.identity)
    rig.configurator.withholdsScanoutMismatches = true
    rig.configurator.updatesCurrentModeOnApply = true
    let timing = ScanoutTiming(width: 1280, height: 1024, refreshHz: 175)
    rig.configurator.modeApplyFailures = [
      DisplayConfigError(unhonouredCommit: .init(
        requested: Self.smaller, achieved: Self.smaller, scanoutTiming: timing)),
      DisplayConfigError(unhonouredCommit: .init(
        requested: Self.native, achieved: Self.native, scanoutTiming: timing))
    ]

    await rig.modes.reapplyStoredModes()

    #expect(rig.modes.preview == nil)
    #expect(await rig.gate.holder == nil)
    #expect(rig.world.currentMode(for: Self.panelID) == Self.native)
    #expect(rig.configurator.restores.map(\.mode) == [Self.native])
    #expect(rig.configurator.withheld(on: Self.panelID) == [Self.smaller.descriptor])
  }

  /// A revealed HiDPI mode the controller drives on a foreign timing, judged by
  /// the kit's own guard rather than a scripted failure: the stored mode is
  /// withheld and the display goes back to the mode it was on.
  @Test(arguments: [false, true])
  func theRealGuardDecidesAStoredRevealedMode(timingGivesWay: Bool) async throws {
    let revealed = DisplayMode(
      ioModeID: 3, logicalWidth: 1280, logicalHeight: 540,
      pixelWidth: 2560, pixelHeight: 1080, refreshHz: 175, isNative: false,
      provenance: .coreGraphicsServices)
    let rig = Self.rig()
    rig.world.attach(
      ConfiguredDisplay(id: Self.panelID, identity: rig.identity, name: "MAG341C", isBuiltIn: false),
      modes: [Self.native, Self.smaller, revealed], current: Self.native,
      nativePixels: (width: 3440, height: 1440))
    rig.persistence.setEnabled(true, for: rig.identity)
    rig.persistence.store(revealed.descriptor, for: rig.identity)
    rig.configurator.usesRealScanoutGuard = true
    rig.configurator.updatesCurrentModeOnApply = true
    let world = rig.world
    let configurator = rig.configurator
    let own = ScanoutTiming(width: 3440, height: 1440, refreshHz: 175)
    let crop = ScanoutTiming(width: 1280, height: 1024, refreshHz: 175)
    // Foreign through the guard's half-second window; when the timing gives
    // way, the extra read after the further settle finds the panel's own.
    configurator.scanoutRead = { id in
      guard world.currentMode(for: id) == revealed else { return own }
      return timingGivesWay && configurator.scanoutClock > 0.6 ? own : crop
    }

    await rig.modes.reapplyStoredModes()

    #expect(rig.modes.preview == nil)
    #expect(await rig.gate.holder == nil)
    if timingGivesWay {
      #expect(rig.world.currentMode(for: Self.panelID) == revealed)
      #expect(rig.configurator.restores.isEmpty)
      #expect(rig.configurator.withheld(on: Self.panelID).isEmpty)
    } else {
      #expect(rig.world.currentMode(for: Self.panelID) == Self.native)
      #expect(rig.configurator.restores.map(\.mode) == [Self.native])
      #expect(rig.configurator.withheld(on: Self.panelID) == [revealed.descriptor])
    }
  }

  @Test func aMismatchReadingOnThePreviewFallbackCannotStrandTheGate() async throws {
    let fixture = SynthesisFixture()
    defer { fixture.forgetPrefs() }
    let id = SynthesisFixture.panelID
    let modes = fixture.world.modes(for: id)
    let native = try #require(modes.first { $0.ioModeID == 1 })
    let smaller = try #require(modes.first { $0.ioModeID == 2 })
    let timing = ScanoutTiming(width: 1280, height: 1024, refreshHz: 175)
    fixture.configurator.withholdsScanoutMismatches = true
    fixture.configurator.updatesCurrentModeOnApply = true
    fixture.configurator.modeApplyFailures = [
      DisplayConfigError(unhonouredCommit: .init(
        requested: smaller, achieved: smaller, scanoutTiming: timing)),
      DisplayConfigError(unhonouredCommit: .init(
        requested: native, achieved: native, scanoutTiming: timing))
    ]

    fixture.modes.select(smaller, on: id, from: .settings, surface: .settingsBanner)
    await fixture.settle()

    #expect(fixture.modes.preview == nil)
    #expect(await fixture.gate.holder == nil)
    #expect(fixture.world.currentMode(for: id) == native)
    #expect(fixture.configurator.restores.map(\.mode) == [native])
    #expect(fixture.configurator.withheld(on: id) == [smaller.descriptor])
  }

  @Test func failedStoredModeRollbackRetainsAnActionableRecoveryPreview() async throws {
    let rig = Self.rig()
    rig.persistence.setEnabled(true, for: rig.identity)
    rig.persistence.store(Self.smaller.descriptor, for: rig.identity)
    rig.configurator.updatesCurrentModeOnApply = true
    rig.configurator.modeApplyFailures = [
      DisplayConfigError(unhonouredCommit: .init(
        requested: Self.smaller, achieved: Self.smaller,
        scanoutTiming: ScanoutTiming(width: 1280, height: 1024, refreshHz: 175))),
      DisplayConfigError(cgErrorCode: CGError.failure.rawValue)
    ]

    await rig.modes.reapplyStoredModes()

    let recovery = try #require(rig.modes.preview)
    #expect(recovery.isCountingDown)
    #expect(recovery.unhonouredCommit?.scanoutTiming != nil)
    #expect(await rig.modes.confirm(recovery) != .committed)
    #expect(await rig.modes.revert(recovery) == .reverted)
    #expect(rig.world.currentMode(for: Self.panelID) == Self.native)
    #expect(rig.modes.preview == nil)
  }

  @Test func failedRollbackDefersOtherArrivalsUntilRecoveryEnds() async throws {
    let rig = Self.rig()
    let secondID: CGDirectDisplayID = 13
    let secondIdentity = DisplayConfigIdentity(vendor: 0x3669, model: 9, serial: 10, isBuiltIn: false)
    rig.world.attach(
      ConfiguredDisplay(id: secondID, identity: secondIdentity, name: "Second panel", isBuiltIn: false),
      modes: [Self.native, Self.smaller], current: Self.native,
      nativePixels: (width: 3440, height: 1440))
    for identity in [rig.identity, secondIdentity] {
      rig.persistence.setEnabled(true, for: identity)
      rig.persistence.store(Self.smaller.descriptor, for: identity)
    }
    rig.configurator.updatesCurrentModeOnApply = true
    rig.configurator.modeApplyFailures = [
      DisplayConfigError(unhonouredCommit: .init(
        requested: Self.smaller, achieved: Self.smaller,
        scanoutTiming: ScanoutTiming(width: 1280, height: 1024, refreshHz: 175))),
      DisplayConfigError(cgErrorCode: CGError.failure.rawValue)
    ]

    await rig.modes.reapplyStoredModes()
    let recovery = try #require(rig.modes.preview)
    #expect(rig.world.applies.allSatisfy { $0.displayID == Self.panelID })
    await rig.modes.reapplyStoredModes()
    #expect(rig.modes.preview?.displayID == Self.panelID)
    #expect(rig.world.currentMode(for: secondID) == Self.native)

    #expect(await rig.modes.revert(recovery) == .reverted)
    await rig.modes.reapplyStoredModes()
    #expect(rig.world.currentMode(for: secondID) == Self.smaller)
    #expect(rig.world.applies.last?.displayID == secondID)
  }

  /// A recovery whose restore keeps failing must not hold the display-modes
  /// claim against Reset All Settings for as long as the display stays plugged
  /// in. The retries are the countdown's expiry path: each attempts the restore.
  @Test func aFailingRecoveryDoesNotBlockTheSettingsReset() async throws {
    let rig = Self.rig()
    rig.persistence.setEnabled(true, for: rig.identity)
    rig.persistence.store(Self.smaller.descriptor, for: rig.identity)
    rig.configurator.updatesCurrentModeOnApply = true
    let refused = DisplayConfigError(cgErrorCode: CGError.failure.rawValue)
    rig.configurator.modeApplyFailures = [
      DisplayConfigError(unhonouredCommit: .init(
        requested: Self.smaller, achieved: Self.smaller,
        scanoutTiming: ScanoutTiming(width: 1280, height: 1024, refreshHz: 175))),
      refused, refused, refused,
    ]

    await rig.modes.reapplyStoredModes()
    let recovery = try #require(rig.modes.preview)
    #expect(await rig.modes.revert(recovery) != .reverted)
    #expect(await rig.modes.revert(recovery) != .reverted)
    #expect(rig.modes.preview != nil, "the restore still fails, so the recovery stands")
    // Control: without the discard the reset is refused.
    #expect(await rig.gate.claim(.settingsReset) == .refused(by: .displayModes))

    await rig.modes.discardRecoveryForReset()

    #expect(rig.modes.preview == nil)
    #expect(await rig.gate.claim(.settingsReset) == .granted)
    await rig.gate.release(.settingsReset)
  }

  /// A recovery the person started, whose countdown would have reverted it, is
  /// reverted by the reset rather than dropped: dropping it left the display on
  /// the unhonoured mode with no countdown.
  @Test func theResetRevertsARecoveryWhoseRevertStillWorks() async throws {
    let rig = Self.rig()
    rig.configurator.updatesCurrentModeOnApply = true
    rig.configurator.nextModeApplyFailure = DisplayConfigError(unhonouredCommit: .init(
      requested: Self.smaller, achieved: Self.smaller))
    rig.modes.select(Self.smaller, on: Self.panelID, from: .settings, surface: .settingsBanner)
    for _ in 0 ..< 2000 where rig.modes.isApplying {
      try? await Task.sleep(for: .milliseconds(1))
    }
    let recovery = try #require(rig.modes.preview)
    #expect(recovery.unhonouredCommit != nil)
    #expect(recovery.unhonouredCommit?.scanoutTiming == nil)
    #expect(rig.world.currentMode(for: Self.panelID) == Self.smaller)

    await rig.modes.discardRecoveryForReset()

    #expect(rig.modes.preview == nil)
    #expect(rig.world.currentMode(for: Self.panelID) == Self.native)
    #expect(await rig.gate.claim(.settingsReset) == .granted)
    await rig.gate.release(.settingsReset)
  }

  /// A display whose apply and rollback both failed beside a live preview on
  /// another display stays where the rollback left it, with the notice and no
  /// recovery: one that armed when the preview resolved would race the pick
  /// that resolved it.
  @Test func aRecoveryRefusedBesideALivePreviewIsNotArmedWhenThePreviewEnds() async throws {
    let rig = Self.rig()
    rig.world.attach(
      ConfiguredDisplay(id: Self.secondID, identity: Self.secondIdentity, name: "Second panel", isBuiltIn: false),
      modes: [Self.native, Self.smaller], current: Self.native,
      nativePixels: (width: 3440, height: 1440))
    rig.persistence.setEnabled(true, for: Self.secondIdentity)
    rig.persistence.store(Self.smaller.descriptor, for: Self.secondIdentity)
    rig.configurator.updatesCurrentModeOnApply = true
    rig.modes.select(Self.smaller, on: Self.panelID, from: .settings, surface: .settingsBanner)
    for _ in 0 ..< 2000 where rig.modes.isApplying {
      try? await Task.sleep(for: .milliseconds(1))
    }
    let live = try #require(rig.modes.preview)
    rig.configurator.modeApplyFailures = [
      DisplayConfigError(unhonouredCommit: .init(
        requested: Self.smaller, achieved: Self.smaller,
        scanoutTiming: ScanoutTiming(width: 1280, height: 1024, refreshHz: 175))),
      DisplayConfigError(cgErrorCode: CGError.failure.rawValue),
    ]

    await rig.modes.reapplyStoredModes()
    #expect(rig.modes.preview?.displayID == Self.panelID, "the live preview keeps the countdown")
    #expect(rig.world.currentMode(for: Self.secondID) == Self.smaller)

    #expect(await rig.modes.revert(live) == .reverted)

    #expect(rig.modes.preview == nil)
    #expect(await rig.gate.holder == nil)
    #expect(rig.world.currentMode(for: Self.secondID) == Self.smaller)
    #expect(rig.modes.report(for: Self.secondID) != nil, "the notice still says where it was left")
  }

  /// A per-display reset claims only a recovery on its own display; the
  /// whole-app reset claims any.
  @Test func aPerDisplayResetLeavesARecoveryOnAnotherDisplay() async throws {
    let rig = Self.rig()
    rig.world.attach(
      ConfiguredDisplay(id: Self.secondID, identity: Self.secondIdentity, name: "Second panel", isBuiltIn: false),
      modes: [Self.native, Self.smaller], current: Self.native,
      nativePixels: (width: 3440, height: 1440))
    rig.persistence.setEnabled(true, for: rig.identity)
    rig.persistence.store(Self.smaller.descriptor, for: rig.identity)
    rig.configurator.updatesCurrentModeOnApply = true
    let refused = DisplayConfigError(cgErrorCode: CGError.failure.rawValue)
    rig.configurator.modeApplyFailures = [
      DisplayConfigError(unhonouredCommit: .init(
        requested: Self.smaller, achieved: Self.smaller,
        scanoutTiming: ScanoutTiming(width: 1280, height: 1024, refreshHz: 175))),
      refused, refused, refused,
    ]
    await rig.modes.reapplyStoredModes()
    let recovery = try #require(rig.modes.preview)
    #expect(recovery.displayID == Self.panelID)
    let appliesBefore = rig.world.applies.count

    await rig.modes.discardRecoveryForReset(on: Self.secondID)

    #expect(rig.modes.preview == recovery)
    #expect(rig.world.applies.count == appliesBefore, "no revert was attempted for another display's reset")
    #expect(await rig.gate.claim(.settingsReset) == .refused(by: .displayModes))

    await rig.modes.discardRecoveryForReset(on: Self.panelID)

    #expect(rig.modes.preview == nil)
    #expect(await rig.gate.claim(.settingsReset) == .granted)
    await rig.gate.release(.settingsReset)
  }

  /// An ordinary preview is not a recovery, so the reset discard leaves it.
  @Test func theResetDiscardLeavesAnOrdinaryPreviewStanding() async throws {
    let rig = Self.rig()
    rig.modes.select(Self.smaller, on: Self.panelID, from: .settings, surface: .settingsBanner)
    for _ in 0 ..< 2000 where rig.modes.isApplying {
      try? await Task.sleep(for: .milliseconds(1))
    }
    let preview = try #require(rig.modes.preview)

    await rig.modes.discardRecoveryForReset()

    #expect(rig.modes.preview == preview)
    #expect(await rig.modes.revert(preview) == .reverted)
  }

  /// A display plugged in while a synthesized size is under preview on another
  /// panel gets its remembered mode in the same pass. Keeping that preview
  /// changes no hardware and raises no reconfiguration, so nothing would call
  /// the reapply again for it.
  @Test func anArrivalBesideASynthesisPreviewGetsItsStoredMode() async throws {
    let persistence = ModePersistence(defaults: InMemoryDefaults())
    let fixture = SynthesisFixture(modePersistence: persistence)
    defer { fixture.forgetPrefs() }
    let id = SynthesisFixture.panelID
    let stop = try #require(fixture.modes.catalogs[id]?.syntheticStops.first)
    fixture.modes.select(SyntheticSizeCatalog.row(for: stop), on: id,
      from: .settings, surface: .settingsBanner)
    await fixture.settle()
    #expect(await fixture.synthesis.session.previewedSynthesis?.physicalDisplayID == id)

    let arrivingID: CGDirectDisplayID = 13
    let arriving = DisplayConfigIdentity(vendor: 0x3669, model: 9, serial: 10, isBuiltIn: false)
    fixture.world.attach(
      ConfiguredDisplay(id: arrivingID, identity: arriving, name: "Arriving panel", isBuiltIn: false),
      modes: [Self.native, Self.smaller], current: Self.native,
      nativePixels: (width: 3440, height: 1440))
    persistence.setEnabled(true, for: arriving)
    persistence.store(Self.smaller.descriptor, for: arriving)
    fixture.configurator.updatesCurrentModeOnApply = true

    await fixture.modes.reapplyStoredModes()

    #expect(fixture.world.currentMode(for: arrivingID) == Self.smaller)
    #expect(await fixture.synthesis.session.previewedSynthesis?.physicalDisplayID == id,
      "the preview it arrived beside still stands")
    #expect(!fixture.world.applies.contains { $0.displayID == id && $0.mode == Self.smaller })
    await fixture.revertAnyPreview()
  }

  @Test(arguments: [false, true])
  func replacementDuringReapplyStopsReportingAndSynthesis(duringRollback: Bool) async throws {
    let persistence = ModePersistence(defaults: InMemoryDefaults())
    let fixture = SynthesisFixture(modePersistence: persistence)
    defer { fixture.forgetPrefs() }
    let id = SynthesisFixture.panelID
    let original = try fixture.configured(id)
    let modes = fixture.world.modes(for: id)
    let smaller = try #require(modes.first { $0.ioModeID == 2 })
    let stop = try #require(fixture.modes.catalogs[id]?.syntheticStops.first)
    persistence.setEnabled(true, for: original.identity)
    persistence.store(smaller.descriptor, for: original.identity)
    fixture.prefs.setStoredSyntheticSize(.init(logicalWidth: stop.logicalWidth, logicalHeight: stop.logicalHeight))
    if duringRollback {
      fixture.configurator.nextModeApplyFailure = DisplayConfigError(unhonouredCommit: .init(
        requested: smaller, achieved: smaller,
        scanoutTiming: ScanoutTiming(width: 1280, height: 1024, refreshHz: 175)))
    }
    let world = fixture.world
    let replacement = ConfiguredDisplay(id: id,
      identity: DisplayConfigIdentity(vendor: 0x3669, model: 1, serial: 99, isBuiltIn: false),
      name: "Replacement", isBuiltIn: false)
    fixture.configurator.onModeApply = {
      if world.applies.count == (duringRollback ? 1 : 0) {
        world.attach(replacement, modes: modes, current: smaller,
          nativePixels: (width: 3440, height: 1440))
      }
    }
    var notices: [ModeReapplyNotice] = []
    fixture.modes.didReportReapply = { _, notice in notices.append(notice) }

    await fixture.modes.reapplyStoredModes()

    #expect(notices.isEmpty)
    #expect(fixture.synthesis.pairings.isEmpty)
    #expect(fixture.host.live().isEmpty)
  }

  /// The shape the app runs: synthesis attached, so an arrival pays the
  /// synthesis half's enumeration even with nothing stored. Still one pass.
  @Test("An arrival with synthesis attached and nothing stored enumerates once")
  func arrivalWithSynthesisAttachedEnumeratesOnce() async {
    let fixture = SynthesisFixture()
    defer { fixture.forgetPrefs() }

    fixture.world.forgetEnumerations()
    await fixture.modes.reapplyStoredModes()

    #expect(fixture.world.enumerations == [.snapshot])
    #expect(fixture.world.applies.isEmpty)
  }
}
