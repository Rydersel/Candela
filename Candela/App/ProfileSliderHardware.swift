import CandelaKit
import Foundation

/// Profiles own contrast or volume independently, even on the same monitor.
/// An inspection is read-only. Matching and capture never poll the wire.
@MainActor
enum ProfileSliderHardware {
  private typealias State = AppModel.DisplayState
  private typealias Mapping = DDCValueController.ProfileMapping

  struct Revision: Equatable {
    let identity: ObjectIdentifier
    let submissions: UInt64
    let mapping: DDCValueController.ProfileMapping
    let sample: DDCValueController.ProfileSample?
    let muted: Bool
    let value: Double

    /// A refresh can publish the inverse of a quantized register. Undo also
    /// checks a fresh reading, so only edits and mapping changes revoke it.
    func stillOwns(_ other: Revision) -> Bool {
      identity == other.identity && submissions == other.submissions &&
        mapping == other.mapping && muted == other.muted
    }
  }

  private static var changed: AutomationError {
    AutomationError("display_changed", "The monitor control changed. Review the displays again.")
  }

  private static var unsafeVolume: AutomationError {
    AutomationError("unavailable", "Profiles need a readable, unmuted volume above zero.")
  }

  private static func slider(_ control: ProfileControl, _ state: State) -> DDCValueController {
    control == .volume ? state.volume : state.contrast
  }

  static func revision(_ control: ProfileControl, state: AppModel.DisplayState) -> Revision {
    let controller = slider(control, state)
    return Revision(
      identity: ObjectIdentifier(controller), submissions: controller.submissionMark(),
      mapping: controller.profileMapping, sample: controller.profileSample,
      muted: controller.isMuted, value: controller.value)
  }

  static func refusal(_ control: ProfileControl, state: AppModel.DisplayState, in model: AppModel) -> String? {
    guard control == .contrast || control == .volume else { return "Choose contrast or volume." }
    if model.isSafeMode { return "Profiles are unavailable in Safe Mode." }
    if let reason = DisplayCommands.refusal(control.action, state: state, model: model) { return reason }
    let controller = slider(control, state)
    if state.controller.isHDRSettling || !controller.isWireOpen || controller.hasPendingValueWrite {
      return "Wait for the display to finish changing."
    }
    let mapping = controller.profileMapping
    if !mapping.available { return "This display doesn’t support the selected control." }
    if !mapping.tuning.remapCodes.isEmpty { return "Profiles can’t use a remapped monitor control." }
    if control == .volume && (controller.isMuted || controller.value == 0 || !mapping.readsEnabled) {
      return unsafeVolume.message
    }
    return nil
  }

  static func level(_ control: ProfileControl, state: AppModel.DisplayState) -> Int? {
    guard control == .contrast || control == .volume else { return nil }
    let controller = slider(control, state)
    let value = controller.profileSample?.value ?? controller.value
    guard controller.profileSample != nil || controller.hasAppliedSliderEdit, !controller.hasPendingValueWrite,
          !controller.isMuted, (0...1).contains(value) else { return nil }
    let mapping = controller.profileMapping
    let level = Int((value * 100).rounded())
    guard control.range.contains(level), mapping.available, mapping.tuning.remapCodes.isEmpty else { return nil }
    if control == .volume {
      guard mapping.readsEnabled, mapping.audible(mapping.raw(Double(level) / 100)),
            (controller.profileSample?.raw).map(mapping.audible) != false else { return nil }
    }
    return level
  }

  static func known(_ control: ProfileControl, state: AppModel.DisplayState) -> Bool {
    guard let level = level(control, state: state) else { return false }
    let controller = slider(control, state)
    return controller.profileSample?.raw == controller.profileMapping.raw(Double(level) / 100)
  }

  private static func validate(
    _ control: ProfileControl, _ level: Int, _ state: State, _ model: AppModel
  ) throws -> Double {
    if let reason = refusal(control, state: state, in: model) { throw AutomationError("unavailable", reason) }
    let value = try DisplayCommands.percentage(String(level), minimum: control.range.lowerBound)
    if control == .volume {
      let mapping = state.volume.profileMapping
      guard mapping.audible(mapping.raw(value)) else { throw unsafeVolume }
    }
    return value
  }

