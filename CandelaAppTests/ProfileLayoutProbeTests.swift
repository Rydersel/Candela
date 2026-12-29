import AppKit
import CandelaKit
import SwiftUI
import Testing

/// TEST_RUNNER_CANDELA_PROFILE_LAYOUT_DIR=/tmp/candela-layout make test-app
/// Capture the native hierarchy so the text fields and menus render too.
@MainActor @Suite("Profile layout probe")
struct ProfileLayoutProbeTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["CANDELA_PROFILE_LAYOUT_DIR"] != nil))
  func captureLayouts() async throws {
    let directory = URL(fileURLWithPath: try #require(
      ProcessInfo.processInfo.environment["CANDELA_PROFILE_LAYOUT_DIR"]))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let names = ["Studio Display", "Reference", "Reference", "Editing and colour reference monitor",
                 "Projector", "Side Display"]
    let levels = [80, 42, 57, 73, 30, 65]
    let discovery = ScriptedDiscovery()
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), profiles: ProfileLibrary(defaults: InMemoryDefaults()),
                         discoverDisplays: { discovery.discover($0) })
    await model.refresh()
    let builtIns = model.builtIn == nil ? 0 : 1
    for count in 1...6 {
      discovery.topology = (0..<(count - builtIns)).map { index in
        (id: UInt32(9001 + index), key: "profile-layout-\(index)", name: names[index])
      }
      await model.refresh()
      // Only restore the in-memory level on fake externals, without writing
      // hardware or persisting preferences. Leave any built-in panel alone.
      for (index, state) in model.displays.enumerated() {
        state.controller.discardProfileBrightness(Double(levels[index]) / 100, software: nil)
      }
      let sources = model.profiles.sources(in: model).map {
        ProfileSource(key: $0.key, name: $0.name, level: max(10, $0.level), visible: true, reason: nil)
      }
      try #require(sources.count == count)
      for profile in model.profiles.profiles { try model.profiles.delete(id: profile.id) }
      let keys = Set(sources.map(\.key))
      try model.profiles.save(name: "Work", keys: keys, sources: sources)
      for (name, level) in [("Evening", 35), ("Presentation", 95)] {
        try model.profiles.save(name: name, keys: keys, sources: sources.map {
          ProfileSource(key: $0.key, name: $0.name, level: level, visible: true, reason: nil)
        })
      }

      try await capture(settings(ProfilesPage()), model: model,
                        to: directory.appendingPathComponent("manager-\(count).png"))
      if count == 3, let profile = model.profiles.profiles.first {
        let reminder = UpdateReminderState()
        reminder.willShowUpdate(version: "1.1", userInitiated: false, handledByStandardDriver: false)
        try await capture(settings(ProfileSettingsEditor(profileID: profile.id)).environment(reminder),
                          model: model, to: directory.appendingPathComponent("edit-shortcut.png"))
      }
      try await capture(settings(ProfileSettingsEditor(profileID: nil)), model: model,
                        to: directory.appendingPathComponent("editor-\(count).png"))
      let quick = ProfileEditor(model: model, profile: nil, close: {})
        .padding(16).frame(width: 550).fixedSize(horizontal: false, vertical: true)
        .background(SettingsTheme.noticeFill)
      try await capture(quick, model: model, to: directory.appendingPathComponent("quick-\(count).png"))

      // Exercise the narrow three-column layout even when the host has no
      // external displays with known controls or display modes.
      let expanded = sources.enumerated().map { index, source in
        var sample = source
        sample.values = [
          .contrast: ProfileValue(level: 100, reason: nil),
          .volume: index == 1 ? ProfileValue(level: nil, reason: "Volume unavailable")
                              : ProfileValue(level: 42, reason: nil),
          .mode: ProfileValue(level: nil, reason: nil, mode: DisplayModeDescriptor(
            logicalWidth: 2560, logicalHeight: 1440, pixelWidth: 5120, pixelHeight: 2880, refreshHz: 119.9)),
          .hdr: ProfileValue(level: 0, reason: nil),
        ]
        return sample
      }
      let choices: [String: Set<ProfileControl>] = [expanded[0].key: [.brightness, .contrast, .volume, .mode]]
      let picker = ProfileDisplays(model: model, sources: expanded, selection: .constant(keys),
                                   choices: .constant(choices), controls: ProfileControl.allCases, expanded: true)
      let options = picker
        .padding(16).frame(width: 550).fixedSize(horizontal: false, vertical: true)
        .background(SettingsTheme.noticeFill)
      try await capture(options, model: model, to: directory.appendingPathComponent("options-\(count).png"))
      // A Settings scene can place the same checkboxes on the opposite
      // side from the standalone editor. Exercise both form environments.
      let settingsOptions = picker.formStyle(.grouped)
        .frame(width: SettingsTheme.pageWidth).fixedSize(horizontal: false, vertical: true)
        .background(SettingsTheme.noticeFill)
      try await capture(settingsOptions, model: model,
                        to: directory.appendingPathComponent("settings-options-\(count).png"))
    }

    let prior = DisplayModeDescriptor(logicalWidth: 2560, logicalHeight: 1440,
                                      pixelWidth: 2560, pixelHeight: 1440, refreshHz: 60)
    let next = DisplayModeDescriptor(logicalWidth: 2560, logicalHeight: 1440,
                                     pixelWidth: 5120, pixelHeight: 2880, refreshHz: 119.9)
    let plan = ProfilePlan(rows: [
      ProfilePlanRow(target: ProfileTarget(key: "a", name: names[3], level: 0, control: .mode, mode: next),
                     prior: nil, reason: nil, warning: nil, priorMode: prior),
      ProfilePlanRow(target: ProfileTarget(key: "a", name: names[3], level: 80),
                     prior: 40, reason: nil, warning: nil),
      ProfilePlanRow(target: ProfileTarget(key: "b", name: names[4], level: 55),
                     prior: nil, reason: "Display is not connected.", warning: nil),
    ], blocker: nil)
    let review = ProfileReview(name: "Work", plan: plan, cancel: {}, apply: {})
      .padding(16).frame(width: 420).fixedSize(horizontal: false, vertical: true)
      .background(SettingsTheme.noticeFill)
    try await capture(review, model: model, to: directory.appendingPathComponent("review-mode.png"))
  }

  private func settings(_ page: some View) -> some View {
    return HStack(spacing: 0) {
      SettingsSidebar(selection: .constant(.pane(.profiles))).frame(width: 224)
      Rectangle().fill(.white.opacity(0.08)).frame(width: 1)
      page.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(width: 1040, height: 660)
    // Offscreen AppKit capture drops the canvas blur, exposing hard circles.
    // Use the static dialog ground for these layout-only comparisons.
    .background(SettingsTheme.noticeFill)
  }

  private func capture(_ view: some View, model: AppModel, to file: URL) async throws {
    let host = NSHostingView(rootView: view.environment(model)
      .environment(\.settingsAccent, SettingsRegistry.descriptor(for: .profiles).accent)
      .environment(\.colorScheme, .dark).transaction { $0.disablesAnimations = true })
    let window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: host.fittingSize),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    defer { window.contentView = nil; window.close() }
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(150))
    window.setContentSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    try data.write(to: file, options: .atomic)
  }
}
