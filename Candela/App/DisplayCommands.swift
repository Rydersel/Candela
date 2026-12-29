import CandelaKit
import CoreGraphics
import CryptoKit
import Foundation

/// The CLI is another client of the live controllers. No second discovery pass,
/// writer, or fallback from a missing ID to whichever panel is now primary.
@MainActor
enum DisplayCommands {
  enum Action: String {
    case list, info, modes, brightness, contrast, volume, mute, hdr, mode, resolution

    @MainActor func allowed(by policy: AutomationPolicy) -> Bool {
      guard policy.enabled, policy.readDisplays else { return false }
      switch self {
      case .list, .info, .modes: return true
      case .brightness: return policy.brightness
      case .contrast: return policy.contrast
      case .volume, .mute: return policy.audio
      case .mode, .resolution, .hdr: return policy.configuration
      }
    }
  }

  private static var busy: AutomationError {
    AutomationError("display_busy", "Wait for the current display operation to finish.")
  }

  private static var unavailable: AutomationError {
    AutomationError("unavailable", "This control is unavailable on the selected display.")
  }

  private static var changed: AutomationError {
    AutomationError("display_changed", "The display changed. Check display list again.")
  }

  private static var mismatch: AutomationError {
    AutomationError("readback_mismatch", "The display reported a different value. Check the display.")
  }

  /// Persistence keys can contain serial numbers. Give scripts a stable
  /// handle without copying those numbers into logs and shell history.
  static func selector(for state: AppModel.DisplayState) -> String {
    let digest = SHA256.hash(data: Data(state.display.persistenceKey.utf8))
    return "panel-" + digest.prefix(12).map { String(format: "%02x", $0) }.joined()
  }

  static func resolve(
    _ target: String, in states: [AppModel.DisplayState], builtIn: CGDirectDisplayID?,
    primary: CGDirectDisplayID
  ) throws -> AppModel.DisplayState {
    let matches: [AppModel.DisplayState]
    if target.isEmpty || target == "all" {
      throw AutomationError("invalid_arguments", "Choose one display from candela display list.")
    } else if target == "builtin" {
      matches = states.filter { $0.id == builtIn }
    } else if target == "primary" {
      matches = states.filter { $0.id == primary }
    } else if target.allSatisfy({ $0.isASCII && $0.isNumber }) {
      guard let id = CGDirectDisplayID(target), id > 0 else {
        throw AutomationError("invalid_arguments", "Use a positive display ID.")
      }
      matches = states.filter { $0.id == id }
    } else if target.hasPrefix("panel-"), target.count == 30,
              target.dropFirst(6).allSatisfy({ $0.isHexDigit }) {
      matches = states.filter { selector(for: $0) == target }
    } else {
      matches = states.filter { PanelView.title(for: $0.display) == target }
    }
    guard let match = matches.first else {
      throw AutomationError("display_not_found", "Run candela display list for current display IDs.")
    }
    guard matches.count == 1 else {
      let choices = matches.map { String($0.id) }.joined(separator: ", ")
      throw AutomationError("ambiguous_display", "Multiple displays match. Choose one ID from \(choices).")
    }
    return match
  }

  struct Resolution {
    let width: Int
    let height: Int
    private(set) var hiDPI: Bool?
    private(set) var hz: Double?
    private(set) var dryRun = false

    init(_ args: [String]) throws {
      let usage = AutomationError(
        "invalid_arguments", "Use WIDTHxHEIGHT [--hidpi|--lodpi] [--hz HZ] [--dry-run].")
      let dimensions = args.first?.split(separator: "x", omittingEmptySubsequences: false) ?? []
      guard dimensions.count == 2, let width = Int(dimensions[0]), width > 0,
            let height = Int(dimensions[1]), height > 0 else { throw usage }
      self.width = width
      self.height = height
      var options = args.dropFirst()
      while let option = options.popFirst() {
        switch option {
        case "--hidpi", "--lodpi":
          guard hiDPI == nil else { throw usage }
          hiDPI = option == "--hidpi"
        case "--hz":
          guard hz == nil, let text = options.popFirst(), let rate = Double(text),
                rate.isFinite, rate > 0, DisplayMode.quantizedRefresh(rate) > 0 else { throw usage }
          hz = DisplayMode.quantizedRefresh(rate)
        case "--dry-run":
          guard !dryRun else { throw usage }
          dryRun = true
        default: throw usage
        }
      }
    }

