import CandelaKit
import Foundation

struct ProfileReading {
  let prior: Int?
  let matches: Bool
  let warning: String?
  var rawVolume: UInt16?
}

/// The caller owns display identity and operation lifetime. Only this adapter
/// samples a specific controller or submits a profile brightness change.
@MainActor
enum ProfileHardware {
  private typealias Mapping = BrightnessController.ProfileMapping

  private static var changed: AutomationError {
    AutomationError("display_changed", "Brightness control changed. Review the displays again.")
  }

  static func refusal(_ state: AppModel.DisplayState, in model: AppModel) -> String? {
    let controller = state.controller
    if model.isSafeMode { return "Brightness profiles are unavailable in Safe Mode." }
    if controller.isHDRSettling || !state.volume.isWireOpen || controller.hasPendingBrightnessWrite {
      return "Wait for the display to finish changing."
    }
    let dim = model.oledCare.dimStates[state.display.persistenceKey]
    if controller.hasTemporaryDim || (dim != nil && dim != .active && dim != .suspended) {
      return "Wait for automatic dimming to end."
    }
    let mapping = controller.profileMapping
    switch mapping.path {
    case .combined, .software, .softwareOnly:
      // All members draw on the same surface. A change to just one could
      // silently dim an excluded monitor or overwrite another member's edit.
      let topology = model.mirrorTopology.topology()
      if !topology.isSynthesisSet(containing: state.id),
         !topology.setMembers(containing: state.id).isEmpty {
        return "Stop mirroring to adjust this display independently."
      }
    default: break
    }
    if !mapping.tuning.remapCodes.isEmpty {
      return "Profiles can’t use a remapped brightness control."
    }
    if case .unavailable = mapping.path {
      return "Check brightness and dimming settings for this display."
    }
    return nil
  }

  private static func validate(
    _ level: Int, _ state: AppModel.DisplayState, in model: AppModel
  ) throws -> Double {
    if let reason = refusal(state, in: model) { throw AutomationError("unavailable", reason) }
    return try DisplayCommands.percentage(String(level), minimum: 10)
  }

  /// An explicit inspection never adopts the result, persists it or triggers
  /// the recovery writes that a full startup refresh may perform.
  static func inspect(
    _ state: AppModel.DisplayState, target: Int, in model: AppModel
  ) async throws -> ProfileReading {
    let value = try validate(target, state, in: model)
    let controller = state.controller
    let mapping = controller.profileMapping
    let current = controller.brightness
    let prior: Int?
    let matches: Bool
    switch mapping.path {
    case .native:
      prior = controller.readNativeBrightness().flatMap { percentage(Double($0)) }
      matches = prior == target
    case .hardware, .combined:
      let software = controller.profileSoftwareValue
      let known = controller.profileBrightnessKnown ? percentage(current) : nil
      let raw = try await readDDC(state, mapping: mapping)
      prior = raw.flatMap { recover($0, known: known, software: software, mapping: mapping) }
      matches = raw == mapping.raw(value) && mapping.softwareMatches(software, value)
    case .software, .softwareOnly:
      prior = controller.profileBrightnessKnown ? percentage(current) : nil
      matches = prior == target
    case .unavailable:
      throw changed
    }
    let warning = prior == nil && !matches
      ? "The previous brightness can’t be restored safely. Undo will skip this display." : nil
    return ProfileReading(prior: prior, matches: matches, warning: warning)
  }

  static func adoptMatch(_ level: Int, on state: AppModel.DisplayState) {
    guard (10...100).contains(level) else { return }
    state.controller.adoptProfileBrightness(Double(level) / 100)
  }

  private static func percentage(_ value: Double) -> Int? {
    guard (0.1...1).contains(value) else { return nil }
    return Int((value * 100).rounded())
  }

