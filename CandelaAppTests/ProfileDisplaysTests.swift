import AppKit
import CandelaKit
import SwiftUI
import Testing

@MainActor @Suite("Profile display cards")
struct ProfileDisplaysTests {
  private var mode: ProfileValue {
    ProfileValue(level: nil, reason: nil, mode: DisplayModeDescriptor(
      logicalWidth: 1440, logicalHeight: 2560, pixelWidth: 2880, pixelHeight: 5120, refreshHz: 120))
  }

  @Test func pickerUsesDisplayIdentityAndExplainsUnavailableDisplays() throws {
    let sources = [
      ProfileSource(key: "left", name: "Studio", level: 45, visible: true, reason: nil),
      ProfileSource(key: "right", name: "Studio", level: 45, visible: false, reason: nil),
      ProfileSource(key: "low", name: "Laptop", level: 5, visible: true,
                    reason: "Set brightness to at least 10% before saving this display."),
    ]
    var keys: Set<String> = ["left"]
    let selection = Binding(get: { keys }, set: { keys = $0 })
    try inspect(sources, selection: selection) { _, elements in
      let controls = elements.filter { ($0.accessibilityRole?() ?? nil) == .checkBox }
      #expect(controls.count == 3)
      let right = try #require(controls.first {
        ($0.accessibilityLabel?() ?? nil) == "Include Studio (2), 45%, Hidden in the menu bar"
      })
      let low = try #require(controls.first {
        ($0.accessibilityLabel?() ?? nil)?.contains("at least 10%") == true
      })
      #expect(low.isAccessibilityEnabled?() == false)
      #expect(right.accessibilityPerformPress?() == true)
      #expect(keys == ["left", "right"])
    }
  }

  @Test func summaryKeepsLongNamesAccessibleWithoutGrowingTheCard() {
    let sources = (1...3).map { index in
      ProfileSource(key: "\(index)", name: "An exceptionally long monitor name \(index)",
                    level: 30 * index, visible: true, reason: nil)
    }
    inspect(sources, selection: nil) { size, elements in
      #expect(size.width == SettingsTheme.pageWidth)
      #expect(size.height > 100 && size.height <= 180)
      #expect(!elements.contains { ($0.accessibilityRole?() ?? nil) == .checkBox })
      for source in sources {
        #expect(elements.contains {
          ($0.accessibilityLabel?() ?? nil) == "\(source.name), \(source.level)%"
        })
      }
    }
  }

  @Test(arguments: Array(1...6))
  func cardFitsBothEditorsAndKeepsEveryDisplaySelectable(count: Int) throws {
    let sources = (1...count).map { index in
      ProfileSource(key: "\(index)", name: "Studio display \(index)", level: 100,
                    visible: true, reason: nil)
    }
    for width in [SettingsTheme.pageWidth, CGFloat(550 - 32)] {
      var keys: Set<String> = []
      let selection = Binding(get: { keys }, set: { keys = $0 })
      try inspect(sources, selection: selection, width: width) { size, elements in
        #expect(size.width == width)
        #expect(size.height <= (count <= 3 ? 180 : 335))
        let controls = elements.filter { ($0.accessibilityRole?() ?? nil) == .checkBox }
        #expect(controls.count == count)
        for source in sources {
          let control = try #require(controls.first {
            ($0.accessibilityLabel?() ?? nil) == "Include \(source.name), 100%"
          })
          #expect(control.accessibilityPerformPress?() == true)
          #expect(keys.contains(source.key))
        }
      }
    }
  }

  @Test(arguments: Array(1...6))
  func expandedChoicesFitBothWidths(count: Int) {
    let sources = (1...count).map { index in
      ProfileSource(key: "\(index)", name: "Studio display \(index)", level: 100, visible: true, reason: nil,
                    values: [.contrast: ProfileValue(level: 100, reason: nil),
                             .volume: ProfileValue(level: 42, reason: nil),
                             .mode: mode,
                             .hdr: ProfileValue(level: 0, reason: nil)])
    }
    for width in [SettingsTheme.pageWidth, CGFloat(550 - 32)] {
      inspect(sources, selection: .constant(Set(sources.map(\.key))), width: width,
              choices: .constant([:]), expanded: true) { size, elements in
        #expect(size.width == width)
        // All five options fit without repeating the header's brightness meter.
        #expect(size.height <= (count <= 3 ? 300 : 590))
        let controls = elements.filter { ($0.accessibilityRole?() ?? nil) == .checkBox }
        #expect(controls.count == count * (ProfileControl.allCases.count + 1))
        let modes = controls.filter {
          ($0.accessibilityLabel?() ?? nil)?.contains("Display mode, \(mode.valueText(.mode))") == true
        }
        #expect(modes.count == count)
      }
    }
  }

  @Test func choicesStayWithEachDisplayAndHDRIsAlwaysExclusive() throws {
    let sources = ["Desk", "Studio"].map { name in
      ProfileSource(key: name, name: name, level: 100, visible: true, reason: nil,
                    values: [.contrast: ProfileValue(level: 100, reason: nil),
                             .volume: ProfileValue(level: 42, reason: nil),
                             .mode: mode,
                             .hdr: ProfileValue(level: 0, reason: nil)])
    }
    var choices: [String: Set<ProfileControl>] = [:]
    let binding = Binding(get: { choices }, set: { choices = $0 })
    let steps: [(String, Set<ProfileControl>)] = [
      ("Contrast, 100%", [.brightness, .contrast]),
      ("Volume, 42%", [.brightness, .contrast, .volume]),
      ("Display mode, \(mode.valueText(.mode))", [.brightness, .contrast, .volume, .mode]),
      ("HDR, Off", [.hdr]),
      ("Display mode, \(mode.valueText(.mode))", [.mode]),
      ("HDR, Off", [.hdr]),
      ("Brightness, 100%", [.brightness]),
    ]
    for (label, expected) in steps {
      try inspect(sources, selection: .constant(["Desk", "Studio"]), choices: binding, expanded: true) { _, elements in
        let toggle = try #require(elements.first { ($0.accessibilityLabel?() ?? nil) == "Desk, \(label)" })
        #expect(toggle.accessibilityPerformPress?() == true)
        #expect(choices == ["Desk": expected])
      }
    }
  }

  @Test func otherControlsRemainUsableWhenBrightnessIsUnavailable() throws {
    let source = ProfileSource(key: "desk", name: "Desk", level: 5, visible: true,
                               reason: "Brightness too low", values: [.volume: ProfileValue(level: 42, reason: nil)])
    var choices: [String: Set<ProfileControl>] = ["desk": []]
    let binding = Binding(get: { choices }, set: { choices = $0 })
    try inspect([source], selection: .constant(["desk"]), choices: binding, expanded: true) { _, elements in
      let brightness = try #require(elements.first {
        ($0.accessibilityLabel?() ?? nil)?.contains("Brightness too low") == true
      })
      #expect(brightness.isAccessibilityEnabled?() == false)
      let volume = try #require(elements.first {
        ($0.accessibilityLabel?() ?? nil) == "Desk, Volume, 42%"
      })
      #expect(volume.accessibilityPerformPress?() == true)
      #expect(choices["desk"] == [.volume])
    }
  }

  @Test func anUnavailableModeCanBeRemovedButCannotBeSelected() throws {
    let source = ProfileSource(key: "desk", name: "Desk", level: 80, visible: true, reason: nil,
                               values: [.mode: ProfileValue(level: nil, reason: "Stop mirroring first.")])
    var choices: [String: Set<ProfileControl>] = ["desk": [.brightness, .mode]]
    for included in [true, false] {
      // Each inspection creates a new hosting tree and needs the updated
      // initial value, just as a real @State binding publishes on redraw.
      let binding = Binding(get: { choices }, set: { choices = $0 })
      try inspect([source], selection: .constant(["desk"]), choices: binding, expanded: true) { _, elements in
        let toggle = try #require(elements.first {
          ($0.accessibilityLabel?() ?? nil) == "Desk, Display mode, Unavailable, Stop mirroring first."
        })
        #expect(toggle.isAccessibilityEnabled?() == included)
        if included { #expect(toggle.accessibilityPerformPress?() == true) }
        #expect(choices["desk"] == [.brightness])
      }
    }
  }

  private func inspect(
    _ sources: [ProfileSource], selection: Binding<Set<String>>?, width: CGFloat = SettingsTheme.pageWidth,
    choices: Binding<[String: Set<ProfileControl>]>? = nil, expanded: Bool = false,
    check: (CGSize, [AnyObject]) throws -> Void
  ) rethrows {
    EnhancedAccessibility.enable()
    defer { EnhancedAccessibility.disable() }
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), profiles: ProfileLibrary(defaults: InMemoryDefaults()))
    let picker = ProfileDisplays(
      model: model, sources: sources, selection: selection, choices: choices,
      controls: expanded ? ProfileControl.allCases : [.brightness], expanded: expanded)
    let host = NSHostingView(rootView: Group {
      if width == SettingsTheme.pageWidth { picker.formStyle(.grouped) }
      else { picker }
    }.frame(width: width).fixedSize(horizontal: false, vertical: true))
    host.setFrameSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    func nodes(_ element: Any) -> [AnyObject] {
      let object = element as AnyObject
      return [object] + (object.accessibilityChildren?() ?? []).flatMap(nodes)
    }
    try check(host.frame.size, nodes(host))
  }
}