    func match(_ modes: [DisplayMode]) throws -> DisplayMode {
      let candidates = modes.filter { !$0.isSynthesized }
      let size = candidates.filter { $0.logicalWidth == width && $0.logicalHeight == height }
      let matching = size.filter {
        (hiDPI == nil || $0.isHiDPI == hiDPI) &&
          (hz == nil || DisplayMode.quantizedRefresh($0.refreshHz) == hz)
      }
      if matching.count == 1 { return matching[0] }
      let alternatives = matching.isEmpty ? (size.isEmpty ? candidates : size) : matching
      let choices = alternatives.prefix(6).map { mode in
        let scale = mode.isHiDPI ? "HiDPI" : "LoDPI"
        let rate = mode.refreshHz > 0 ? " \(mode.refreshHz) Hz" : ""
        return "\(mode.ioModeID) (\(mode.logicalWidth)x\(mode.logicalHeight) \(scale)\(rate))"
      }.joined(separator: ", ")
      let message = matching.isEmpty ? "No matching resolution." : "Multiple modes match."
      let hint = choices.isEmpty ? "Check candela display modes." : "Choose a mode ID from \(choices)."
      throw AutomationError(matching.isEmpty ? "resolution_not_found" : "ambiguous_resolution",
                            "\(message) \(hint)")
    }
  }

