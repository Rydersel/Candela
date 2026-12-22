import CandelaKit
import Foundation
import Testing

@Suite("Display automation") @MainActor
struct DisplayCommandsTests {
  @Test func grantsAreSeparateAndDependOnDisplayReadAccess() {
    let policy = AutomationPolicy(defaults: InMemoryDefaults())
    typealias Action = DisplayCommands.Action
    policy.brightness = true
    #expect(!Action.brightness.allowed(by: policy))
    policy.enabled = true
    #expect(!Action.brightness.allowed(by: policy))
    policy.readDisplays = true
    #expect(Action.list.allowed(by: policy))
    #expect(Action.info.allowed(by: policy))
    #expect(Action.modes.allowed(by: policy))
    #expect(Action.brightness.allowed(by: policy))
    #expect(!Action.contrast.allowed(by: policy))
    #expect(!Action.mute.allowed(by: policy))
    #expect(!Action.volume.allowed(by: policy))
    #expect(!Action.hdr.allowed(by: policy))
    #expect(!Action.mode.allowed(by: policy))
    policy.configuration = true
    #expect(Action.mode.allowed(by: policy))
    #expect(Action.hdr.allowed(by: policy))
    policy.enabled = false
    #expect(!Action.mode.allowed(by: policy))
  }

  @Test func missingTargetsNeverFallBackAndDenialPrecedesDiscovery() async throws {
    let model = TestFixtures.appModel()
    let policy = AutomationPolicy(defaults: InMemoryDefaults())
    func check(_ args: [String], code: String) async {
      do {
        _ = try await DisplayCommands.run(args, model: model, policy: policy)
        Issue.record("Unexpected display command success")
      } catch {
        #expect((error as? AutomationError)?.code == code)
      }
    }
    await check(["list"], code: "permission_denied")
    policy.enabled = true
    policy.readDisplays = true
    await check(["volume", "7", "10"], code: "permission_denied")
    await check(["resolution", "7", "1920x1080"], code: "permission_denied")
    await check(["resolution", "7", "1920x1080", "--dry-run"], code: "display_not_found")
    await check(["resolution", "7", "1920x1080", "--dry-run", "--apply"], code: "invalid_arguments")
    policy.audio = true
    await check(["volume", "7", "10"], code: "display_not_found")
    await check(["info", "all"], code: "invalid_arguments")
    await check(["info", "0"], code: "invalid_arguments")
    await check(["list", "7"], code: "invalid_arguments")
    await check(["volume", "7", "10", "20"], code: "invalid_arguments")
    let result = try await DisplayCommands.run(["list"], model: model, policy: policy)
    #expect(JSONSerialization.isValidJSONObject(result))
  }

  @Test func targetsResolveExactlyOnceAndHandleReconnection() throws {
    let first = TestFixtures.displayState(id: 7, name: "Left", persistenceKey: "display-cli-left")
    let second = TestFixtures.displayState(id: 8, name: "Right", persistenceKey: "display-cli-right")
    let duplicate = TestFixtures.displayState(id: 9, name: "Right", persistenceKey: "display-cli-right")
    let selector = DisplayCommands.selector(for: second)
    #expect(!selector.contains("display-cli-right"))
    #expect(selector == DisplayCommands.selector(for: duplicate))
    let pair = [first, second]
    func id(_ target: String, _ states: [AppModel.DisplayState]) throws -> UInt32 {
      try DisplayCommands.resolve(target, in: states, builtIn: first.id, primary: second.id).id
    }
    #expect(try id("builtin", pair) == first.id)
    #expect(try id("primary", pair) == second.id)
    #expect(try id("Right", pair) == second.id)
    #expect(try id("7", pair) == first.id)
    #expect(try id(selector, [duplicate]) == duplicate.id)
    #expect(throws: AutomationError.self) { try id("right", pair) }
    #expect(throws: AutomationError.self) { try id("Right", pair + [duplicate]) }
    #expect(throws: AutomationError.self) { try id(selector, pair + [duplicate]) }
    #expect(throws: AutomationError.self) { try id("builtin", [second]) }
  }

