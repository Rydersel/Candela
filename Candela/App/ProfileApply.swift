import CandelaKit
import Foundation
import Observation

/// A profile owns one snapshot, from preflight through the last verification.
/// A review can live much longer than a display connection, so keep the snapshot
/// across it, but release the reconfiguration gate while waiting for the person.
@MainActor @Observable
final class ProfileApply {
  typealias State = AppModel.DisplayState
  typealias Inspect = @MainActor (State, Int, AppModel) async throws -> ProfileReading
  typealias Write = @MainActor (Int, State, AppModel, @escaping @MainActor () -> Bool) async throws -> String

  private let states: @MainActor (AppModel) -> [State]
  private let sources: (@MainActor (AppModel) -> [ProfileSource])?
  private let inspect: Inspect
  private let write: Write
  typealias Preview = @MainActor (DisplayMode, State, AppModel, @escaping @MainActor () -> Bool) async throws -> Void
  private let preview: Preview

  init(
    states: @escaping @MainActor (AppModel) -> [State] = { $0.allControlledStates },
    sources: (@MainActor (AppModel) -> [ProfileSource])? = nil,
    inspect: @escaping Inspect = ProfileHardware.inspect,
    write: @escaping Write = ProfileHardware.write,
    preview: @escaping Preview = { mode, state, model, allowed in
      try await model.displayModes.previewForProfile(mode, on: state.id, allowed: allowed)
    }
  ) {
    self.states = states
    self.sources = sources
    self.inspect = inspect
    self.write = write
    self.preview = preview
  }

  private(set) var busy = false
  private(set) var message: String?
  private var history: [Restore] = []
  var canUndo: Bool { history.contains { $0.prior != nil || $0.priorMode != nil } }
  @ObservationIgnored private var generation: UInt64 = 0

  func dismissMessage() { message = nil }

  func reset() {
    generation &+= 1
    history.removeAll()
    dismissMessage()
  }

  private enum Revision: Equatable {
    case brightness(BrightnessRevision)
    case slider(ProfileSliderHardware.Revision)
    case hdr(ProfileHDRHardware.Revision)
    case mode

    @MainActor init(_ state: State, _ control: ProfileControl) {
      switch control {
      case .brightness: self = .brightness(BrightnessRevision(state))
      case .contrast, .volume: self = .slider(ProfileSliderHardware.revision(control, state: state))
      case .hdr: self = .hdr(ProfileHDRHardware.Revision(state))
      case .mode: self = .mode
      }
    }

    func stillOwns(_ revision: Revision?) -> Bool {
      switch (self, revision) {
      case let (.brightness(a), .brightness(b)): a.stillOwns(b)
      case let (.slider(a), .slider(b)): a.stillOwns(b)
      case let (.hdr(a), .hdr(b)): a == b
      default: false
      }
    }
  }

  private struct BrightnessRevision: Equatable {
    let brightness: Double
    let edits: UInt64
    let submissions: UInt64
    let mapping: BrightnessController.ProfileMapping

    @MainActor init(_ state: State) {
      let controller = state.controller
      brightness = controller.brightness
      edits = controller.brightnessRevision
      submissions = controller.submissionMark()
      mapping = controller.profileMapping
    }

    /// A menu-close refresh can publish the inverse of a quantized register.
    /// Only a fresh mapped read can establish that the display still matches.
    func stillOwns(_ revision: BrightnessRevision) -> Bool {
      return edits == revision.edits && submissions == revision.submissions && mapping == revision.mapping
    }
  }

  /// Never hold a departed display's writer open for Undo. A new controller at
  /// the same numeric ID or even the same persistence key cannot inherit it.
  private struct Restore {
    let applied: ProfileTarget
    let prior: Int?
    weak var controller: BrightnessController?
    let revision: Revision
    var priorMode: DisplayModeDescriptor?
    var previewID: String?
  }

  private struct Step {
    var row: ProfilePlanRow
    let state: State?
    let revision: Revision?
    var mode: DisplayMode?
    var rawVolume: UInt16?

    mutating func skip(_ reason: String) {
      row = ProfilePlanRow(target: row.target, prior: row.prior, reason: reason, warning: nil, priorMode: row.priorMode)
    }
  }

  private struct Snapshot {
    let generation: UInt64
    let epoch: UInt64
    let connection: UInt64?
    let controllers: [ObjectIdentifier]
    let required: Set<ProfileControl>
    var automation: Bool { !required.isEmpty }
    let blocker: AutomationError?
    var steps: [Step]

