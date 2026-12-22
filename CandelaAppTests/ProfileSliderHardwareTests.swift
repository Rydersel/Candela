import CandelaKit
import Foundation
import Testing

@Suite("Contrast and volume profile hardware") @MainActor
struct ProfileSliderHardwareTests {
  private typealias Hardware = ProfileSliderHardware
  private let model = TestFixtures.appModel()
  private let prefs = TestFixtures.prefs(persistenceKey: "profile-slider")
  private let writer = FakeDDCWriter()
  private let store = UserDefaultsBrightnessStore(defaults: InMemoryDefaults())

  private func display(using wire: (any DDCWriting)? = nil) -> AppModel.DisplayState {
    let wire = wire ?? writer
    let controller = BrightnessController(
      writer: wire, backends: BrightnessBackends(
        applierNative: FakeBrightnessApplier(), hdr: FakeHDR(), shade: FakeShade(), gamma: FakeGamma()),
      prefs: prefs, displayID: 7, role: .external, wireSiblings: [])
    return AppModel.DisplayState(
      display: ExternalDisplay(id: 7, name: "Test", persistenceKey: "profile-slider"),
      controller: controller,
      volume: DDCValueController(
        writer: wire, command: .volume, prefs: prefs, store: store, storageKey: "volume"),
      contrast: DDCValueController(
        writer: wire, command: .contrast, prefs: prefs, store: store, storageKey: "contrast"),
      writer: wire)
  }

  @Test func inspectionDoesNotAdoptDefaultsOrChangePreferences() async throws {
    let state = display()
    #expect(Hardware.level(.volume, state: state) == nil)
    #expect(Hardware.level(.contrast, state: state) == nil)
    writer.readAnswer = (40, 100)
    let result = try await Hardware.inspect(.contrast, state: state, target: 40, in: model)
    #expect(result.matches && result.prior == 40)
    #expect(store.savedBrightness(for: "contrast") == nil)
    #expect(Hardware.level(.contrast, state: state) == nil)
    Hardware.adoptMatch(.contrast, level: 40, state: state)
    #expect(Hardware.level(.contrast, state: state) == 40)
    #expect(store.savedBrightness(for: "contrast") == 0.4)
    #expect(writer.writes.isEmpty)
  }

  @Test func contrastUsesTheControllerScaleAndNeverGuessesAnAmbiguousUndo() async throws {
    prefs.startupAction = .read
    let state = display()
    var tuning = prefs.tuning(for: .contrast)
    tuning.maxDDCOverride = 50
    prefs.setTuning(tuning, for: .contrast)
    writer.readAnswer = (20, 50)
    let result = try await Hardware.inspect(.contrast, state: state, target: 80, in: model)
    #expect(result.prior == nil && result.warning != nil)
    await state.contrast.refreshFromHardware()
    let sampled = try await Hardware.inspect(.contrast, state: state, target: 80, in: model)
    #expect(sampled.prior == 40)
    writer.readAnswer = (40, 50)
    #expect(try await Hardware.write(.contrast, level: 80, state: state, in: model) { true } == "applied")
    #expect(writer.writes.map(\.command) == [VCP.contrast])
    #expect(writer.writes.map(\.value) == [40])
    #expect(Hardware.level(.contrast, state: state) == 80)
  }

  @Test func explicitReadLearnsTheScaleWithoutChangingTheSliderOrRestoreTarget() async throws {
    let state = display()
    writer.readAnswer = (20, 50)
    let result = try await Hardware.refresh(.contrast, state: state, in: model) { true }
    #expect(result == 40)
    #expect(Hardware.known(.contrast, state: state))
    #expect(state.contrast.value == 0.75)
    #expect(state.contrast.readMax == 50)
    #expect(store.savedBrightness(for: "contrast") == nil)
    #expect(writer.writes.isEmpty)
  }

