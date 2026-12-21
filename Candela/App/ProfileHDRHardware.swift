import CandelaKit

@MainActor
enum ProfileHDRHardware {
  typealias State = AppModel.DisplayState

  struct Revision: Equatable {
    let active: Bool
    let generation: UInt64

    @MainActor init(_ state: State) {
      active = state.controller.isHDREngaged
      generation = state.controller.profileHDRRevision
    }
  }

  static func refusal(_ state: State, in model: AppModel) -> String? {
    let controller = state.controller
    if model.isSafeMode { return "Profiles are unavailable in Safe Mode." }
    if model.builtIn?.id == state.id { return "Candela switches HDR on external displays only." }
    if controller.isHDRSettling || controller.hasPendingBrightnessWrite ||
       state.contrast.hasPendingValueWrite || state.volume.hasPendingValueWrite {
      return "Wait for the display to finish changing."
    }
    if controller.hasTemporaryDim { return "Wait for automatic dimming to end." }
    if state.volume.isMuted { return "Unmute the display before switching HDR." }
    if model.synthesis.isEngaged(displayID: state.id) { return "Exit the synthesized size before switching HDR." }
    guard controller.hdrCapabilityProbed else { return "HDR support is still being checked." }
    if controller.isHDREngaged { return nil }
    return PanelView.hdrRefusalReason(
      isShowingSynthesizedSize: false, isHDREngaged: false, supportsHDR: controller.supportsHDR,
      capabilityProbed: true, hasReportedHDR: controller.hasReportedHDR)
  }

  static func inspect(_ state: State, target: Int, in model: AppModel) async throws -> ProfileReading {
    if let reason = refusal(state, in: model) { throw AutomationError("unavailable", reason) }
    guard let active = await model.hdrToggling.observedHDREnabled(displayID: state.id),
          active == state.controller.isHDREngaged else {
      throw AutomationError("display_changed", "Candela couldn’t confirm HDR. Refresh the display and try again.")
    }
    return ProfileReading(prior: active ? 1 : 0, matches: active == (target == 1), warning: nil)
  }

  static func write(_ level: Int, to state: State, in model: AppModel,
                    current: @escaping @MainActor () -> Bool) async throws -> String {
    let before = Revision(state)
    let reading = try await inspect(state, target: level, in: model)
    guard !reading.matches, current(), before == Revision(state) else {
      throw AutomationError("display_changed", "HDR changed. Review the profile again.")
    }
    let outcome = await model.hdrAction.applyUnderProfileClaim(state, enabled: level == 1) {
      current() && before == Revision(state) && refusal(state, in: model) == nil
    }
    if case let .refused(message) = outcome { throw AutomationError("hdr_refused", message) }
    // Switching brightness paths submits a final write. Keep the profile
    // claim until it drains so an immediate Undo can inspect the display.
    let switched = Revision(state)
    await state.controller.waitForPendingWrites()
    guard !Task.isCancelled, switched.active == (level == 1),
          await model.hdrToggling.observedHDREnabled(displayID: state.id) == (level == 1),
          switched == Revision(state)
    else { return "unverified" }
    return "applied"
  }
}
