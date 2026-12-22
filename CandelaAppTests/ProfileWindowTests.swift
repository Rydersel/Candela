import AppKit
import CandelaKit
import SwiftUI
import Testing

@MainActor @Suite("Profile windows")
struct ProfileWindowTests {
  @Test func bothEditorsExplainWhatTheDisclosureChanges() async throws {
    let discovery = ScriptedDiscovery([(id: 9017, key: "profile-editor-\(UUID())", name: "Studio")])
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), profiles: ProfileLibrary(defaults: InMemoryDefaults()),
                         discoverDisplays: { discovery.discover($0) })
    await model.refresh()
    for inSettings in [false, true] {
      let editor = ProfileEditor(model: model, profile: nil, inSettings: inSettings, close: {})
      try inspect(editor, width: inSettings ? SettingsTheme.pageWidth : 550) { nodes in
        let disclosure = try #require(nodes.first {
          ($0.accessibilityLabel?() ?? nil) == "Customize what’s saved"
        })
        #expect(disclosure.accessibilityPerformPress?() == true)
        #expect(model.profiles.profiles.isEmpty)
      }
    }
  }

  @Test func reviewCountsAModeAndBrightnessOnTheSameDisplayOnce() throws {
    let prior = DisplayModeDescriptor(logicalWidth: 1920, logicalHeight: 1080,
                                      pixelWidth: 1920, pixelHeight: 1080, refreshHz: 60)
    let next = DisplayModeDescriptor(logicalWidth: 2560, logicalHeight: 1440,
                                     pixelWidth: 5120, pixelHeight: 2880, refreshHz: 119.9)
    let name = "Editing and colour reference monitor"
    let mode = ProfileTarget(key: "a", name: name, level: 0, control: .mode, mode: next)
    let brightness = ProfileTarget(key: "a", name: name, level: 60)
    let plan = ProfilePlan(rows: [
      ProfilePlanRow(target: mode, prior: nil, reason: nil, warning: nil, priorMode: prior),
      ProfilePlanRow(target: brightness, prior: 45, reason: nil, warning: nil),
    ], blocker: nil)
    let review = ProfileReview(name: "Desk", plan: plan, cancel: {}, apply: {})
    try inspect(review) { nodes in
      let apply = try #require(nodes.first { ($0.accessibilityLabel?() ?? nil) == "Apply to 1 Display" })
      #expect(apply.isAccessibilityEnabled?() == true)
    }
  }

  @Test(arguments: [true, false])
  func onlyAvailableChangesCanBeConfirmed(oneAvailable: Bool) throws {
    var rows = [
      ProfilePlanRow(target: ProfileTarget(key: "gone", name: "Portrait", level: 44),
                     prior: nil, reason: "Disconnected", warning: nil),
      ProfilePlanRow(target: ProfileTarget(key: "steady", name: "Laptop", level: 50),
                     prior: 50, reason: nil, warning: nil, unchanged: true),
    ]
    if oneAvailable {
      rows.append(ProfilePlanRow(target: ProfileTarget(key: "active", name: "Projector", level: 76),
                                 prior: nil, reason: nil, warning: "Undo unavailable"))
    }
    var applied = false
    let review = ProfileReview(name: "Evening", plan: ProfilePlan(rows: rows, blocker: nil),
                               cancel: {}, apply: { applied = true })
    try inspect(review) { nodes in
      let label = oneAvailable ? "Apply to 1 Display" : "Apply to 0 Displays"
      let apply = try #require(nodes.first { ($0.accessibilityLabel?() ?? nil) == label })
      #expect(apply.isAccessibilityEnabled?() == oneAvailable)
      if oneAvailable {
        #expect(apply.accessibilityPerformPress?() == true)
        #expect(applied)
      }
      #expect(nodes.contains { ($0.accessibilityLabel?() ?? nil) == "Cancel" })
    }
  }

  @Test func anEmptyCaptureHasALabeledFieldButCannotSave() throws {
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), profiles: ProfileLibrary(defaults: InMemoryDefaults()))
    try inspect(ProfileEditor(model: model, profile: nil, close: {})) { nodes in
      #expect(nodes.contains {
        ($0.accessibilityRole?() ?? nil) == .textField && ($0.accessibilityLabel?() ?? nil) == "Profile name"
      })
      let save = try #require(nodes.first { ($0.accessibilityLabel?() ?? nil) == "Save Profile" })
      #expect(save.isAccessibilityEnabled?() == false)
    }
  }

  @Test func managerKeepsDisconnectedProfilesAvailableForReview() throws {
    let library = ProfileLibrary(defaults: InMemoryDefaults())
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), profiles: library)
    let source = ProfileSource(key: "offline", name: "Portrait", level: 40, visible: true, reason: nil)
    let saved = try library.save(name: "Reading", keys: [source.key], sources: [source])
    try inspect(ProfilesPage().environment(model).frame(height: 550), width: 740) { nodes in
      let labels = nodes.compactMap { $0.accessibilityLabel?() ?? nil }
      #expect(labels.contains("Review Reading"))
      #expect(!labels.contains("Apply Reading"))
      let menu = try #require(nodes.first { ($0.accessibilityRole?() ?? nil) == .menuButton })
      // SwiftUI exposes an icon-only menu's name as its label or its title.
      // An attributed AXTitle traps in Swift's typed String bridge before a cast.
      let object = try #require(menu as? NSObject)
      let title = object.perform(NSSelectorFromString("accessibilityTitle"))?.takeUnretainedValue()
      let menuTitle = (title as? NSAttributedString)?.string ?? (title as? String)
      let menuLabel = menu.accessibilityLabel?() ?? nil
      #expect([menuLabel, menuTitle].contains("More options for Reading"))
      #expect(library.profiles == [saved])
    }
  }

  private func inspect(_ view: some View, width: CGFloat = 420, check: ([AnyObject]) throws -> Void) rethrows {
    EnhancedAccessibility.enable()
    defer { EnhancedAccessibility.disable() }
    let host = NSHostingView(rootView: view.padding(22).frame(width: width))
    host.setFrameSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    func nodes(_ element: Any) -> [AnyObject] {
      let object = element as AnyObject
      return [object] + (object.accessibilityChildren?() ?? []).flatMap(nodes)
    }
    try check(nodes(host))
  }
}
