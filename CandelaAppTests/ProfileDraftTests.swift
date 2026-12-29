import AppKit
import SwiftUI
import Testing

@MainActor @Suite("Profile drafts across display changes")
struct ProfileDraftTests {
  private func screen(_ key: String, _ name: String) -> ProfileSource {
    ProfileSource(key: key, name: name, level: 75, visible: true, reason: nil,
                  values: [.contrast: ProfileValue(level: 42, reason: nil)])
  }

  @Test func reconnectUsesIdentityAndKeepsTheChosenControls() throws {
    let desk = screen("desk", "Studio")
    let laptop = screen("laptop", "Built-in")
    let replacement = screen("swap", "Studio")
    var draft = ProfileDraft([desk, laptop])
    draft.choices[desk.key] = [.contrast]
    let library = ProfileLibrary(defaults: InMemoryDefaults())

    let connected = [replacement, laptop]
    draft.remember(connected)
    #expect(draft.disconnected(from: connected) == [desk.key])
    #expect(draft.names[desk.key] == desk.name)
    #expect(draft.selections == [desk.key: [.contrast], laptop.key: [.brightness]])
    #expect(throws: AutomationError.self) {
      try library.save(name: "Work", selections: draft.selections, sources: connected)
    }
    #expect(library.profiles.isEmpty)

    let back = [laptop, desk]
    #expect(draft.disconnected(from: back).isEmpty)
    let saved = try library.save(name: "Work", selections: draft.selections, sources: back)
    #expect(saved.targets.map(\.control) == [.brightness, .contrast])
    #expect(saved.targets.map(\.level) == [75, 42])
  }

  @Test func removalIsExplicitAndOnlyAffectsTheChosenDisplay() throws {
    let first = screen("a", "Reference")
    let second = screen("b", "Reference")
    var draft = ProfileDraft([first])
    draft.remember([first, second])
    draft.keys.insert(second.key)
    draft.choices[second.key] = [.contrast]
    draft.remember([])
    #expect(draft.disconnected(from: []) == ["a", "b"])
    #expect(draft.names[first.key] == "Reference (1)")
    #expect(draft.names[second.key] == "Reference (2)")

    draft.keys.remove(first.key)
    #expect(draft.disconnected(from: [first]) == [second.key])
    #expect(draft.selections == [second.key: [.contrast]])
    let library = ProfileLibrary(defaults: InMemoryDefaults())
    let saved = try library.save(name: "Work", selections: draft.selections, sources: [first, second])
    #expect(saved.targets == [ProfileTarget(key: second.key, name: "Reference (2)", level: 42, control: .contrast)])
  }

  @Test(arguments: [false, true])
  func editorLetsYouRemoveADepartedDisplay(inSettings: Bool) async throws {
    let discovery = ScriptedDiscovery([(id: 9017, key: "draft-\(UUID())", name: "Desk")])
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), profiles: ProfileLibrary(defaults: InMemoryDefaults()),
                         discoverDisplays: { discovery.discover($0) })
    await model.refresh()
    let editor = ProfileEditor(model: model, profile: nil, inSettings: inSettings, close: {})
    // Simulate a display leaving between the initial selection and a redraw.
    discovery.topology = []
    await model.refresh()
    EnhancedAccessibility.enable()
    defer { EnhancedAccessibility.disable() }
    let host = NSHostingView(rootView: editor.frame(width: inSettings ? SettingsTheme.pageWidth : 518))
    host.setFrameSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    func removeButton(_ object: AnyObject) -> AnyObject? {
      if (object.accessibilityLabel?() ?? nil) == "Remove Desk from this profile" { return object }
      for child in (object.accessibilityChildren?() ?? nil) ?? [] {
        if let found = removeButton(child as AnyObject) { return found }
      }
      return nil
    }
    let button = try #require(removeButton(host))
    #expect(button.isAccessibilityEnabled?() == true)
    #expect(button.accessibilityPerformPress?() == true)
    for _ in 0..<50 {
      host.layoutSubtreeIfNeeded()
      if removeButton(host) == nil { break }
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(removeButton(host) == nil)
    #expect(model.profiles.profiles.isEmpty)
  }
}