  /// A valid volume read alone cannot establish that dedicated mute is off.
  /// Only read 0x8D when the controller uses it or the panel advertises it.
  private static func read(
    _ control: ProfileControl, _ state: State, mapping: Mapping,
    learnRange: Bool = false, check: () throws -> Void
  ) async throws -> (current: UInt16, max: UInt16)? {
    let register = await DisplayCommands.registerReading(
      state, code: slider(control, state).command.code, enabled: mapping.readsEnabled)
    try check()
    guard let register, register.current <= register.max else {
      if control == .volume { throw unsafeVolume }
      return nil
    }
    let observed = slider(control, state).profileMapping(readMax: Int(register.max))
    guard learnRange || observed == mapping else { throw changed }
    if control == .volume {
      guard observed.audible(register.current) else { throw unsafeVolume }
      if mapping.checkMute {
        let mute = await DisplayCommands.registerReading(
          state, code: VCP.audioMuteScreenBlank, enabled: mapping.readsEnabled)
        try check()
        guard mute?.current == 2 else { throw unsafeVolume }
      }
    }
    return register
  }

  /// Only an explicit request from the editor reaches the wire. Never adopt
  /// into the live slider or the user's restore settings while preparing a draft.
  @discardableResult
  static func refresh(
    _ control: ProfileControl, state: AppModel.DisplayState, in model: AppModel,
    current: @escaping @MainActor () -> Bool
  ) async throws -> Int {
    if let reason = refusal(control, state: state, in: model) { throw AutomationError("unavailable", reason) }
    let before = revision(control, state: state)
    func check() throws {
      guard current(), revision(control, state: state) == before,
            refusal(control, state: state, in: model) == nil else { throw changed }
    }
    try check()
    guard let result = try await read(control, state, mapping: before.mapping, learnRange: true, check: check)
    else { throw AutomationError("unavailable", "The monitor didn’t report a level.") }
    try check()
    slider(control, state).cacheProfileReading(result.current, maximum: result.max)
    guard let level = level(control, state: state) else { throw unsafeVolume }
    return level
  }

  static func inspect(
    _ control: ProfileControl, state: AppModel.DisplayState, target: Int, in model: AppModel
  ) async throws -> ProfileReading {
    let value = try validate(control, target, state, model)
    let before = revision(control, state: state)
    let mapping = before.mapping
    let register = try await read(control, state, mapping: mapping) {
      guard revision(control, state: state) == before, refusal(control, state: state, in: model) == nil
      else { throw changed }
    }
    let matches = register?.current == mapping.raw(value)
    // A known level is reversible if it reproduces this exact reading.
    // Otherwise require one unique whole percent that maps back to it.
    var prior: Int?
    if let raw = register?.current {
      if let known = level(control, state: state), mapping.raw(Double(known) / 100) == raw {
        prior = known
      } else {
        for candidate in control.range where mapping.raw(Double(candidate) / 100) == raw {
          if prior != nil {
            prior = nil
            break
          }
          prior = candidate
        }
      }
    }
    let warning = prior == nil && !matches
      ? "Undo will skip this control because the previous level couldn’t be confirmed." : nil
    return ProfileReading(prior: prior, matches: matches, warning: warning,
                          rawVolume: control == .volume ? register?.current : nil)
  }

  static func adoptMatch(_ control: ProfileControl, level: Int, state: AppModel.DisplayState) {
    guard control == .contrast || control == .volume, control.range.contains(level) else { return }
    slider(control, state).adoptProfileValue(Double(level) / 100)
  }

  static func write(
    _ control: ProfileControl, level: Int, state: AppModel.DisplayState, in model: AppModel,
    expectedVolume: UInt16? = nil,
    current: @escaping @MainActor () -> Bool
  ) async throws -> String {
    let value = try validate(control, level, state, model)
    let controller = slider(control, state)
    var owned = revision(control, state: state)
    let mapping = owned.mapping
    let expected = mapping.raw(value)
    func check() throws {
      guard current(), revision(control, state: state) == owned,
            refusal(control, state: state, in: model) == nil else { throw changed }
    }
    try check()
    if control == .volume {
      // Monitor buttons bypass slider revisions. Compare the exact register
      // even when there is no unique whole percentage for Undo.
      let register = try await read(control, state, mapping: mapping, check: check)
      try check()
      if let expectedVolume, register?.current != expectedVolume { return "skipped" }
    }
    guard controller.submitProfileValue(value) else { throw changed }
    owned = revision(control, state: state)
    await controller.waitForPendingWrites()
    try check()
    guard controller.profileWriteSucceeded(expected: expected) else {
      throw AutomationError("write_failed", "The monitor didn’t accept the change.")
    }
    guard let result = try await read(control, state, mapping: mapping, check: check) else { return "unverified" }
    try check()
    guard result.current == expected else {
      controller.resetWriteMemo()
      throw AutomationError("readback_mismatch", "The monitor reported a different level.")
    }
    controller.adoptProfileValue(value)
    return "applied"
  }
}