    var plan: ProfilePlan {
      ProfilePlan(rows: steps.map(\.row), blocker: blocker?.message)
    }
  }

  private var changed: AutomationError {
    AutomationError("display_changed", "A display or setting changed. Review the profile again.")
  }

  private var occupied: AutomationError {
    AutomationError("display_busy", "Wait for the current display operation to finish.")
  }

  private func refusal(in model: AppModel, required: Set<ProfileControl>) -> AutomationError? {
    if required.contains(where: { !$0.action.allowed(by: model.automation) }) {
      return AutomationError("permission_denied", "Check display permissions in Candela’s Automation settings.")
    }
    if model.isSafeMode {
      return AutomationError("unavailable", "Profiles are unavailable in Safe Mode.")
    }
    if model.isResetting || model.isCheckupRunning || model.hdrAction.isRunning ||
      model.displayModes.isApplying || model.displayModes.preview != nil || model.synthesis.isWorking ||
      model.rotation.isApplying || model.rotation.preview != nil || model.mirroring.isApplying ||
      model.mirroring.preview != nil || model.arrangement.isApplying || model.arrangement.preview != nil {
      return occupied
    }
    return nil
  }

  private func snapshot(_ targets: [ProfileTarget], in model: AppModel, automation: Bool,
                        continuing: Bool = false) -> Snapshot {
    let epoch = model.displayManager.currentEpoch()
    let connection = model.profileConnectionGeneration
    let live = states(model)
    let grouped = Dictionary(grouping: live, by: \.display.persistenceKey)
    let controls = Set(targets.map(\.control))
    let required = automation ? controls : []
    let modeKeys = Set(targets.lazy.filter { $0.control == .mode }.map(\.key))
    let available = sources?(model) ?? model.profiles.sources(
      in: model, forCapture: false, including: controls, liveModes: modeKeys)
    var blocker = busy && !continuing ? occupied : refusal(in: model, required: required)
    if connection == nil || !model.displayManager.isEpochCurrent(epoch) { blocker = changed }
    if !ProfileTarget.valid(targets) {
      blocker = AutomationError("invalid_profile", "Check the profile’s settings and use HDR separately on each display.")
    }
    var keys = Set<ProfileTarget.ID>()
    let steps = targets.map { target in
      let matches = grouped[target.key] ?? []
      let source = available.first { $0.key == target.key }?.reading(target.control)
      var reason = source?.reason
      if matches.count > 1 || !keys.insert(target.id).inserted {
        reason = "More than one display matches this profile target."
        blocker = AutomationError("ambiguous_display", "Multiple displays match. Resolve the duplicate before applying.")
      } else if matches.isEmpty || source == nil {
        reason = "Display is not connected."
      }
      let revision = matches.first.map { Revision($0, target.control) }
      if target.control == .mode {
        let prior = source?.mode
        let unchanged = prior.flatMap { before in target.mode.map { ProfileMode.matches(before, $0) } } ?? false
        let mode = target.mode.flatMap { ProfileMode.resolve($0, in: source?.offered ?? []) }
        if reason == nil && prior == nil {
          reason = "The current display mode couldn’t be verified."
        } else if reason == nil && !unchanged && mode == nil {
          reason = "The saved resolution, scale and refresh rate aren’t available together."
        } else if reason == nil && !unchanged && sources == nil && model.displayModes.confirmation == nil {
          reason = "Mode preview is unavailable."
        }
        let row = ProfilePlanRow(target: target, prior: nil, reason: reason, warning: nil,
                                 unchanged: unchanged, priorMode: prior)
        return Step(row: row, state: matches.first, revision: revision, mode: mode)
      }
      let warning: String?
      if reason == nil, case let .brightness(value) = revision,
         value.mapping.path.drivesDDCBrightness, !value.mapping.readsEnabled {
        warning = "Monitor reads are disabled. Candela cannot verify or undo this change."
      } else if reason == nil, source?.known == false {
        warning = "The current value is unconfirmed. Candela will check it before applying."
      } else if reason == nil, case let .brightness(value) = revision, value.brightness < 0.10 {
        warning = "The current brightness may be too low to restore safely."
      } else {
        warning = nil
      }
      let row = ProfilePlanRow(target: target, prior: source?.known == true ? source?.level : nil,
                               reason: reason, warning: warning)
      return Step(row: row, state: matches.first, revision: revision)
    }
    return Snapshot(
      generation: generation, epoch: epoch, connection: connection,
      controllers: live.map { ObjectIdentifier($0.controller) },
      required: required, blocker: blocker, steps: steps)
  }

