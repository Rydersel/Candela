import CandelaKit
import Foundation
import Observation

struct DisplayProfile: Identifiable, Equatable, Codable {
  let id: UUID
  var name: String
  let targets: [ProfileTarget]
}

struct ProfileSource: Identifiable {
  let key: String
  let name: String
  let level: Int
  let visible: Bool
  let reason: String?
  var known = true
  var values: [ProfileControl: ProfileValue] = [:]
  var id: String { key }

  func displayName(in sources: [ProfileSource], at index: Int) -> String {
    let duplicate = sources.contains { $0.key != key && $0.name == name }
    return duplicate ? "\(name) (\(index + 1))" : name
  }

  func reading(_ control: ProfileControl) -> ProfileValue {
    if control == .brightness { return ProfileValue(level: level, reason: reason, known: known) }
    return values[control] ?? ProfileValue(level: nil, reason: "This setting is unavailable.", known: false)
  }
}

struct ProfilePlan {
  let rows: [ProfilePlanRow]
  let blocker: String?
}

struct ProfilePlanRow: Identifiable, Equatable {
  let target: ProfileTarget
  let prior: Int?
  let reason: String?
  let warning: String?
  var unchanged = false
  var priorMode: DisplayModeDescriptor?
  var beforeText: String? { priorMode.map(ProfileMode.detail) ?? prior.map(target.control.valueText) }
  var id: ProfileTarget.ID { target.id }
}

struct ProfileResult {
  let message: String
  let rows: [ProfileOutcome]
  var success: Bool {
    !rows.isEmpty && rows.allSatisfy { ["applied", "software_only", "unchanged"].contains($0.state) }
  }
}

struct ProfileOutcome {
  let target: ProfileTarget
  let state: String
  let detail: String?
}

/// Snapshot matching is a UI operation. No timer, mode enumeration, or monitor
/// traffic is needed to display the current profile.
@MainActor @Observable
final class ProfileLibrary {
  private struct Archive: Codable {
    var version = 2
    let profiles: [DisplayProfile]

    static func load(_ data: Data) throws -> Archive? {
      struct Header: Decodable { let version: Int }
      let decoder = JSONDecoder()
      let version = try decoder.decode(Header.self, from: data).version
      guard (1...3).contains(version) else { return nil }
      decoder.userInfo[ProfileTarget.legacyArchive] = version == 1
      let archive = try decoder.decode(Self.self, from: data)
      guard version != 1 || archive.profiles.allSatisfy(\.brightnessOnly) else { return nil }
      guard version >= 3 || !archive.profiles.contains(where: \.includesModes) else { return nil }
      return archive
    }
  }

  private struct Unconfirmed {
    weak var controller: BrightnessController?
    let revision: UInt64
    let sample: UInt64
  }