  static func run(
    _ args: [String], model: AppModel, policy: AutomationPolicy
  ) async throws -> [String: Any] {
    let usage = AutomationError("invalid_arguments", "Check candela --help for display commands and ranges.")
    guard let verb = args.first, let action = Action(rawValue: verb) else { throw usage }
    let resolution = action == .resolution ? try Resolution(Array(args.dropFirst(2))) : nil
    let dryRun = resolution?.dryRun == true
    guard (dryRun ? Action.modes : action).allowed(by: policy) else {
      throw AutomationError("permission_denied", "Check display permissions in Candela’s Automation settings.")
    }
    if action == .list {
      guard args.count == 1 else { throw usage }
      let states = model.allControlledStates
      let readings = model.displayModes.liveReadings(for: states.map(\.id))
      return ["displays": states.map { summary($0, model: model, policy: policy, reading: readings[$0.id]) }]
    }
    let reading = action == .info || action == .modes
    guard resolution != nil || args.count == (reading ? 2 : 3) else { throw usage }
    let state = try resolve(args[1], in: model.allControlledStates, builtIn: model.builtIn?.id,
                            primary: CGMainDisplayID())
    let id = state.id
    let modes = model.displayModes
    if action == .info {
      return summary(state, model: model, policy: policy, reading: modes.liveReadings(for: [id])[id])
    }
    let connection = model.profileConnectionGeneration
    if !reading && !dryRun {
      guard !model.isSafeMode else { throw unavailable }
      if isBusy(state, model: model) { throw busy }
    }

    switch action {
    case .list, .info:
      throw usage
    case .modes, .mode, .resolution:
      modes.refreshCatalog(for: id)
      guard let catalog = modes.catalogs[id] else { throw changed }
      if reading {
        return ["id": id, "modes": catalog.all.map { describe($0, current: catalog.alreadyOnScreenModeID) }]
      }
      let mode: DisplayMode
      if let resolution {
        mode = try resolution.match(catalog.all)
      } else {
        guard let modeID = Int32(args[2]),
              let chosen = catalog.all.first(where: { $0.ioModeID == modeID && !$0.isSynthesized })
        else { throw AutomationError("invalid_mode", "Choose a mode from candela display modes \(id).") }
        mode = chosen
      }
      let changing = mode.ioModeID != catalog.alreadyOnScreenModeID
      var response: [String: Any] = [
        "id": id, "mode": describe(mode, current: catalog.alreadyOnScreenModeID),
        "wouldChange": changing, "requiresLocalConfirmation": changing
      ]
      if dryRun || !changing {
        response["result"] = dryRun ? "dry_run" : "unchanged"
        return response
      }
      if let reason = modeRefusal(id: id, model: model) {
        throw AutomationError("unavailable", reason)
      }
      let epoch = model.displayManager.currentEpoch()
      let target = args[1]
      modes.selectFromList(
        mode, on: id, from: .panel, surface: .floatingPanel, currentModeID: catalog.alreadyOnScreenModeID,
        automationAllowed: { [weak model] in
          guard let model, connection != nil, model.profileConnectionGeneration == connection,
                action.allowed(by: policy), !model.isResetting, !model.isSafeMode,
                !model.isCheckupRunning, !model.hdrAction.isRunning, !state.controller.isHDRSettling,
                model.displayManager.isEpochCurrent(epoch), model.displayModes.preview == nil,
                modeRefusal(id: id, model: model) == nil,
                let live = try? resolve(target, in: model.allControlledStates,
                                        builtIn: model.builtIn?.id, primary: CGMainDisplayID())
          else { return false }
          return live.id == id && live.controller === state.controller
        })
      response["result"] = "preview_requested"
      response["message"] = "Choose Keep in Candela to commit this display change."
      response["preview"] = preview(modes.previewStatus(for: id), live: catalog.current)
      return response
    case .hdr:
      guard let enabled = flag(args[2]) else { throw usage }
      guard model.builtIn?.id != id else {
        throw AutomationError("unavailable", "Candela switches HDR on external displays only.")
      }
      switch await model.hdrAction.change(state, desired: enabled) {
      case let .refused(reason): throw AutomationError("hdr_refused", reason)
      case let .changed(_, enabled): return ["id": id, "hdr": enabled]
      }
    case .brightness, .volume, .contrast, .mute:
      let epoch = model.displayManager.currentEpoch()
      let current = {
        connection != nil && model.profileConnectionGeneration == connection &&
          model.displayManager.isEpochCurrent(epoch) && model.controller(for: id) === state.controller
      }
      var response: [String: Any] = ["id": id, "control": verb, "requested": args[2]]
      var argument = args[2]
      if action != .mute {
        if let reason = refusal(action, state: state, model: model) {
          throw AutomationError("unavailable", reason)
        }
        let change = try sliderChange(action, argument: argument, muted: state.volume.isMuted) {
          if action == .brightness {
            state.controller.syncFromNativeBeforeStep()
            return state.controller.brightness
          }
          return action == .volume ? state.volume.value : state.contrast.value
        }
        argument = String(change.target)
        response["prior"] = change.prior
        response["target"] = change.target
      }
      let verification = try await write(
        action, argument: argument, state: state, model: model, current: current,
        readback: { response["readback"] = $0 })
      response["verification"] = verification
      guard current() else { throw changed }
      return response
    }
  }

  /// Validate before syncing native brightness. A malformed command must
  /// leave even the controller's cached slider and pending updates alone.
  static func sliderChange(
    _ action: Action, argument: String, muted: Bool, current: () -> Double
  ) throws -> (prior: Int, target: Int) {
    let minimum = action == .brightness ? 10 : (action == .volume ? 1 : 0)
    if argument.hasPrefix("+") || argument.hasPrefix("-") {
      guard let delta = Int(argument), (-100...100).contains(delta), delta != 0 else {
        throw AutomationError("invalid_arguments", "Use a relative change from 1 to 100 with a + or - sign.")
      }
      guard action != .volume || !muted else {
        throw AutomationError("muted", "Unmute first or specify an absolute volume.")
      }
      let value = current() * 100
      guard delta > 0 || value >= Double(minimum) else {
        throw AutomationError("below_minimum", "The current value is already below the automation minimum.")
      }
      let prior = Int(value.rounded())
      return (prior, min(100, max(minimum, prior + delta)))
    }
    let value = try percentage(argument, minimum: minimum)
    return (Int((current() * 100).rounded()), Int((value * 100).rounded()))
  }