  /// A dry run reads only the controller snapshot. It never assumes a cached
  /// percentage proves the register is already at the requested value.
  func plan(_ profile: DisplayProfile, in model: AppModel) -> ProfilePlan {
    snapshot(profile.targets, in: model, automation: false).plan
  }

  private func check(_ operation: Snapshot, in model: AppModel) throws {
    guard generation == operation.generation, !Task.isCancelled else { throw CancellationError() }
    if let error = refusal(in: model, required: operation.required) { throw error }
    // A normal refresh can rebind a new writer to an existing controller
    // without a topology change. Never use the old writer to verify a change.
    guard model.profileConnectionGeneration == operation.connection,
          model.displayManager.isEpochCurrent(operation.epoch),
          states(model).map({ ObjectIdentifier($0.controller) }) == operation.controllers else { throw changed }
  }

  private func current(_ step: Step, in model: AppModel) -> Bool {
    guard let state = step.state else { return false }
    let control = step.row.target.control
    guard Revision(state, control) == step.revision else { return false }
    switch control {
    case .brightness: return ProfileHardware.refusal(state, in: model) == nil
    case .contrast, .volume: return ProfileSliderHardware.refusal(control, state: state, in: model) == nil
    case .hdr: return ProfileHDRHardware.refusal(state, in: model) == nil
    case .mode:
      guard let prior = step.row.priorMode else { return false }
      let live: DisplayModeDescriptor?
      if let sources {
        live = sources(model).first { $0.key == step.row.target.key }?.reading(.mode).mode
      } else {
        live = model.displayModes.configurator.achievedMode(for: state.id)?.descriptor
      }
      return live.map { ProfileMode.matches(prior, $0) } == true
    }
  }

  private func read(_ target: ProfileTarget, on state: State, in model: AppModel) async throws -> ProfileReading {
    switch target.control {
    case .brightness: try await inspect(state, target.level, model)
    case .contrast, .volume:
      try await ProfileSliderHardware.inspect(target.control, state: state, target: target.level, in: model)
    case .mode: throw changed
    case .hdr: try await ProfileHDRHardware.inspect(state, target: target.level, in: model)
    }
  }

  private func submit(_ target: ProfileTarget, expectedVolume: UInt16?, on state: State, in model: AppModel,
                      allowed: @escaping @MainActor () -> Bool) async throws -> String {
    switch target.control {
    case .brightness: try await write(target.level, state, model, allowed)
    case .contrast, .volume:
      try await ProfileSliderHardware.write(target.control, level: target.level, state: state, in: model,
                                            expectedVolume: expectedVolume, current: allowed)
    case .mode: throw changed
    case .hdr: try await ProfileHDRHardware.write(target.level, to: state, in: model, current: allowed)
    }
  }

  private func withClaim<T>(
    _ operation: Snapshot, in model: AppModel, body: @MainActor () async throws -> T
  ) async throws -> T {
    guard await model.reconfigurationGate.claim(.profiles).isGranted else { throw occupied }
    do {
      try check(operation, in: model)
      let result = try await body()
      await model.reconfigurationGate.release(.profiles)
      return result
    } catch {
      await model.reconfigurationGate.release(.profiles)
      throw error
    }
  }

  private func preflight(_ snapshot: Snapshot, in model: AppModel) async throws -> Snapshot {
    var result = snapshot
    for (index, step) in snapshot.steps.enumerated() {
      guard let state = step.state, step.row.reason == nil else { continue }
      try check(snapshot, in: model)
      guard current(step, in: model) else { throw changed }
      let target = step.row.target
      if target.control == .mode { continue }
      let reading = try await read(target, on: state, in: model)
      try check(snapshot, in: model)
      guard current(step, in: model) else { throw changed }
      let safe = reading.prior.map { target.control.range.contains($0) } == true
      let warning = reading.warning ?? (safe ? nil : "The previous value cannot be restored.")
      result.steps[index].rawVolume = reading.rawVolume
      result.steps[index].row = ProfilePlanRow(
        target: target, prior: reading.prior, reason: nil, warning: reading.matches ? nil : warning,
        unchanged: reading.matches)
    }
    return result
  }