  let shortcuts = ProfileShortcuts()
  static let storageKey = "displayProfiles"
  private let defaults: UserDefaults
  private var unreadable = false
  private(set) var profiles: [DisplayProfile] = []
  private var preferred: UUID?
  private var uncertain: [String: Unconfirmed] = [:]

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    guard defaults.object(forKey: Self.storageKey) != nil else { return }
    guard let data = defaults.data(forKey: Self.storageKey),
          let archive = try? Archive.load(data),
          Set(archive.profiles.map(\.id)).count == archive.profiles.count,
          Set(archive.profiles.map { $0.name.lowercased() }).count == archive.profiles.count,
          archive.profiles.allSatisfy({ profile in
            Self.valid(profile.name) && profile.name == profile.name.trimmingCharacters(in: .whitespaces)
              && ProfileTarget.valid(profile.targets)
          }) else {
      unreadable = true
      return
    }
    profiles = Self.sorted(archive.profiles)
  }

  private static func sorted(_ items: [DisplayProfile]) -> [DisplayProfile] {
    items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
  }

  private static func valid(_ name: String) -> Bool {
    (1...48).contains(name.count) && name.rangeOfCharacter(from: .controlCharacters) == nil
      && name.rangeOfCharacter(from: .newlines) == nil
      && !["--", "--json", "-h", "--help", "--dry-run"].contains(name)
  }

  func nameError(_ input: String, excluding id: UUID? = nil) -> String? {
    if unreadable { return "Candela couldn’t read the saved profiles. Your existing data is unchanged." }
    let name = input.trimmingCharacters(in: .whitespaces)
    guard Self.valid(name) else { return "Use 1–48 characters on one line and avoid command flags." }
    if profiles.contains(where: { $0.id != id && $0.name.lowercased() == name.lowercased() }) {
      return "A profile with this name already exists."
    }
    return nil
  }

  private func checkedName(_ input: String, excluding id: UUID? = nil) throws -> String {
    if let message = nameError(input, excluding: id) { throw AutomationError("invalid_profile", message) }
    return input.trimmingCharacters(in: .whitespaces)
  }

  var savedControls: Set<ProfileControl> {
    Set(profiles.lazy.flatMap { $0.targets.map(\.control) })
  }

  func includesMode(for key: String) -> Bool {
    profiles.contains { profile in
      profile.targets.contains { $0.key == key && $0.control == .mode }
    }
  }

  func prepareModes(in model: AppModel) {
    let modes = model.displayModes
    for state in model.allControlledStates where modes.catalogs[state.id] == nil {
      modes.refreshCatalog(for: state.id)
    }
  }

  func sources(in model: AppModel, forCapture: Bool = true,
               including controls: Set<ProfileControl> = [],
               liveModes: Set<String> = []) -> [ProfileSource] {
    let _ = model.prefsRevision
    var visible = Set(PanelView.visibleDisplays(model).map(\.id))
    if let builtIn = model.builtIn, PanelView.showsBuiltIn(model) { visible.insert(builtIn.id) }
    let states = model.allControlledStates
    let groups = Dictionary(grouping: states, by: { $0.display.persistenceKey })
    var seen: Set<String> = []
    return states.compactMap { state in
      let key = state.display.persistenceKey
      guard seen.insert(key).inserted else { return nil }
      let raw = state.controller.brightness
      let level = raw.isFinite ? Int((min(1, max(0, raw)) * 100).rounded()) : 0
      let reason: String?
      let ambiguous = groups[key]?.count != 1 || key.isEmpty
      if ambiguous {
        reason = "Candela can’t identify this display uniquely."
      } else if !raw.isFinite || (forCapture && raw < 0.10) {
        reason = "Set brightness to at least 10% before saving this display."
      } else {
        reason = ProfileHardware.refusal(state, in: model)
      }
      let controller = state.controller
      let failure = uncertain[key]
      let uncertainLevel = failure?.controller === controller &&
        failure?.revision == controller.brightnessRevision && failure?.sample == controller.brightnessSample
      var source = ProfileSource(key: key, name: PanelView.title(for: state.display),
                           level: level, visible: visible.contains(state.id), reason: reason,
                           known: !uncertainLevel && controller.profileBrightnessKnown)
      for control in controls where control != .brightness {
        if control == .mode {
          source.values[control] = ambiguous ? ProfileValue(level: nil, reason: reason, known: false) :
            ProfileMode.reading(state, in: model, live: liveModes.contains(key))
          continue
        }
        let value: Int?
        var issue: String?
        if control == .hdr {
          issue = ProfileHDRHardware.refusal(state, in: model)
          value = controller.hdrCapabilityProbed ? (controller.isHDREngaged ? 1 : 0) : nil
        } else {
          issue = ProfileSliderHardware.refusal(control, state: state, in: model)
          value = ProfileSliderHardware.level(control, state: state)
        }
        let canRead = forCapture && !ambiguous && issue == nil && control != .hdr &&
          (control == .volume || state.contrast.profileMapping.readsEnabled)
        if forCapture && issue == nil && value == nil {
          issue = "Set this level in Candela before saving."
        }
        let known = value != nil && (control == .hdr || ProfileSliderHardware.known(control, state: state))
        source.values[control] = ProfileValue(level: value, reason: ambiguous ? reason : issue,
                                              known: known, canRead: canRead)
      }
      return source
    }
  }

  /// Only the editor's explicit Read Levels button can request these reads.
  /// A disconnect, reset, cancelled sheet or competing operation ends the pass.
  func readLevels(for keys: Set<String>, in model: AppModel) async throws -> Int {
    let epoch = model.displayManager.currentEpoch()
    let generation = model.profileConnectionGeneration
    let controls: Set<ProfileControl> = [.contrast, .volume]
    let candidates = sources(in: model, including: controls).filter { keys.contains($0.key) }
    var failures = 0
    for source in candidates {
      guard let state = model.displays.first(where: { $0.display.persistenceKey == source.key }) else { continue }
      let current: @MainActor () -> Bool = {
        !Task.isCancelled && generation != nil && generation == model.profileConnectionGeneration &&
        model.displayManager.isEpochCurrent(epoch) && !model.isResetting && !model.isSafeMode &&
        !model.profileApply.busy && !model.isCheckupRunning && !model.hdrAction.isRunning &&
        model.displays.contains { $0.controller === state.controller }
      }
      for control in [ProfileControl.contrast, .volume] where source.reading(control).canRead {
        guard current() else { throw AutomationError("busy", "Wait for the displays to settle and try again.") }
        do {
          _ = try await ProfileSliderHardware.refresh(control, state: state, in: model, current: current)
        } catch {
          failures += 1
        }
      }
    }
    return failures
  }

  func match(in model: AppModel, sources snapshot: [ProfileSource]? = nil) -> DisplayProfile? {
    guard !profiles.isEmpty, !model.isSafeMode, !model.isResetting, !model.profileApply.busy else { return nil }
    return match(sources: snapshot ?? sources(in: model, including: savedControls))
  }

  func match(sources: [ProfileSource]) -> DisplayProfile? {
    let byKey = Dictionary(grouping: sources, by: \.key)
    var first: DisplayProfile?
    for profile in profiles where profile.targets.allSatisfy({ target in
      guard let group = byKey[target.key], group.count == 1,
            let source = group.first?.reading(target.control), source.reason == nil, source.known else { return false }
      if target.control == .mode {
        guard let current = source.mode, let saved = target.mode else { return false }
        return ProfileMode.matches(saved, current)
      }
      return source.level == target.level
    }) {
      if profile.id == preferred { return profile }
      if first == nil { first = profile }
    }
    return first
  }

  func noteApplied(_ profile: DisplayProfile?, unverified: Set<ProfileTarget.ID>,
                   skipped: Set<ProfileTarget.ID> = [], in model: AppModel) {
    if let profile {
      for target in profile.targets where target.control == .brightness && !skipped.contains(target.id) {
        uncertain.removeValue(forKey: target.key)
      }
      if unverified.isEmpty && skipped.isEmpty { preferred = profile.id }
    }
    guard !unverified.isEmpty else { return }
    for state in model.allControlledStates
    where unverified.contains(.init(key: state.display.persistenceKey, control: .brightness)) {
      uncertain[state.display.persistenceKey] = Unconfirmed(
        controller: state.controller, revision: state.controller.brightnessRevision,
        sample: state.controller.brightnessSample)
    }
  }

  @discardableResult
  func save(name: String, keys: Set<String>, in model: AppModel) throws -> DisplayProfile {
    try save(name: name, selections: Dictionary(uniqueKeysWithValues: keys.map { ($0, [.brightness]) }), in: model)
  }

  @discardableResult
  func save(name: String, selections: [String: Set<ProfileControl>], in model: AppModel) throws -> DisplayProfile {
    guard !model.isSafeMode, !model.isResetting, !model.profileApply.busy else {
      throw AutomationError("busy", "Wait until display controls are available.")
    }
    let controls = Set(selections.values.joined())
    let modeKeys = Set(selections.filter { $0.value.contains(.mode) }.keys)
    let readings = sources(in: model, including: controls, liveModes: modeKeys)
    if !modeKeys.isEmpty {
      guard model.profileConnectionGeneration != nil, !model.isCheckupRunning, !model.hdrAction.isRunning,
            model.displayManager.isEpochCurrent(model.displayManager.currentEpoch()),
            !model.displayModes.isApplying, model.displayModes.preview == nil,
            !model.synthesis.isWorking, !model.rotation.isApplying, model.rotation.preview == nil,
            !model.mirroring.isApplying, model.mirroring.preview == nil,
            !model.arrangement.isApplying, model.arrangement.preview == nil else {
        throw AutomationError("display_busy", "Wait for the display change to finish before saving.")
      }
    }
    return try save(name: name, selections: selections, sources: readings)
  }

  @discardableResult
  func save(name: String, keys: Set<String>, sources: [ProfileSource]) throws -> DisplayProfile {
    try save(name: name, selections: Dictionary(uniqueKeysWithValues: keys.map { ($0, [.brightness]) }), sources: sources)
  }

  @discardableResult
  func save(name: String, selections: [String: Set<ProfileControl>], sources: [ProfileSource]) throws -> DisplayProfile {
    let name = try checkedName(name)
    let unavailable = AutomationError("unavailable", "Check the selected displays and settings before saving.")
    var targets: [ProfileTarget] = []
    var remaining = selections
    for (index, source) in sources.enumerated() where selections[source.key] != nil {
      let label = source.displayName(in: sources, at: index)
      guard let controls = remaining.removeValue(forKey: source.key), !controls.isEmpty else { throw unavailable }
      for control in ProfileControl.allCases where controls.contains(control) {
        let reading = source.reading(control)
        guard reading.available else { throw unavailable }
        targets.append(ProfileTarget(key: source.key, name: label, level: reading.level ?? 0,
                                     control: control, mode: reading.mode))
      }
    }
    guard remaining.isEmpty, ProfileTarget.valid(targets) else { throw unavailable }
    let profile = DisplayProfile(id: UUID(), name: name, targets: targets)
    try persist(profiles + [profile])
    preferred = profile.id
    return profile
  }

  func rename(id: UUID, to name: String) throws {
    guard let i = profiles.firstIndex(where: { $0.id == id }) else { throw Self.missing }
    var revised = profiles
    revised[i].name = try checkedName(name, excluding: id)
    try persist(revised)
  }

  func delete(id: UUID) throws {
    guard profiles.contains(where: { $0.id == id }) else { throw Self.missing }
    try persist(profiles.filter { $0.id != id })
    shortcuts.remove(id)
    if preferred == id { preferred = nil }
  }

  static let missing = AutomationError("profile_not_found", "Choose a saved profile by name.")

  private func persist(_ revised: [DisplayProfile]) throws {
    let version = revised.contains(where: \.includesModes) ? 3 : 2
    let data = try JSONEncoder().encode(Archive(version: version, profiles: revised))
    defaults.set(data, forKey: Self.storageKey)
    profiles = Self.sorted(revised)
  }

  func reset() {
    for profile in profiles { shortcuts.remove(profile.id) }
    defaults.removeObject(forKey: Self.storageKey)
    profiles = []
    unreadable = false
    preferred = nil
    uncertain.removeAll()
  }
}
