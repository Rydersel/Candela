import CandelaKit
import Foundation
import Testing

@Suite("Profile brightness hardware") @MainActor
struct ProfileHardwareTests {
  private let model = TestFixtures.appModel()
  private let prefs = TestFixtures.prefs(persistenceKey: "profile-hardware")
  private let writer = FakeDDCWriter()
  private let store = UserDefaultsBrightnessStore(defaults: InMemoryDefaults())

  @MainActor private final class Shade: ShadeRendering {
    var alpha: Double?
    var rejectsClear = false
    func setShadeAlpha(_ alpha: Double, on displayID: UInt32) -> Bool {
      if rejectsClear && alpha == 0 { return false }
      self.alpha = alpha
      return true
    }
    func removeShade(for displayID: UInt32) {}
    func removeAllShades() {}
    func repinFrames() {}
  }

  private func display(native: Float? = nil, shade: (any ShadeRendering)? = nil) -> AppModel.DisplayState {
    let controller = BrightnessController(
      writer: writer,
      backends: BrightnessBackends(applierNative: FakeBrightnessApplier(), hdr: nil,
                                   shade: shade ?? FakeShade(), gamma: FakeGamma(), readNative: { _ in native }),
      prefs: prefs, displayID: 7, role: native == nil ? .external : .builtIn,
      store: store, storageKey: "brightness", wireSiblings: [])
    return AppModel.DisplayState(
      display: ExternalDisplay(id: 7, name: "Test", persistenceKey: "profile-hardware"),
      controller: controller,
      volume: DDCValueController(writer: writer, command: .volume, prefs: prefs),
      contrast: DDCValueController(writer: writer, command: .contrast, prefs: prefs),
      writer: writer)
  }