  private static func modeRefusal(id: CGDirectDisplayID, model: AppModel) -> String? {
    modeRefusal(
      engaged: model.synthesis.isEngaged(displayID: id),
      pending: model.synthesis.isWorking || model.displayModes.preview?.synthesized != nil ||
        model.displayModes.applyingSelection?.mode.isSynthesized == true,
      canConfirm: model.displayModes.confirmation != nil)
  }

  static func modeRefusal(engaged: Bool, pending: Bool, canConfirm: Bool) -> String? {
    if pending { return "Finish the current rendered size change in Candela first." }
    if engaged { return "Switch away from the rendered size in Candela first." }
    return canConfirm ? nil : "Mode preview is unavailable."
  }

  static func preview(
    _ status: DisplayModeCoordinator.PreviewStatus?, live: DisplayMode?
  ) -> [String: Any]? {
    guard let status else { return nil }
    // The countdown can restore the display off the main actor before
    // the coordinator receives its outcome. Never claim a mismatched mode
    // is verified, or declare a rollback until the session confirms it.
    let settling = status.state == "verified" && live?.matchesGeometry(of: status.mode) != true
    var report: [String: Any] = ["id": status.id, "modeID": status.mode.ioModeID,
                                 "state": settling ? "transitioning" : status.state,
                                 "changedAt": status.changedAt.ISO8601Format()]
    report["reason"] = status.reason
    return report
  }

  private static func isBusy(_ state: AppModel.DisplayState, model: AppModel) -> Bool {
    model.profileConnectionGeneration == nil || model.isResetting || model.isCheckupRunning || model.hdrAction.isRunning ||
      model.displayModes.isApplying || model.displayModes.preview != nil ||
      state.controller.isHDRSettling || !state.volume.isWireOpen
  }

  private static func summary(
    _ state: AppModel.DisplayState, model: AppModel, policy: AutomationPolicy,
    reading: DisplayModeCoordinator.LiveReading?
  ) -> [String: Any] {
    var result = controls(state, model: model, policy: policy)
    result["id"] = state.id
    result["name"] = PanelView.title(for: state.display)
    result["builtIn"] = model.builtIn?.id == state.id
    result["primary"] = state.id == CGMainDisplayID()
    result["selector"] = selector(for: state)
    result["preview"] = preview(reading?.preview, live: reading?.mode)
    result["source"] = "controller"
    if let mode = reading?.mode {
      result["mode"] = describe(mode, current: mode.ioModeID)
    }
    return result
  }

  static func controls(
    _ state: AppModel.DisplayState, model: AppModel, policy: AutomationPolicy
  ) -> [String: Any] {
    let controller = state.controller
    let builtIn = model.builtIn?.id == state.id
    let blocked = isBusy(state, model: model)
    var result: [String: Any] = [:]
    var available: [String] = []
    var unavailable: [String: String] = [:]
    for action: Action in [.brightness, .contrast, .volume, .mute, .hdr, .mode, .resolution] {
      var reason: String?
      switch action {
      case .hdr:
        if builtIn {
          reason = "Candela switches HDR on external displays only."
        } else {
          result["hdr"] = controller.isHDREngaged
          result["supportsHDR"] = controller.supportsHDR
          result["hdrProbed"] = controller.hdrCapabilityProbed
          if !controller.isHDREngaged {
            reason = controller.hdrCapabilityProbed ? PanelView.hdrRefusalReason(
              isShowingSynthesizedSize: model.synthesis.isEngaged(displayID: state.id),
              isHDREngaged: false, supportsHDR: controller.supportsHDR,
              capabilityProbed: true, hasReportedHDR: controller.hasReportedHDR)
              : "HDR support is still being checked."
          }
        }
      case .mode, .resolution:
        reason = modeRefusal(id: state.id, model: model)
      default:
        reason = refusal(action, state: state, model: model)
        if reason == nil {
          switch action {
          case .brightness: result["brightness"] = (controller.brightness * 100).rounded()
          case .volume: result["volume"] = (state.volume.value * 100).rounded()
          case .mute: result["muted"] = state.volume.isMuted
          case .contrast: result["contrast"] = (state.contrast.value * 100).rounded()
          default: break
          }
        }
      }
      if let reason { unavailable[action.rawValue] = reason }
      else if !action.allowed(by: policy) { unavailable[action.rawValue] = "Disabled in Automation settings." }
      else if blocked { unavailable[action.rawValue] = busy.message }
      else { available.append(action.rawValue) }
    }
    result["availableActions"] = available
    result["unavailableActions"] = unavailable
    return result
  }

