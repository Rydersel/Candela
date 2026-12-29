import CandelaKit
import CoreGraphics
import SwiftUI
import Testing

/// Layer 2 for the two surfaces the sidebar restructure rearranged:
/// build them with faked data, run them through `ImageRenderer`, and assert
/// only that pixels came out at a plausible size.
///
/// What this covers: a crash in `body` and a render that collapses to nothing.
/// Both surfaces are deep compositions, exactly the shape a `body` mistake
/// hides in until someone opens the window.
///
/// What it is NOT for: appearance. A surface can render at full size and look
/// wrong, and only a human looking at the window catches that.
@Suite("Health render smoke") @MainActor
struct HealthPaneRenderTests {
  /// Well under any surface here and well above a collapsed layout, so nothing
  /// pins a size a font metric or an appearance change can move.
  private static let floor = 20

  private func render(_ view: some View) -> CGImage? {
    ImageRenderer(content: view).cgImage
  }

  private func expectPixels(
    _ image: CGImage?, _ label: Comment, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    guard let image else {
      Issue.record("\(label) produced no image", sourceLocation: sourceLocation)
      return
    }
    #expect(image.width > Self.floor, label, sourceLocation: sourceLocation)
    #expect(image.height > Self.floor, label, sourceLocation: sourceLocation)
  }

  /// Checkup stays available without any external displays.
  @Test func theHealthPaneRendersWithNoDisplays() {
    let model = TestFixtures.appModel()
    let pane = HealthPane()
      .environment(model)
      .environment(SettingsActions(model: model))
      .environment(\.settingsAccent, SettingsRegistry.descriptor(for: .health).accent)
      .frame(width: SettingsTheme.pageWidth + 64, height: 560)
    expectPixels(render(pane), "HealthPane with no displays")
  }

  /// The Safe Mode note is the one thing telling a safe-mode reader the figures
  /// are stored history and measurement is paused. Compared against
  /// the same pane out of Safe Mode, so a note that stopped drawing fails here.
  @Test func theHealthPaneLeadsWithTheSafeModeNote() {
    func pane(safeMode: Bool) -> some View {
      let model = TestFixtures.appModel(safeMode: safeMode)
      return HealthPane()
        .environment(model)
        .environment(SettingsActions(model: model))
        .environment(\.settingsAccent, SettingsRegistry.descriptor(for: .health).accent)
        .frame(width: SettingsTheme.pageWidth + 64)
    }
    let safe = render(pane(safeMode: true))
    let normal = render(pane(safeMode: false))
    expectPixels(safe, "HealthPane in Safe Mode")
    guard let safe, let normal else { return }
    #expect(safe.height > normal.height, "the Safe Mode note must lead the pane")
  }

  /// Summaries for both externals sit above past checkups.
  @Test func theHealthPaneRendersDisplaySummaries() async {
    let discovery = ScriptedDiscovery([
      (id: 2, key: "health-smoke-a", name: "Health Smoke A"),
      (id: 3, key: "health-smoke-b", name: "Health Smoke B"),
    ])
    let model = TestFixtures.appModel(discovery: discovery)
    await model.refresh()
    #expect(model.displays.count == 2, "the seam must have produced displays to render")

    let populated = render(
      HealthPane()
        .environment(model)
        .environment(SettingsActions(model: model))
        .environment(\.settingsAccent, SettingsRegistry.descriptor(for: .health).accent)
        .frame(width: SettingsTheme.pageWidth + 64))

    // Refreshed through the SAME seam with nothing attached, never an
    // unrefreshed fixture: `refreshBuiltIn` reads the machine, so only a
    // matched pair leaves the two cards as the difference between them.
    let baseline = TestFixtures.appModel(discovery: ScriptedDiscovery([]))
    await baseline.refresh()
    let empty = render(
      HealthPane()
        .environment(baseline)
        .environment(SettingsActions(model: baseline))
        .environment(\.settingsAccent, SettingsRegistry.descriptor(for: .health).accent)
        .frame(width: SettingsTheme.pageWidth + 64))

    expectPixels(populated, "HealthPane with two displays")
    guard let populated, let empty else { return }
    #expect(populated.height > empty.height, "the display summaries must appear above the history")
  }