  @Test func sharedDimmingCannotAffectAnExcludedMirrorMember() async {
    let state = display()
    let identity = DisplayConfigIdentity(vendor: 1, model: 2, serial: 3, isBuiltIn: false)
    model.mirrorTopology.update(MirrorTopology([
      ConfiguredDisplay(id: 8, identity: identity, name: "Main", isBuiltIn: false, isInMirrorSet: true),
      ConfiguredDisplay(id: 7, identity: identity, name: "Side", isBuiltIn: false, mirrorsDisplay: 8),
    ]))
    #expect(ProfileHardware.refusal(state, in: model)?.contains("mirroring") == true)
    await #expect(throws: AutomationError.self) {
      try await ProfileHardware.write(20, to: state, in: model, allowed: { true })
    }
    #expect(writer.writes.isEmpty)
    model.mirrorTopology.noteSynthesisMasters([8])
    #expect(ProfileHardware.refusal(state, in: model) == nil)
  }

  @Test func combinedScaleComparesMappedRegisterAndSoftwareLeg() async throws {
    let state = display()
    writer.readAnswer = (50, 100)
    let observed = try await ProfileHardware.inspect(state, target: 75, in: model)
    #expect(observed.matches)
    #expect(observed.prior == 75)
    #expect(state.controller.brightness == 1)
    ProfileHardware.adoptMatch(75, on: state)
    #expect(state.controller.brightness == 0.75)
    #expect(writer.writes.isEmpty)
    writer.readAnswer = (0, 100)
    let floor = try await ProfileHardware.inspect(state, target: 20, in: model)
    #expect(!floor.matches)
    #expect(floor.prior == nil)
    #expect(floor.warning != nil)
    #expect(try await ProfileHardware.write(20, to: state, in: model, allowed: { true }) == "applied")
    let dimmed = try await ProfileHardware.inspect(state, target: 25, in: model)
    #expect(dimmed.prior == 20)
    #expect(!dimmed.matches)
  }

  @Test func disabledReadsAndRemapsDoNotClaimVerification() async throws {
    prefs.pollingMode = .none
    let state = display()
    writer.readAnswer = (50, 100)
    let observed = try await ProfileHardware.inspect(state, target: 75, in: model)
    #expect(!observed.matches)
    #expect(observed.prior == nil)
    #expect(observed.warning != nil)
    #expect(try await ProfileHardware.write(75, to: state, in: model, allowed: { true }) == "unverified")
    var tuning = prefs.tuning(for: .brightness)
    tuning.remapCodes = [VCP.contrast]
    prefs.setTuning(tuning, for: .brightness)
    #expect(ProfileHardware.refusal(state, in: model) != nil)
    await #expect(throws: AutomationError.self) {
      try await ProfileHardware.write(50, to: state, in: model, allowed: { true })
    }
    #expect(writer.writes.count == 1)
  }

  @Test func mismatchReconcilesAchievedValueAndRetryReachesWire() async throws {
    let state = display()
    writer.readAnswer = (20, 100)
    await #expect(throws: AutomationError.self) {
      try await ProfileHardware.write(75, to: state, in: model, allowed: { true })
    }
    #expect(state.controller.brightness == 0.6)
    #expect(store.savedBrightness(for: "brightness") != 0.75)
    writer.readAnswer = (50, 100)
    #expect(try await ProfileHardware.write(75, to: state, in: model, allowed: { true }) == "applied")
    #expect(writer.writes.map(\.value) == [50, 50])
    #expect(store.savedBrightness(for: "brightness") == 0.75)
  }

  @Test func rejectedHardwareFloorDoesNotLeaveASoftwareDimOverTheAchievedValue() async {
    prefs.avoidGamma = true
    let shade = Shade()
    let state = display(shade: shade)
    writer.readAnswer = (50, 100)
    await #expect(throws: AutomationError.self) {
      try await ProfileHardware.write(20, to: state, in: model, allowed: { true })
    }
    #expect(shade.alpha == 0)
    #expect(state.controller.brightness == 0.75)
    #expect(writer.writes.count == 1)
  }

  @Test func failedDDCWriteRestoresOnlyTheSoftwareLeg() async throws {
    prefs.avoidGamma = true
    let shade = Shade()
    let state = display(shade: shade)
    state.controller.setBrightness(0.2)
    await state.controller.waitForPendingWrites()
    let before = try #require(shade.alpha)
    #expect(before > 0)
    writer.writesSucceed = false
    await #expect(throws: AutomationError.self) {
      try await ProfileHardware.write(75, to: state, in: model, allowed: { true })
    }
    #expect(shade.alpha == before)
    #expect(state.controller.brightness == 0.2)
    #expect(store.savedBrightness(for: "brightness") == 0.2)
    #expect(writer.writes.map(\.value) == [0, 50])
  }

  @Test func failedSoftwareRecoveryCannotMatchTheRegisterAlone() async throws {
    prefs.avoidGamma = true
    let shade = Shade()
    let state = display(shade: shade)
    state.controller.setBrightness(0.75)
    await state.controller.waitForPendingWrites()
    writer.writesSucceed = false
    shade.rejectsClear = true
    await #expect(throws: AutomationError.self) {
      try await ProfileHardware.write(20, to: state, in: model, allowed: { true })
    }
    writer.readAnswer = (50, 100)
    let observed = try await ProfileHardware.inspect(state, target: 75, in: model)
    #expect(!observed.matches)
    #expect(observed.prior == nil)
    #expect(observed.warning != nil)
  }

  @Test func failedDDCWriteDoesNotUndoANewerShadeChange() async throws {
    prefs.avoidGamma = true
    let shade = Shade()
    let state = display(shade: shade)
    writer.writesSucceed = false
    var manualAlpha: Double?
    await #expect(throws: AutomationError.self) {
      try await ProfileHardware.write(20, to: state, in: model) {
        if manualAlpha == nil && state.controller.brightnessRevision > 0 {
          state.controller.setBrightness(0.30)
          manualAlpha = shade.alpha
        }
        return true
      }
    }
    await state.controller.waitForPendingWrites()
    #expect(manualAlpha != nil)
    #expect(shade.alpha == manualAlpha)
    #expect(state.controller.brightness == 0.30)
    #expect(store.savedBrightness(for: "brightness") == 0.30)
  }

  @Test func parkedPreferenceDoesNotDisambiguateACombinedFloor() async throws {
    store.saveBrightness(0.2, for: "brightness")
    let state = display()
    #expect(state.controller.brightness == 0.5)
    writer.readAnswer = (0, 100)
    let observed = try await ProfileHardware.inspect(state, target: 75, in: model)
    #expect(observed.prior == nil)
    #expect(observed.warning != nil)
  }

  @Test func nativeReadBelowMinimumCannotRoundUpIntoUndo() async throws {
    let state = display(native: 0.099)
    let observed = try await ProfileHardware.inspect(state, target: 10, in: model)
    #expect(!observed.matches)
    #expect(observed.prior == nil)
    #expect(observed.warning != nil)
    await #expect(throws: AutomationError.self) {
      try await ProfileHardware.write(10, to: state, in: model, allowed: { true })
    }
    #expect(writer.writes.isEmpty)
  }

  @Test func aStoredPreferenceAloneCannotConfirmTheCurrentProfile() async throws {
    store.saveBrightness(0.75, for: "brightness")
    let state = display()
    #expect(state.controller.brightness == 0.75)
    #expect(!state.controller.profileBrightnessKnown)
    writer.readAnswer = (50, 100)
    await state.controller.refreshFromHardware()
    #expect(state.controller.profileBrightnessKnown)
    #expect(writer.writes.isEmpty)
  }

  @Test func laterGestureWinsEvenWhenItRepeatsTheProfileRequest() async {
    let state = display()
    writer.readAnswer = (10, 100)
    var edited = false
    await #expect(throws: AutomationError.self) {
      try await ProfileHardware.write(75, to: state, in: model) {
        if !edited && state.controller.brightnessRevision > 0 {
          edited = true
          state.controller.setBrightness(0.75)
        }
        return true
      }
    }
    await state.controller.waitForPendingWrites()
    #expect(edited)
    #expect(state.controller.brightness == 0.75)
    #expect(store.savedBrightness(for: "brightness") == 0.75)
  }

  @Test func softwareGesturesInvalidateUndoAndNeverTouchDDC() async throws {
    prefs.forceSoftware = true
    let state = display()
    #expect(try await ProfileHardware.write(65, to: state, in: model, allowed: { true }) == "software_only")
    let first = state.controller.brightnessRevision
    state.controller.setBrightness(0.65)
    #expect(state.controller.brightnessRevision != first)
    let observed = try await ProfileHardware.inspect(state, target: 65, in: model)
    #expect(observed.matches)
    #expect(observed.prior == 65)
    #expect(writer.writes.isEmpty)
  }
}