  func apply(
    _ profile: DisplayProfile, in model: AppModel, automation: Bool, reviewRequested: Bool = false,
    review: @MainActor (ProfilePlan) async -> Bool
  ) async throws -> ProfileResult {
    // A mode switch can rebuild display connections. Finish register writes
    // before switching HDR, and never carry a stale writer into the next step.
    let targets = profile.targets.filter { $0.control != .hdr } + profile.targets.filter { $0.control == .hdr }
    let captured = snapshot(targets, in: model, automation: automation)
    if let blocker = captured.blocker { throw blocker }
    busy = true
    defer { busy = false }
    let incomplete = AutomationError(
      "profile_incomplete", "Some settings are unavailable or cannot be restored. Review this profile in Candela.")
    if automation && captured.steps.contains(where: {
      $0.row.reason != nil || ($0.row.target.control == .mode && !$0.row.unchanged)
    }) { throw incomplete }
    let operation = try await withClaim(captured, in: model) {
      try await preflight(captured, in: model)
    }
    try check(operation, in: model)
    let reviewed = reviewRequested || operation.steps.contains { $0.row.reason != nil || $0.row.warning != nil }
    if reviewed {
      guard !automation else { throw incomplete }
      guard await review(operation.plan) else { throw CancellationError() }
    }
    // Recheck monitor-button edits before the first preview as well as
    // before slider writes. A confirmed preview can outlive a later failure.
    func validateReview() async throws {
      if reviewed {
        let fresh = try await preflight(operation, in: model)
        guard fresh.plan.rows == operation.plan.rows,
              fresh.steps.map(\.rawVolume) == operation.steps.map(\.rawVolume) else { throw changed }
      }
      for step in operation.steps where step.row.reason == nil {
        guard current(step, in: model) else { throw changed }
      }
    }
    if profile.includesModes {
      if reviewed && operation.steps.contains(where: {
        $0.row.target.control == .mode && $0.row.reason == nil && !$0.row.unchanged
      }) {
        try await withClaim(operation, in: model) { try await validateReview() }
      }
      return try await performWithModes(operation, profile: profile, reviewed: reviewed, in: model)
    }
    return try await withClaim(operation, in: model) {
      try await validateReview()
      history.removeAll()
      return try await perform(operation, profile: profile, in: model)
    }
  }

  func undo(in model: AppModel) async throws -> ProfileResult {
    guard canUndo else { throw AutomationError("unavailable", "There is no profile change to undo.") }
    let saved = history
    let targets = saved.map { entry in
      guard let prior = entry.priorMode else { return entry.applied }
      return ProfileTarget(key: entry.applied.key, name: entry.applied.name, level: 0, control: .mode, mode: prior)
    }
    let operation = snapshot(targets, in: model, automation: false)
    if let blocker = operation.blocker { throw blocker }
    busy = true
    defer { busy = false }
    if targets.contains(where: { $0.control == .mode }) {
      return try await performWithModes(operation, restoring: saved, in: model)
    }
    return try await withClaim(operation, in: model) {
      history.removeAll()
      return try await perform(operation, restoring: saved, in: model)
    }
  }

  /// Undo checks the live mapped value immediately before each restore. An
  /// intervening edit, including going away and back, forfeits just that row.
  private func restore(
    _ saved: Restore, step: Step, operation: Snapshot, in model: AppModel
  ) async throws -> Step {
    var result = step
    guard let level = saved.prior, saved.applied.control.range.contains(level) else {
      result.skip("The previous value could not be verified or safely restored.")
      return result
    }
    guard let state = step.state, state.controller === saved.controller,
          saved.revision.stillOwns(step.revision), current(step, in: model) else {
      result.skip("The display or setting changed after applying the profile.")
      return result
    }
    let reading: ProfileReading
    do {
      reading = try await read(saved.applied, on: state, in: model)
    } catch let error as AutomationError {
      try check(operation, in: model)
      result.skip(error.message)
      return result
    }
    try check(operation, in: model)
    guard reading.matches, current(step, in: model) else {
      result.skip("The applied value could not be confirmed.")
      return result
    }
    let target = ProfileTarget(key: saved.applied.key, name: saved.applied.name, level: level,
                               control: saved.applied.control)
    result.rawVolume = reading.rawVolume
    result.row = ProfilePlanRow(target: target, prior: saved.applied.level, reason: nil, warning: nil)
    return result
  }