  /// Prefer a known controller level when it reproduces the register. Otherwise
  /// only a unique whole-percent preimage can be used for Undo. In particular,
  /// a combined-scale floor alone tells us nothing about software dimming.
  private static func recover(_ raw: UInt16, known: Int?, software: Double?, mapping: Mapping) -> Int? {
    if let known, mapping.raw(Double(known) / 100) == raw,
       mapping.softwareMatches(software, Double(known) / 100) {
      return known
    }
    var candidate: Int?
    for level in 0...100 where mapping.raw(Double(level) / 100) == raw {
      guard candidate == nil, level >= 10 else { return nil }
      candidate = level
    }
    guard let candidate, mapping.softwareMatches(software, Double(candidate) / 100) else { return nil }
    return candidate
  }

  private static func readDDC(
    _ state: AppModel.DisplayState, mapping: Mapping
  ) async throws -> UInt16? {
    guard let register = await DisplayCommands.registerReading(
      state, code: VCP.brightness, enabled: mapping.readsEnabled) else { return nil }
    guard mapping.tuning.effectiveMaxDDC(readMax: Int(register.max)) == mapping.maximum else {
      throw AutomationError("display_changed", "The monitor’s brightness range changed. Refresh the display.")
    }
    return register.current
  }

  static func write(
    _ level: Int, to state: AppModel.DisplayState, in model: AppModel,
    allowed: @escaping @MainActor () -> Bool
  ) async throws -> String {
    let value = try validate(level, state, in: model)
    let controller = state.controller
    let mapping = controller.profileMapping
    let previous = controller.brightness
    let previousSoftware = controller.profileSoftwareValue
    guard allowed() else { throw changed }
    let softwareLanded = controller.submitProfileBrightness(value)
    let software = controller.profileSoftwareValue
    let mark = controller.submissionMark()
    let revision = controller.brightnessRevision
    func check() throws {
      guard allowed(), controller.submissionMark() == mark, controller.brightnessRevision == revision,
            controller.brightness == value, controller.profileSoftwareValue == software,
            controller.profileMapping == mapping,
            refusal(state, in: model) == nil else { throw changed }
    }
    let hardware = mapping.path.drivesDDCBrightness || mapping.path == .native
    if hardware { await controller.waitForPendingWrites() }
    try check()
    guard softwareLanded, !hardware || (!controller.lastApplyFailed() && controller.lastAppliedTarget() != nil)
    else {
      controller.discardProfileBrightness(previous, software: previousSoftware)
      throw AutomationError("write_failed", "Couldn’t apply the brightness change.")
    }
    if !hardware {
      controller.adoptProfileBrightness(value)
      return "software_only"
    }

    let mismatch = AutomationError("readback_mismatch", "The display reported a different brightness.")
    switch controller.lastAppliedTarget() {
    case let .native(expected):
      guard let observed = controller.readNativeBrightness(), (0...1).contains(observed)
      else { return "unverified" }
      guard percentage(Double(observed)) == level, DisplayCommands.nativeMatches(expected, observed) else {
        controller.adoptProfileBrightness(Double(observed))
        throw mismatch
      }
    case let .ddc(expected):
      let raw = try await readDDC(state, mapping: mapping)
      try check()
      guard let raw else { return "unverified" }
      guard raw == expected else {
        controller.reconcileProfileDDC(raw)
        throw mismatch
      }
    case nil:
      throw changed
    }
    controller.adoptProfileBrightness(value)
    return "applied"
  }
}

private extension BrightnessController.ProfileMapping {
  func raw(_ value: Double) -> UInt16 {
    let portion: Double
    if case let .combined(switching, _) = path {
      portion = DimmingMath.combinedSplit(value: value, switching: switching).ddc
    } else {
      portion = value
    }
    return DimmingMath.valueToDDC(
      portion, minDDC: Double(tuning.minDDCOverride), maxDDC: Double(maximum),
      curve: tuning.curveMultiplier, invert: tuning.invert)
  }

  func softwareMatches(_ software: Double?, _ target: Double) -> Bool {
    guard case let .combined(switching, _) = path else { return true }
    guard let software else { return false }
    if target >= switching { return software == 1 }
    let level = software * switching
    return level >= 0.1 && (level * 100).rounded() == (target * 100).rounded()
  }
}