  @Test func signedAdjustmentsRespectEachFloorAndDoNotOverflow() throws {
    func target(_ action: DisplayCommands.Action, _ step: String, _ prior: Double) throws -> Int {
      try DisplayCommands.sliderChange(action, argument: step, muted: false, current: { prior }).target
    }
    #expect(try target(.brightness, "+8", 0.52) == 60)
    #expect(try target(.brightness, "-20", 0.15) == 10)
    #expect(try target(.volume, "-20", 0.15) == 1)
    #expect(try target(.contrast, "-20", 0.15) == 0)
    #expect(try target(.contrast, "+10", 0.95) == 100)
    #expect(throws: AutomationError.self) { try target(.brightness, "-5", 0.03) }
    #expect(throws: AutomationError.self) { try target(.brightness, "-1", 0.099) }
    var reads = 0
    for input in ["+", "-", "++3", "-0", "+101", "-101", "+99999999999999999999", "0", "nan"] {
      #expect(throws: AutomationError.self) {
        try DisplayCommands.sliderChange(.brightness, argument: input, muted: false) {
          reads += 1
          return 0.8
        }
      }
    }
    #expect(reads == 0)
  }

  @Test func relativeVolumeNeverUnmutes() throws {
    for input in ["+5", "-5"] {
      #expect(throws: AutomationError.self) {
        try DisplayCommands.sliderChange(.volume, argument: input, muted: true, current: { 0.5 })
      }
    }
    let absolute = try DisplayCommands.sliderChange(.volume, argument: "12", muted: true, current: { 0.5 })
    #expect(absolute.prior == 50)
    #expect(absolute.target == 12)
  }

  @Test func automationLeavesRenderedSizesAndOutstandingPreviewsAlone() {
    #expect(DisplayCommands.modeRefusal(engaged: true, pending: false, canConfirm: true) != nil)
    #expect(DisplayCommands.modeRefusal(engaged: false, pending: true, canConfirm: true) != nil)
    #expect(DisplayCommands.modeRefusal(engaged: false, pending: false, canConfirm: false) != nil)
    #expect(DisplayCommands.modeRefusal(engaged: false, pending: false, canConfirm: true) == nil)
  }

  @Test func resolutionRequiresASingleLogicalSizeScaleAndRateMatch() throws {
    typealias Resolution = DisplayCommands.Resolution
    func mode(_ id: Int32, scale: Int, hz: Double) -> DisplayMode {
      DisplayMode(ioModeID: id, logicalWidth: 1920, logicalHeight: 1080,
                  pixelWidth: 1920 * scale, pixelHeight: 1080 * scale, refreshHz: hz, isNative: false)
    }
    let modes = [mode(1, scale: 1, hz: 60), mode(2, scale: 2, hz: 59.94), mode(3, scale: 2, hz: 60)]
    let request = try Resolution(["1920x1080", "--dry-run", "--hz", "59.94", "--hidpi"])
    #expect(request.dryRun)
    #expect(try request.match(modes).ioModeID == 2)
    #expect(try Resolution(["1920x1080", "--lodpi"]).match(modes).ioModeID == 1)
    #expect(throws: AutomationError.self) { try Resolution(["3840x2160"]).match(modes) }
    do {
      _ = try Resolution(["1920x1080", "--hidpi"]).match(modes)
      Issue.record("Ambiguous refresh rates must not choose a mode")
    } catch let error as AutomationError {
      #expect(error.code == "ambiguous_resolution")
      #expect(error.message.contains("59.94"))
      #expect(error.message.contains("60.0"))
    }
    for args in [["--hidpi", "--lodpi"], ["--hz"], ["--hz", "nan"], ["--hz", "inf"],
                 ["--hz", "0"], ["--hz", "60", "--hz", "60"], ["--dry-run", "--dry-run"]] {
      #expect(throws: AutomationError.self) { try Resolution(["1920x1080"] + args) }
    }
  }

  @Test func percentagesNeverClampMistakesToBlackOrMute() throws {
    for text in ["", "-1", "0", "101", "nan", "1.2", "5e1"] {
      #expect(throws: AutomationError.self) { try DisplayCommands.percentage(text, minimum: 1) }
    }
    #expect(throws: AutomationError.self) { try DisplayCommands.percentage("9", minimum: 10) }
    #expect(try DisplayCommands.percentage("10", minimum: 10) == 0.1)
    #expect(try DisplayCommands.percentage("100", minimum: 1) == 1)
    #expect(try DisplayCommands.percentage("0", minimum: 0) == 0)
  }

  @Test func verificationDistinguishesNoEvidenceFromWrongRegisterValue() async throws {
    let state = TestFixtures.displayState()
    let writer = try #require(state.writer as? FakeDDCWriter)
    let prefs = TestFixtures.prefs(persistenceKey: state.display.persistenceKey)
    var readback: [String: Double]?
    func check() async throws -> String {
      try await DisplayCommands.verify(state, code: VCP.contrast, expected: 42, prefs: prefs,
                                       readback: { readback = $0 })
    }
    #expect(try await check() == "unavailable")
    writer.readAnswer = (0, 0)
    #expect(try await check() == "unavailable")
    writer.readAnswer = (40, 100)
    await #expect(throws: AutomationError.self) { try await check() }
    #expect(readback == nil)
    writer.readAnswer = (42, 100)
    #expect(try await check() == "ddc_register")
    #expect(readback == ["register": Double(VCP.contrast), "current": 42, "maximum": 100])
    prefs.pollingMode = .none
    #expect(try await check() == "unavailable")
  }

  @Test func repeatedMuteDoesNotToggleAndASeparateVolumeRequestUnmutes() async throws {
    let model = TestFixtures.appModel()
    let state = TestFixtures.displayState(persistenceKey: "display-cli-mute-test")
    let writer = try #require(state.writer as? FakeDDCWriter)
    writer.readAnswer = (0, 100)
    for _ in 0..<2 {
      let result = try await DisplayCommands.write(
        .mute, argument: "on", state: state, model: model, current: { true })
      #expect(result == "ddc_register")
      #expect(state.volume.isMuted)
    }
    #expect(writer.writes.count == 1)
    #expect(writer.writes.first?.command == VCP.audioSpeakerVolume)
    writer.readAnswer = (25, 100)
    _ = try await DisplayCommands.write(
      .volume, argument: "25", state: state, model: model, current: { true })
    #expect(!state.volume.isMuted)
    #expect(writer.writes.last?.value == 25)
  }

  @Test func failedSliderCommandsCanRetryTheSameValueWithoutReadback() async throws {
    let model = TestFixtures.appModel()
    for action in [DisplayCommands.Action.volume, .contrast] {
      let state = TestFixtures.displayState(persistenceKey: "cli-retry-\(action.rawValue)")
      let writer = try #require(state.writer as? FakeDDCWriter)
      writer.writesSucceed = false
      do {
        _ = try await DisplayCommands.write(action, argument: "25", state: state, model: model, current: { true })
        Issue.record("A failed write must not report success")
      } catch let error as AutomationError {
        #expect(error.code == "write_failed")
      }
      writer.writesSucceed = true
      let result = try await DisplayCommands.write(action, argument: "25", state: state, model: model, current: { true })
      #expect(result == "unavailable")
      #expect(writer.writes.map(\.value) == [25, 25])
    }
  }

  /// The two queues can write concurrently. Fail only the mute register
  /// on the first attempt in each direction.
  private actor IntermittentMuteWriter: DDCWriting {
    let code: UInt8
    private(set) var attempts = 0

    init(dedicated: Bool) { code = dedicated ? VCP.audioMuteScreenBlank : VCP.audioSpeakerVolume }

    func write(command: UInt8, value: UInt16) async -> Bool {
      guard command == code else { return true }
      attempts += 1
      return attempts.isMultiple(of: 2)
    }

    func read(command: UInt8) async -> (current: UInt16, max: UInt16)? { nil }
  }

  @Test(arguments: [true, false])
  func failedMuteCommandsKeepRecoveryAndCanRetry(dedicated: Bool) async throws {
    let model = TestFixtures.appModel()
    let base = TestFixtures.displayState(persistenceKey: "cli-mute-retry")
    let writer = IntermittentMuteWriter(dedicated: dedicated)
    let prefs = TestFixtures.prefs(persistenceKey: base.display.persistenceKey)
    prefs.enableMuteUnmute = dedicated
    let volume = DDCValueController(writer: writer, command: .volume, prefs: prefs)
    let state = AppModel.DisplayState(display: base.display, controller: base.controller,
                                      volume: volume, contrast: base.contrast, writer: writer)
    for argument in ["on", "off"] {
      do {
        _ = try await DisplayCommands.write(.mute, argument: argument, state: state, model: model, current: { true })
        Issue.record("A failed mute command must not report success")
      } catch let error as AutomationError {
        #expect(error.code == "write_failed")
      }
      #expect(volume.isMuted && prefs.muted)
      _ = try await DisplayCommands.write(.mute, argument: argument, state: state, model: model, current: { true })
      #expect(volume.isMuted == (argument == "on"))
    }
    #expect(await writer.attempts == 4)
  }

  @Test func hdrHidesStaleDDCValuesAndExplainsRejectedCommands() async throws {
    let model = TestFixtures.appModel()
    let policy = AutomationPolicy(defaults: InMemoryDefaults())
    policy.enabled = true
    policy.readDisplays = true
    policy.audio = true
    policy.contrast = true
    let hdr = FakeHDR()
    let state = TestFixtures.displayState(persistenceKey: "cli-hdr-test", hdr: hdr)
    _ = await hdr.setHDR(displayID: state.id, enabled: true)
    await state.controller.noteHDRStateMayHaveChanged()
    let fields = DisplayCommands.controls(state, model: model, policy: policy)
    let reasons = try #require(fields["unavailableActions"] as? [String: String])
    for key in ["volume", "mute", "contrast"] {
      #expect(reasons[key]?.contains("HDR") == true)
    }
    #expect(fields["volume"] == nil)
    #expect(fields["muted"] == nil)
    #expect(fields["contrast"] == nil)
    do {
      _ = try await DisplayCommands.write(
        .volume, argument: "50", state: state, model: model, current: { true })
      Issue.record("Volume was accepted while HDR was engaged")
    } catch let error as AutomationError {
      #expect(error.message == reasons["volume"])
    }
  }

  @Test func actionDiscoverySeparatesControllerValuesFromPermissions() throws {
    let model = TestFixtures.appModel()
    let policy = AutomationPolicy(defaults: InMemoryDefaults())
    policy.enabled = true
    policy.readDisplays = true
    let state = TestFixtures.displayState(persistenceKey: "cli-volume-test")
    let readOnly = DisplayCommands.controls(state, model: model, policy: policy)
    #expect(readOnly["volume"] != nil)
    #expect((readOnly["availableActions"] as? [String])?.isEmpty == true)
    policy.audio = true
    let writable = DisplayCommands.controls(state, model: model, policy: policy)
    let available = try #require(writable["availableActions"] as? [String])
    #expect(available.contains("volume"))
    #expect(!available.contains("contrast"))
    #expect(JSONSerialization.isValidJSONObject(writable))
  }

  @Test func requestedHDRStateDoesNotToggleWhenAlreadySatisfied() async {
    let hdr = FakeHDR()
    let state = TestFixtures.displayState(hdr: hdr)
    await state.controller.noteHDRStateMayHaveChanged()
    let action = HDRShortcutAction(gate: .init(), target: { _ in state })
    let result = await action.change(state, desired: false)
    #expect(result == .changed(name: PanelView.title(for: state.display), enabled: false))
    #expect(await hdr.enabled == false)
  }
}