  private func perform(
    _ operation: Snapshot, profile: DisplayProfile? = nil, restoring saved: [Restore]? = nil,
    in model: AppModel, modeRows: [ProfileOutcome] = [], modeUndo: [Restore] = []
  ) async throws -> ProfileResult {
    var rows = modeRows
    var stopped: String?
    var undo = modeUndo
    for (index, original) in operation.steps.enumerated() {
      var step = original
      do {
        if stopped == nil, step.row.reason == nil, let saved {
          try check(operation, in: model)
          step = try await restore(saved[index], step: step, operation: operation, in: model)
        }
        let row = step.row
        guard let state = step.state, row.reason == nil, stopped == nil else {
          rows.append(ProfileOutcome(target: row.target, state: "skipped", detail: row.reason ?? stopped))
          continue
        }
        try check(operation, in: model)
        guard current(step, in: model) else { throw changed }
        if row.unchanged {
          switch row.target.control {
          case .brightness: ProfileHardware.adoptMatch(row.target.level, on: state)
          case .contrast, .volume:
            ProfileSliderHardware.adoptMatch(row.target.control, level: row.target.level, state: state)
          case .hdr, .mode: break
          }
          rows.append(ProfileOutcome(target: row.target, state: "unchanged", detail: nil))
          continue
        }
        let status = try await submit(row.target, expectedVolume: step.rawVolume,
                                      on: state, in: model) { [self] in
          (try? check(operation, in: model)) != nil
        }
        if row.target.control == .hdr {
          // The transition itself may post a CoreGraphics reconfiguration.
          // Accept its readback only for this controller. The next step still
          // requires the original epoch before performing any new writes.
          guard generation == operation.generation, !Task.isCancelled,
                model.displays.contains(where: { $0.id == state.id && $0.controller === state.controller })
          else { throw changed }
          if let error = refusal(in: model, required: operation.required) { throw error }
        } else {
          try check(operation, in: model)
        }
        if status == "skipped" {
          if saved == nil { throw changed }
          rows.append(ProfileOutcome(target: row.target, state: status,
                                     detail: "The volume changed after applying the profile."))
          continue
        }
        let verified = status == "applied" || status == "software_only"
        let detail = verified ? row.warning : "Candela could not verify the new value."
        rows.append(ProfileOutcome(target: row.target, state: status, detail: detail))
        if saved == nil && !operation.automation {
          undo.append(Restore(
            applied: row.target, prior: verified && row.warning == nil ? row.prior : nil,
            controller: state.controller, revision: Revision(state, row.target.control)))
        }
      } catch {
        let detail = (error as? AutomationError)?.message ?? "The display change was interrupted."
        rows.append(ProfileOutcome(target: step.row.target, state: "failed", detail: detail))
        stopped = "Stopped after a previous display change failed."
      }
    }
    guard generation == operation.generation else { throw CancellationError() }
    history = undo
    let uncertain = Set(rows.filter { ["failed", "unverified"].contains($0.state) }.map(\.target.id))
    let skipped = Set(rows.filter { $0.state == "skipped" }.map(\.target.id))
    model.profiles.noteApplied(profile, unverified: uncertain, skipped: skipped, in: model)
    let summary = summary(rows, undo: saved != nil)
    message = operation.automation ? nil : summary
    return ProfileResult(message: summary, rows: rows)
  }

  private func summary(_ rows: [ProfileOutcome], undo: Bool) -> String {
    let changed = rows.filter { $0.state == "applied" || $0.state == "software_only" }.count
    let software = rows.filter { $0.state == "software_only" }.count
    let unchanged = rows.filter { $0.state == "unchanged" }.count
    let skipped = rows.filter { $0.state == "skipped" }.count
    let unverified = rows.filter { $0.state == "unverified" }.count
    let brightnessOnly = rows.allSatisfy { $0.target.control == .brightness }
    if unchanged == rows.count { return brightnessOnly ? "Brightness already matches." : "Settings already match." }
    var parts: [String] = []
    if changed > 0 {
      let verb = undo ? "Restored" : "Applied"
      parts.append(brightnessOnly
        ? "\(verb) on \(changed) \(changed == 1 ? "display" : "displays")."
        : "\(verb) \(changed) \(changed == 1 ? "setting" : "settings").")
    }
    if software > 0 { parts.append("\(software) used software dimming.") }
    if unchanged > 0 { parts.append("\(unchanged) unchanged.") }
    if unverified > 0 { parts.append("\(unverified) unverified.") }
    if skipped > 0 { parts.append("\(skipped) skipped.") }
    if let failure = rows.first(where: { $0.state == "failed" }) {
      parts.append(failure.detail ?? "A display change failed.")
    }
    return parts.joined(separator: " ")
  }
}

