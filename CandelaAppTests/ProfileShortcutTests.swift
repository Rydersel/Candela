import CandelaKit
import Foundation
import KeyboardShortcuts
import Testing

@MainActor
struct ProfileShortcutTests {
  private func model(safe: Bool = false) -> AppModel {
    AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
             audioDevices: FakeAudio(), safeMode: safe, profiles: ProfileLibrary(defaults: InMemoryDefaults()))
  }

  private func save(_ model: AppModel) throws -> DisplayProfile {
    try model.profiles.save(name: "Evening", keys: ["a"], sources: [
      ProfileSource(key: "a", name: "Desk", level: 34, visible: true, reason: nil),
    ])
  }

  private let chord = KeyboardShortcuts.Shortcut(.f18, modifiers: [.command, .option, .control, .shift])

  @Test func shortcutFollowsTheSavedIDAndStalePressesAreDropped() throws {
    let app = model()
    let library = app.profiles
    let saved = try save(app)
    let owner = KeyboardShortcuts.Name.profile(saved.id)
    // Disable Carbon registration while exercising real persistence and routing.
    KeyboardShortcuts.disable(owner)
    defer { library.reset(); KeyboardShortcuts.enable(owner) }
    library.shortcuts.assign(chord, to: saved.id, in: app)
    #expect(KeyboardShortcuts.getShortcut(for: owner) == chord)
    #expect(library.shortcuts.unavailable(saved.id))
    try library.rename(id: saved.id, to: "Office")
    #expect(ProfileShortcuts.target(saved.id, pressed: chord, in: app)?.name == "Office")
    #expect(ShortcutAssignments.validate(chord, for: owner, profiles: library.profiles) == .allow)
    for other: KeyboardShortcuts.Name? in [nil, .profile(UUID()), .toggleHDR, .brightnessUp] {
      #expect(ShortcutAssignments.validate(chord, for: other, profiles: library.profiles) != .allow)
    }
    let replacement = KeyboardShortcuts.Shortcut(.f17, modifiers: [.command, .option, .shift])
    library.shortcuts.assign(replacement, to: saved.id, in: app)
    #expect(ProfileShortcuts.target(saved.id, pressed: chord, in: app) == nil)
    #expect(ShortcutAssignments.validate(chord, for: nil, profiles: library.profiles) == .allow)
    try library.delete(id: saved.id)
    #expect(!library.shortcuts.unavailable(saved.id))
    #expect(ProfileShortcuts.target(saved.id, pressed: replacement, in: app) == nil)
    #expect(KeyboardShortcuts.getShortcut(for: owner) == nil)
    #expect(library.shortcuts.assignments.isEmpty)
  }

  @Test func startupClearAndReset() throws {
    let app = model()
    let library = app.profiles
    let saved = try save(app)
    let owner = KeyboardShortcuts.Name.profile(saved.id)
    KeyboardShortcuts.disable(owner)
    defer {
      library.reset()
      KeyboardShortcuts.setShortcut(nil, for: owner)
      KeyboardShortcuts.enable(owner)
    }
    KeyboardShortcuts.setShortcut(chord, for: owner)
    library.shortcuts.restore(in: app)
    #expect(ProfileShortcuts.target(saved.id, pressed: chord, in: app) == saved)
    library.shortcuts.assign(nil, to: saved.id, in: app)
    #expect(KeyboardShortcuts.getShortcut(for: owner) == nil)
    #expect(library.profiles == [saved])
    library.shortcuts.assign(chord, to: saved.id, in: app)
    library.reset()
    #expect(KeyboardShortcuts.getShortcut(for: owner) == nil)
    #expect(library.shortcuts.assignments.isEmpty)
  }

  @Test(arguments: [false, true])
  func safeModeLeavesShortcutsUnarmedAndFreesThemOnRemoval(reset: Bool) throws {
    let app = model(safe: true)
    let saved = try save(app)
    let owner = KeyboardShortcuts.Name.profile(saved.id)
    KeyboardShortcuts.disable(owner)
    defer {
      app.profiles.reset()
      KeyboardShortcuts.setShortcut(nil, for: owner)
      KeyboardShortcuts.enable(owner)
    }
    KeyboardShortcuts.setShortcut(chord, for: owner)
    app.profiles.shortcuts.restore(in: app)
    #expect(app.profiles.shortcuts.assignments.isEmpty)
    if reset { app.profiles.reset() } else { try app.profiles.delete(id: saved.id) }
    #expect(KeyboardShortcuts.getShortcut(for: owner) == nil)
    #expect(ShortcutAssignments.validate(chord, for: nil, profiles: []) == .allow)
    #expect(ProfileShortcuts.target(saved.id, pressed: chord, in: app) == nil)
  }

  @Test func existingKeyboardAssignmentsBlockBothProfileAndControlRecorders() {
    let old = KeyboardShortcuts.getShortcut(for: .contrastDown)
    defer { KeyboardShortcuts.setShortcut(old, for: .contrastDown) }
    KeyboardShortcuts.setShortcut(chord, for: .contrastDown)
    #expect(ShortcutAssignments.validate(chord, for: .contrastDown, profiles: []) == .allow)
    #expect(ShortcutAssignments.validate(chord, for: .toggleHDR, profiles: []) != .allow)
    #expect(ShortcutAssignments.validate(chord, for: .profile(UUID()), profiles: []) != .allow)
    #expect(ShortcutAssignments.validate(chord, for: nil, profiles: []) != .allow)
  }
}
