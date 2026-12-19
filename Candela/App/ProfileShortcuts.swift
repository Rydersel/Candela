import Foundation
import KeyboardShortcuts
import Observation

extension KeyboardShortcuts.Name {
  static func profile(_ id: UUID) -> Self { Self("profile-" + id.uuidString) }
}

/// Validate in both directions, including assignments in temporarily disabled
/// keyboard modes. Turning a mode back on must not make one chord fire twice.
@MainActor
enum ShortcutAssignments {
  static func validate(
    _ chord: KeyboardShortcuts.Shortcut, for owner: KeyboardShortcuts.Name?,
    profiles: [DisplayProfile]
  ) -> KeyboardShortcuts.ValidationResult {
    guard let other = KeyboardShortcuts.storedNames.first(where: {
      $0 != owner && KeyboardShortcuts.getShortcut(for: $0) == chord
    }) else { return .allow }
    if let profile = profiles.first(where: { .profile($0.id) == other }) {
      return .disallow(reason: "This shortcut already applies “\(profile.name)”. Choose a different shortcut.")
    }
    return .disallow(reason: "Another Candela control uses this shortcut. Check Settings → Keyboard.")
  }
}

/// Keep the library's native shortcut storage separate from display settings.
/// The display name can change. Only the saved UUID identifies a shortcut.
@MainActor @Observable
final class ProfileShortcuts {
  private(set) var assignments: [UUID: KeyboardShortcuts.Shortcut] = [:]

  func unavailable(_ id: UUID) -> Bool {
    assignments[id] != nil && !KeyboardShortcuts.isEnabled(for: .profile(id))
  }

  func restore(in model: AppModel) {
    guard !model.isSafeMode else { return }
    for profile in model.profiles.profiles {
      guard let chord = KeyboardShortcuts.getShortcut(for: .profile(profile.id)) else { continue }
      bind(chord, to: profile.id, in: model)
    }
  }

  func assign(_ chord: KeyboardShortcuts.Shortcut?, to id: UUID, in model: AppModel) {
    guard !model.isSafeMode, !model.isResetting, model.profiles.profiles.contains(where: { $0.id == id }),
          assignments[id] != chord else { return }
    guard let chord else { remove(id); return }
    KeyboardShortcuts.setShortcut(chord, for: .profile(id))
    bind(chord, to: id, in: model)
  }

  private func bind(_ chord: KeyboardShortcuts.Shortcut, to id: UUID, in model: AppModel) {
    // Changing an existing chord re-registers its name automatically.
    let first = assignments.updateValue(chord, forKey: id) == nil
    guard first else { return }
    KeyboardShortcuts.onKeyUp(for: .profile(id)) { [weak model] in
      guard let model, let pressed = model.profiles.shortcuts.assignments[id] else { return }
      afterProfileMenuTracking { [weak model] in
        guard let model, let profile = Self.target(id, pressed: pressed, in: model) else { return }
        ProfileWindows.apply(profile, in: model)
      }
    }
  }

  static func target(_ id: UUID, pressed: KeyboardShortcuts.Shortcut, in model: AppModel) -> DisplayProfile? {
    guard !model.isSafeMode, !model.isResetting, !model.profileApply.busy,
          model.profiles.shortcuts.assignments[id] == pressed else { return nil }
    return model.profiles.profiles.first { $0.id == id }
  }

  func remove(_ id: UUID) {
    guard assignments.removeValue(forKey: id) != nil else { return }
    KeyboardShortcuts.removeHandler(for: .profile(id))
    KeyboardShortcuts.setShortcut(nil, for: .profile(id))
  }

  func reset() {
    for id in Array(assignments.keys) { remove(id) }
  }
}