// MARK: - Reversible mode changes

extension ProfileApply {
  /// The CLI must not wait on a local countdown or keep applying settings
  /// after its caller has gone. One request can start at most one preview.
  func requestModePreview(_ profile: DisplayProfile, in model: AppModel) throws -> Bool {
    let operation = snapshot(profile.targets, in: model, automation: true)
    if let error = operation.blocker { throw error }
    guard !operation.steps.contains(where: { $0.row.reason != nil }) else {
      throw AutomationError("profile_incomplete", "Some settings are unavailable. Review this profile in Candela.")
    }
    guard let step = operation.steps.first(where: { $0.mode != nil && !$0.row.unchanged }) else { return false }
    guard let state = step.state, let mode = step.mode, model.displayModes.confirmation != nil,
          modeAllowed(step, operation, in: model) else { throw changed }
    try model.displayModes.requestProfilePreview(mode, on: state.id) { [weak self, weak model] in
      guard let self, let model, model.profiles.profiles.contains(profile) else { return false }
      return self.modeAllowed(step, operation, in: model)
    }
    return true
  }

  /// Called again after the coordinator has queued the selection and taken
  /// its own claim. Its own isApplying flag is expected at that point.
  private func modeAllowed(_ step: Step, _ operation: Snapshot, in model: AppModel) -> Bool {
    guard let state = step.state, !Task.isCancelled, generation == operation.generation,
          !model.isResetting, !model.isSafeMode, !model.isCheckupRunning, !model.hdrAction.isRunning,
          !model.synthesis.isWorking, !model.synthesis.isEngaged(displayID: state.id),
          !state.controller.isHDRSettling, model.displayModes.preview == nil,
          operation.required.allSatisfy({ $0.action.allowed(by: model.automation) }),
          model.profileConnectionGeneration == operation.connection,
          model.displayManager.isEpochCurrent(operation.epoch),
          states(model).map({ ObjectIdentifier($0.controller) }) == operation.controllers,
          current(step, in: model) else { return false }
    if sources == nil {
      let online = model.displayModes.configurator.displays()
      guard let display = online.first(where: { $0.id == state.id }), !display.isInMirrorSet,
            online.filter({ $0.identity == display.identity }).count == 1 else { return false }
    }
    return true
  }

  /// Reconfiguration posts a burst of topology events. Wait only for that
  /// burst and any resulting refresh, never for a missing panel to reconnect.
  private func followingPreview(_ operation: Snapshot, in model: AppModel) async throws -> Snapshot {
    let deadline = ContinuousClock.now + .seconds(5)
    while model.profileConnectionGeneration == nil ||
            !model.displayManager.isEpochCurrent(model.displayManager.currentEpoch()) {
      guard generation == operation.generation, ContinuousClock.now < deadline else { throw changed }
      try await Task.sleep(for: .milliseconds(80))
    }
    let fresh = snapshot(operation.steps.map(\.row.target), in: model, automation: false, continuing: true)
    if let error = fresh.blocker { throw error }
    guard fresh.generation == operation.generation, fresh.controllers == operation.controllers else { throw changed }
    try check(fresh, in: model)
    return fresh
  }