  /// Enrollment adds dimming controls, exposure cards and access to the heat map.
  ///
  /// Enrollment goes into the process defaults under a key unique to this run
  /// and comes back out in a `defer`: the page builds its own
  /// `DisplayPrefs(persistenceKey:)` over `UserDefaults.standard`, so there is
  /// no suite to inject and a fixed key would leak into another run.
  ///
  /// Height-compared against the un-enrolled page because a fixed frame returns
  /// the frame's height whatever the branch did.
  @Test func theEnrolledOledCareDisplayPageRenders() {
    let key = "care-smoke-enrolled-\(UUID().uuidString)"
    DisplayPrefs(persistenceKey: key).oledCareEnrolled = true
    defer { UserDefaults.standard.removeObject(forKey: "oledCareEnrolled.\(key)") }

    let enrolled = render(carePage(key: key, name: "Care Smoke Enrolled"))
    let unenrolled = render(
      carePage(key: "care-smoke-unenrolled-\(UUID().uuidString)", name: "Care Smoke Plain"))

    expectPixels(enrolled, "enrolled OledCareDisplayPage")
    guard let enrolled, let unenrolled else { return }
    // What this proves is the enrolled BRANCH: Dimming and Heat Map. The exposure
    // cards render only over a measured summary and this fixture has measured
    // nothing, so deleting them would not fail here. Their derivation is covered
    // below; their placement on the page is the interactive pass's to see.
    #expect(
      enrolled.height > unenrolled.height,
      "the Dimming section and Heat Map must be on the enrolled page")
  }

  /// One display's OLED Care page over a fixture display, sized by its content.
  private func carePage(key: String, name: String) -> some View {
    let model = TestFixtures.appModel()
    let state = TestFixtures.displayState(name: name, persistenceKey: key)
    return OledCareDisplayPage(
      state: state,
      displays: [(key: key, name: name)],
      onSwitch: { _ in }
    )
    .environment(model)
    .environment(SettingsActions(model: model))
    .environment(\.settingsAccent, .display(isBuiltIn: false, ordinal: 0))
    .frame(width: SettingsTheme.pageWidth + 64)
  }

  /// An un-enrolled display's OLED Care page: the enrollment toggle, the blank
  /// hero and the pitch. The cards and the dimming controls are all behind
  /// enrollment, so this is the branch a fixture display always lands in.
  @Test func theOledCareDisplayPageRenders() {
    let model = TestFixtures.appModel()
    let state = TestFixtures.displayState(
      name: "Care Smoke", persistenceKey: "care-smoke-page")
    let page = OledCareDisplayPage(
      state: state,
      displays: [(key: "care-smoke-page", name: "Care Smoke")],
      onSwitch: { _ in }
    )
    .environment(model)
    .environment(SettingsActions(model: model))
    .environment(\.settingsAccent, .display(isBuiltIn: false, ordinal: 0))
    .frame(width: SettingsTheme.pageWidth + 64, height: 560)
    expectPixels(render(page), "OledCareDisplayPage")
  }

  /// Both cards over a summary with nothing measured: the hottest area draws
  /// nothing at all (its gate) and display time draws its empty case. Rendered
  /// together, since a card that collapsed the stack shows up only there.
  @Test func theExposureCardsRenderWithNothingMeasured() {
    let summary = PanelHealthSummary.make(
      map: .empty, observation: nil, ownerHours: .empty,
      telemetryEnabled: false, observationEnabled: false)
    let cards = SettingsPageScaffold {
      PanelHottestAreaCard(summary: summary)
      PanelDisplayTimeCard(summary: summary)
    }
    .environment(\.settingsAccent, .display(isBuiltIn: false, ordinal: 0))
    .frame(width: SettingsTheme.pageWidth + 64, height: 320)
    expectPixels(render(cards), "exposure cards with nothing measured")
  }
}