  @Test func staleReadCannotChangeTheCachedLevelOrScale() async {
    let state = display()
    writer.readAnswer = (20, 50)
    var checks = 0
    await #expect(throws: AutomationError.self) {
      try await Hardware.refresh(.volume, state: state, in: model) {
        checks += 1
        return checks == 1
      }
    }
    #expect(state.volume.readMax == nil)
    #expect(Hardware.level(.volume, state: state) == nil)
    #expect(writer.writes.isEmpty)
  }

  @Test func mismatchDoesNotPersistAndRetryReachesTheWire() async throws {
    let state = display()
    writer.readAnswer = (65, 100)
    await #expect(throws: AutomationError.self) {
      try await Hardware.write(.contrast, level: 75, state: state, in: model) { true }
    }
    #expect(store.savedBrightness(for: "contrast") == nil)
    #expect(Hardware.level(.contrast, state: state) == nil)
    writer.readAnswer = (75, 100)
    #expect(try await Hardware.write(.contrast, level: 75, state: state, in: model) { true } == "applied")
    #expect(writer.writes.map(\.value) == [75, 75])
    #expect(store.savedBrightness(for: "contrast") == 0.75)
  }

  @Test func disabledReadsAllowOnlyUnverifiedContrast() async throws {
    prefs.pollingMode = .none
    let state = display()
    writer.readAnswer = (40, 100)
    #expect(Hardware.refusal(.volume, state: state, in: model) != nil)
    #expect(try await Hardware.write(.contrast, level: 40, state: state, in: model) { true } == "unverified")
    #expect(Hardware.level(.contrast, state: state) == nil)
    #expect(store.savedBrightness(for: "contrast") == nil)
  }

  @Test func unsafeVolumeIsRejectedBeforeAnyWrite() async {
    let state = display()
    for answer in [nil, (0, 100), (2, 0), (101, 100)] as [(UInt16, UInt16)?] {
      writer.readAnswer = answer
      await #expect(throws: AutomationError.self) {
        try await Hardware.write(.volume, level: 40, state: state, in: model) { true }
      }
    }
    writer.readAnswer = (45, 100)
    await #expect(throws: AutomationError.self) {
      try await Hardware.write(.volume, level: 0, state: state, in: model) { true }
    }
    var tuning = prefs.tuning(for: .volume)
    tuning.invert = true
    prefs.setTuning(tuning, for: .volume)
    await #expect(throws: AutomationError.self) {
      try await Hardware.write(.volume, level: 100, state: state, in: model) { true }
    }
    #expect(!state.volume.submitProfileValue(1))
    tuning.invert = false
    tuning.minDDCOverride = 10
    prefs.setTuning(tuning, for: .volume)
    writer.readAnswer = (5, 100)
    await #expect(throws: AutomationError.self) {
      try await Hardware.write(.volume, level: 40, state: state, in: model) { true }
    }
    #expect(!state.volume.isMuted)
    #expect(writer.writes.isEmpty)
  }

  @Test func theDrainCannotReplayAFailedProfileVolume() async {
    let state = display()
    writer.writesSucceed = false
    writer.readAnswer = (20, 100)
    await #expect(throws: AutomationError.self) {
      try await Hardware.write(.volume, level: 40, state: state, in: model) { true }
    }
    writer.writesSucceed = true
    writer.readAnswer = (0, 100)
    _ = await state.volume.drainPendingWrites()
    #expect(writer.writes.map(\.value) == [40])
    #expect(store.savedBrightness(for: "volume") == nil)
  }

  @Test func disabledRemappedMutedAndHDRControlsStayBlocked() async {
    prefs.muted = true
    let state = display()
    #expect(Hardware.refusal(.volume, state: state, in: model) != nil)
    #expect(!state.volume.submitProfileValue(0.4))
    #expect(state.volume.isMuted)
    prefs.muted = false
    let other = display()
    other.volume.setValueWireSupport { .unsupported }
    #expect(Hardware.refusal(.volume, state: other, in: model) != nil)
    var tuning = prefs.tuning(for: .contrast)
    tuning.remapCodes = [VCP.audioSpeakerVolume]
    prefs.setTuning(tuning, for: .contrast)
    #expect(Hardware.refusal(.contrast, state: state, in: model) != nil)
    tuning.remapCodes = []
    prefs.setTuning(tuning, for: .contrast)
    #expect(await state.controller.setTransientHDR(true, settle: .zero))
    #expect(Hardware.refusal(.contrast, state: state, in: model) != nil)
    #expect(writer.writes.isEmpty)
  }

  private actor Speaker: DDCWriting {
    private var volume: UInt16 = 30
    private var volumeAfterNextRead: UInt16?
    private var contrast: UInt16 = 55
    private var mute: UInt16 = 2
    private(set) var commands: [UInt8] = []
    func setMute(_ value: UInt16) { mute = value }
    func changeVolumeAfterNextRead(to value: UInt16) { volumeAfterNextRead = value }
    func read(command: UInt8) async -> (current: UInt16, max: UInt16)? {
      if command == VCP.contrast { return (contrast, 100) }
      if command == VCP.audioMuteScreenBlank { return (mute, 2) }
      let observed = volume
      if let next = volumeAfterNextRead {
        volume = next
        volumeAfterNextRead = nil
      }
      return (observed, 100)
    }
    func write(command: UInt8, value: UInt16) async -> Bool {
      commands.append(command)
      if command == VCP.contrast { contrast = value } else { volume = value }
      return true
    }
  }

  @Test(arguments: [5, 20])
  func applyRespectsMonitorVolumeChangesAfterInspection(newVolume: Int) async throws {
    let speaker = Speaker()
    let state = display(using: speaker)
    let key = state.display.persistenceKey
    let source = ProfileSource(key: key, name: "Test", level: 70, visible: true, reason: nil,
                               values: [.volume: .init(level: 30, reason: nil)])
    let profile = DisplayProfile(id: UUID(), name: "Evening", targets: [
      ProfileTarget(key: key, name: "Test", level: 20, control: .volume),
    ])
    let operation = ProfileApply(states: { _ in [state] }, sources: { _ in [source] })
    await speaker.changeVolumeAfterNextRead(to: UInt16(newVolume))
    let result = try await operation.apply(profile, in: model, automation: false) { _ in false }
    #expect(!result.success)
    #expect(!operation.canUndo)
    #expect(await speaker.commands.isEmpty)
    #expect(await speaker.read(command: VCP.audioSpeakerVolume)?.current == UInt16(newVolume))
  }

  @Test func undoRespectsMonitorVolumeChangedBetweenInspectionAndFinalRead() async throws {
    let speaker = Speaker()
    let state = display(using: speaker)
    let key = state.display.persistenceKey
    let source = ProfileSource(key: key, name: "Test", level: 70, visible: true, reason: nil,
                               values: [.volume: .init(level: 30, reason: nil)])
    let profile = DisplayProfile(id: UUID(), name: "Evening", targets: [
      ProfileTarget(key: key, name: "Test", level: 20, control: .volume),
    ])
    let operation = ProfileApply(states: { _ in [state] }, sources: { _ in [source] })
    let applied = try await operation.apply(profile, in: model, automation: false) { _ in false }
    #expect(applied.success)
    await speaker.changeVolumeAfterNextRead(to: 5)
    let undone = try await operation.undo(in: model)
    #expect(undone.rows.map(\.state) == ["skipped"])
    #expect(await speaker.commands == [VCP.audioSpeakerVolume])
    #expect(await speaker.read(command: VCP.audioSpeakerVolume)?.current == 5)
  }

  @Test func undoProtectsOnlyTheControlEditedAfterApplying() async throws {
    let speaker = Speaker()
    let state = display(using: speaker)
    let key = state.display.persistenceKey
    let source = ProfileSource(key: key, name: "Test", level: 70, visible: true, reason: nil,
      values: [.contrast: .init(level: 55, reason: nil), .volume: .init(level: 30, reason: nil)])
    let profile = DisplayProfile(id: UUID(), name: "Evening", targets: [
      ProfileTarget(key: key, name: "Test", level: 45, control: .contrast),
      ProfileTarget(key: key, name: "Test", level: 20, control: .volume),
    ])
    let operation = ProfileApply(states: { _ in [state] }, sources: { _ in [source] })
    let result = try await operation.apply(profile, in: model, automation: false) { _ in false }
    #expect(result.rows.map(\.state) == ["applied", "applied"])
    #expect(result.message == "Applied 2 settings.")
    state.contrast.setValue(0.70)
    await state.contrast.waitForPendingWrites()
    let undone = try await operation.undo(in: model)
    #expect(undone.rows.map(\.state) == ["skipped", "applied"])
    #expect(state.contrast.value == 0.70)
    #expect(state.volume.value == 0.30)
    #expect(await speaker.commands == [VCP.contrast, VCP.audioSpeakerVolume, VCP.contrast, VCP.audioSpeakerVolume])
  }

  @Test func aMonitorMutedAfterReviewIsNeverUnmutedByApplyOrUndo() async throws {
    prefs.enableMuteUnmute = true
    let speaker = Speaker()
    let state = display(using: speaker)
    let result = try await Hardware.inspect(.volume, state: state, target: 40, in: model)
    #expect(result.prior == 30)
    await speaker.setMute(1)
    await #expect(throws: AutomationError.self) {
      try await Hardware.write(.volume, level: 40, state: state, in: model) { true }
    }
    #expect(await speaker.commands.isEmpty)
    await speaker.setMute(2)
    #expect(try await Hardware.write(.volume, level: 40, state: state, in: model) { true } == "applied")
    #expect(store.savedBrightness(for: "volume") == 0.4)
    #expect(Hardware.level(.volume, state: state) == 40)
    #expect(try await Hardware.write(.volume, level: 30, state: state, in: model) { true } == "applied")
    #expect(await speaker.commands == [VCP.audioSpeakerVolume, VCP.audioSpeakerVolume])
  }

  @Test func aSliderEditCanBeCapturedWithoutClaimingReadback() async {
    let state = display()
    state.contrast.setValue(0.45)
    await state.contrast.waitForPendingWrites()
    // Menu close rebinds the existing controller before presenting the editor.
    state.contrast.rebind(writer: FakeDDCWriter(), panelIdentity: nil)
    await state.contrast.refreshFromHardware()
    #expect(Hardware.level(.contrast, state: state) == 45)
    #expect(!Hardware.known(.contrast, state: state))
    Hardware.adoptMatch(.contrast, level: 45, state: state)
    #expect(Hardware.known(.contrast, state: state))
  }

  @Test func menuRefreshPreservesOnlySuccessfulEditsOnTheSameDisplay() async {
    let state = display()
    state.volume.setValue(0.3)
    state.volume.rebind(writer: writer, panelIdentity: nil)
    await state.volume.waitForPendingWrites()
    #expect(Hardware.level(.volume, state: state) == 30)
    #expect(!Hardware.known(.volume, state: state))
    state.volume.rebind(writer: writer, panelIdentity: "replacement")
    #expect(Hardware.level(.volume, state: state) == nil)

    writer.writesSucceed = false
    state.volume.setValue(0.4)
    await state.volume.waitForPendingWrites()
    state.volume.rebind(writer: writer, panelIdentity: "replacement")
    #expect(Hardware.level(.volume, state: state) == nil)
  }

  @Test func revisionsTrackOnlyTheSelectedControl() async {
    let state = display()
    let before = Hardware.revision(.contrast, state: state)
    state.volume.setValue(0.5)
    await state.volume.waitForPendingWrites()
    #expect(before.stillOwns(Hardware.revision(.contrast, state: state)))
    state.contrast.setValue(0.5)
    state.contrast.setValue(before.value)
    await state.contrast.waitForPendingWrites()
    #expect(!before.stillOwns(Hardware.revision(.contrast, state: state)))
  }
}