  /// Mode previews cannot share a claim with slider writes. Complete each
  /// local decision first, then re-inspect the remaining controls under a
  /// fresh claim. A refusal never advances to a subsequent display.
  private func performWithModes(
    _ initial: Snapshot, profile: DisplayProfile? = nil, restoring saved: [Restore]? = nil,
    reviewed: Bool = false, in model: AppModel
  ) async throws -> ProfileResult {
    var operation = initial
    var outcomes: [ProfileOutcome] = []
    var restores: [Restore] = []
    let modeIndices = initial.steps.indices.filter { initial.steps[$0].row.target.control == .mode }
    let otherIndices = initial.steps.indices.filter { initial.steps[$0].row.target.control != .mode }

    // A later preview can change a display we already checked. The refreshed
    // snapshot's prior mode is now that new mode, so compare it to the target
    // before using it as the baseline for the final live check.
    func checkCompletedModes(live: Bool) throws {
      for (position, index) in zip(outcomes.indices, modeIndices) where outcomes[position].state != "skipped" {
        let step = operation.steps[index]
        guard step.row.reason == nil, step.row.unchanged, !live || current(step, in: model) else {
          let reason = step.row.reason ?? "The display no longer matches the requested mode."
          outcomes[position] = ProfileOutcome(target: step.row.target, state: "failed", detail: reason)
          restores.removeAll { $0.applied.id == step.row.target.id }
          continue
        }
      }
      if outcomes.contains(where: { $0.state == "failed" }) { throw changed }
    }

    try check(initial, in: model)
    history.removeAll()
    do {
      for index in modeIndices {
        let original = initial.steps[index]
        let step = operation.steps[index]
        let target = step.row.target
        if let reason = original.row.reason {
          outcomes.append(ProfileOutcome(target: target, state: "skipped", detail: reason))
          continue
        }
        guard let state = step.state, let before = step.row.priorMode, let previous = original.row.priorMode,
              step.row.reason == nil, state.controller === original.state?.controller,
              ProfileMode.matches(before, previous), modeAllowed(step, operation, in: model) else { throw changed }
        if let saved {
          let record = saved[index]
          guard record.controller === state.controller,
                record.applied.mode.map({ ProfileMode.matches(before, $0) }) == true,
                record.previewID == model.displayModes.previewStatus(for: state.id)?.id else {
            outcomes.append(ProfileOutcome(target: target, state: "skipped",
                                           detail: "The display mode changed after applying this profile."))
            continue
          }
        }
        if step.row.unchanged {
          outcomes.append(ProfileOutcome(target: target, state: "unchanged", detail: nil))
          continue
        }
        guard !operation.automation, let mode = step.mode else { throw changed }
        let captured = operation
        try await preview(mode, state, model) { [weak self, weak model] in
          guard let self, let model else { return false }
          return self.modeAllowed(step, captured, in: model)
        }
        guard initial.generation == generation else { throw CancellationError() }
        if saved == nil {
          restores.append(Restore(applied: target, prior: nil, controller: state.controller, revision: .mode,
                                  priorMode: before, previewID: model.displayModes.previewStatus(for: state.id)?.id))
        }
        outcomes.append(ProfileOutcome(target: target, state: "applied", detail: nil))
        operation = try await followingPreview(operation, in: model)
        try checkCompletedModes(live: false)
      }

      return try await withClaim(operation, in: model) {
        var remaining = operation
        remaining.steps = try otherIndices.map { index in
          let old = initial.steps[index]
          let fresh = operation.steps[index]
          if old.row.reason != nil { return old }
          guard old.state?.controller === fresh.state?.controller else { throw changed }
          if saved == nil {
            guard fresh.row.reason == nil, old.revision?.stillOwns(fresh.revision) == true,
                  current(fresh, in: model) else { throw changed }
          }
          return fresh
        }
        if saved == nil && !remaining.steps.isEmpty && (reviewed || !restores.isEmpty) {
          remaining = try await preflight(remaining, in: model)
          guard remaining.plan.rows == otherIndices.map({ initial.steps[$0].row }),
                remaining.steps.map(\.rawVolume) == otherIndices.map({ initial.steps[$0].rawVolume })
          else { throw changed }
        }
        try checkCompletedModes(live: true)
        let prior = saved.map { records in otherIndices.map { records[$0] } }
        return try await perform(remaining, profile: profile, restoring: prior, in: model,
                                 modeRows: outcomes, modeUndo: restores)
      }
    } catch {
      guard generation == initial.generation else { throw CancellationError() }
      // Preserve earlier explicit Keep decisions and offer Undo even if a
      // later display was disconnected or the user declined its preview.
      history = restores
      let completed = Set(outcomes.map(\.target.id))
      let detail = (error as? AutomationError)?.message ?? "The preview was cancelled."
      var needsFailure = !outcomes.contains { $0.state == "failed" }
      for index in modeIndices + otherIndices {
        let step = initial.steps[index]
        if completed.contains(step.row.target.id) { continue }
        outcomes.append(ProfileOutcome(target: step.row.target, state: needsFailure ? "failed" : "skipped",
                                       detail: needsFailure ? detail : "Stopped after the display preview."))
        needsFailure = false
      }
      if needsFailure { throw error }
      let report = summary(outcomes, undo: saved != nil)
      if !initial.automation { message = report }
      return ProfileResult(message: report, rows: outcomes)
    }
  }
}