  /// Use the same refusal for discovery and execution. A monitor can reject
  /// volume while still offering its own dedicated mute register.
  static func refusal(
    _ action: Action, state: AppModel.DisplayState, model: AppModel, unmuting: Bool = false
  ) -> String? {
    let prefs = DisplayPrefs(persistenceKey: state.display.persistenceKey)
    let command: DDCCommand = action == .brightness ? .brightness : (action == .contrast ? .contrast : .volume)
    if action != .brightness {
      if model.builtIn?.id == state.id { return "This control requires an external display." }
      if state.controller.isHDREngaged {
        return "HDR is active. Turn off HDR on this display to use monitor audio and contrast controls."
      }
      let value = command == .contrast ? state.contrast : state.volume
      if !value.isAvailable { return "Check software dimming and DDC settings for this display." }
      if action == .volume, let reason = model.volumeSliderDisabledReason(
        state, displayName: PanelView.title(for: state.display)) { return reason }
      if action == .mute, !unmuting, model.muteKeyEnabledStates([state]).isEmpty {
        return "Mute is disabled or unsupported on this display. Check audio and keyboard settings."
      }
    } else if case .unavailable = state.controller.brightnessPath {
      return "No brightness control is available. Check dimming settings for this display."
    }
    if !prefs.tuning(for: command).remapCodes.isEmpty {
      return "Automation cannot use a remapped monitor control."
    }
    return nil
  }

  private static func describe(_ mode: DisplayMode, current: Int32?) -> [String: Any] {
    ["id": mode.ioModeID, "width": mode.logicalWidth, "height": mode.logicalHeight,
     "pixelWidth": mode.pixelWidth, "pixelHeight": mode.pixelHeight, "refreshHz": mode.refreshHz,
     "hiDPI": mode.isHiDPI, "synthesized": mode.isSynthesized, "current": mode.ioModeID == current]
  }

  private static func flag(_ input: String) -> Bool? {
    switch input {
    case "on": true
    case "off": false
    default: nil
    }
  }

  static func percentage(_ argument: String, minimum: Int) throws -> Double {
    guard let value = Int(argument), (minimum...100).contains(value) else {
      throw AutomationError("invalid_arguments", "Use a whole percentage from \(minimum) to 100.")
    }
    return Double(value) / 100
  }

  static func write(
    _ action: Action, argument: String, state: AppModel.DisplayState, model: AppModel,
    current: () -> Bool, readback: ([String: Double]) -> Void = { _ in }
  ) async throws -> String {
    let key = state.display.persistenceKey
    let prefs = DisplayPrefs(persistenceKey: key)
    let command: DDCCommand = action == .brightness ? .brightness : (action == .contrast ? .contrast : .volume)
    let tuning = prefs.tuning(for: command)
    if let reason = refusal(action, state: state, model: model, unmuting: argument == "off") {
      throw AutomationError("unavailable", reason)
    }
    let controller = state.controller
    if action == .brightness {
      let value = try percentage(argument, minimum: 10)
      let path = controller.brightnessPath
      controller.setBrightness(value)
      if path != .native && !path.drivesDDCBrightness { return "software_only" }
      let mark = controller.submissionMark()
      await controller.waitForPendingWrites()
      guard current(), controller.submissionMark() == mark else { throw changed }
      guard !controller.lastApplyFailed(), let target = controller.lastAppliedTarget() else {
        throw AutomationError("write_failed", "Couldn’t apply the brightness change.")
      }
      switch target {
      case let .native(expected):
        guard let observed = DisplayServices.getBrightness(for: state.id) else { return "unavailable" }
        guard nativeMatches(expected, observed) else { throw mismatch }
        readback(["current": Double(observed), "maximum": 1])
        return "native"
      case let .ddc(raw):
        let result = try await verify(state, code: command.code, expected: raw, prefs: prefs, readback: readback)
        guard controller.submissionMark() == mark else { throw changed }
        return result
      }
    }

    let value = command == .contrast ? state.contrast : state.volume
    let dedicated = command == .volume && VolumeSliderPolicy.usesDedicatedMuteCommand(
      prefEnabled: prefs.enableMuteUnmute, override: prefs.audioSinkOverride,
      muteSupport: model.muteSupport[key] ?? .unknown)
    let wasMuted = value.isMuted
    let request: DDCValueController.AutomationRequest
    if action == .mute {
      guard let mute = flag(argument) else {
        throw AutomationError("invalid_arguments", "Use on or off for mute.")
      }
      request = .mute(mute)
    } else {
      request = .value(try percentage(argument, minimum: action == .volume ? 1 : 0))
    }

    let (mark, succeeded) = await value.writeForAutomation(request)
    guard current(), value.submissionMark() == mark, !controller.isHDREngaged else { throw changed }
    guard succeeded else {
      if wasMuted { value.reassertUnconfirmedMute() }
      value.resetWriteMemo()
      throw AutomationError("write_failed", "Couldn’t apply the monitor change.")
    }
    if dedicated && (action == .mute || wasMuted) {
      let result: String
      do {
        result = try await verify(
          state, code: VCP.audioMuteScreenBlank, expected: value.isMuted ? 1 : 2, prefs: prefs,
          readback: { if action == .mute { readback($0) } })
      } catch {
        // The monitor still reports mute. Keep the recovery control available
        // unless a more recent gesture owns it now.
        if wasMuted && current() && value.submissionMark() == mark {
          value.reassertUnconfirmedMute()
          value.resetWriteMemo()
        }
        throw error
      }
      guard current(), value.submissionMark() == mark, !controller.isHDREngaged else { throw changed }
      if action == .mute || result == "unavailable" { return result }
    }
    let expected = DimmingMath.valueToDDC(
      value.isMuted ? 0 : value.value, minDDC: Double(tuning.minDDCOverride),
      maxDDC: Double(tuning.effectiveMaxDDC(readMax: value.readMax)),
      curve: tuning.curveMultiplier, invert: tuning.invert, floorNonZeroToOne: command == .volume)
    let result = try await verify(state, code: command.code, expected: expected, prefs: prefs, readback: readback)
    guard value.submissionMark() == mark, !controller.isHDREngaged else { throw changed }
    return result
  }

  static func nativeMatches(_ expected: Float, _ observed: Float) -> Bool {
    abs(expected - observed) <= 0.01
  }

  /// Respect the user's no-read preference and discard invalid all-zero replies.
  static func registerReading(
    _ state: AppModel.DisplayState, code: UInt8, enabled: Bool
  ) async -> (current: UInt16, max: UInt16)? {
    guard enabled, let reading = await state.writer.read(command: code),
          reading.max > 0 else { return nil }
    return reading
  }

  /// A write acknowledgement says nothing about the register's actual value.
  static func verify(
    _ state: AppModel.DisplayState, code: UInt8, expected: UInt16, prefs: DisplayPrefs,
    readback: ([String: Double]) -> Void = { _ in }
  ) async throws -> String {
    guard let reading = await registerReading(state, code: code, enabled: prefs.pollingTries > 0)
    else { return "unavailable" }
    guard reading.current == expected else { throw mismatch }
    readback(["register": Double(code), "current": Double(reading.current), "maximum": Double(reading.max)])
    return "ddc_register"
  }
}
