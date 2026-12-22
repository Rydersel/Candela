import AppKit
import CandelaKit
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

/// Health keeps the diagnostic entry point and saved records together.
@MainActor
struct HealthPane: View {
  @Environment(AppModel.self) private var model
  @Environment(SettingsActions.self) private var actions
  var directory: URL = CheckupStore.defaultDirectory()

  var body: some View {
    let _ = model.prefsRevision
    SettingsPageScaffold(reading: { proxy in
      HStack(alignment: .top, spacing: 12) {
        SettingsPageHeader(title: "Health", subtitle: CheckupPaneCopy.subtitle)
        Button(CheckupPaneCopy.run, systemImage: "checkmark.seal") { actions.openCheckup() }
          .buttonStyle(SettingsPrimaryButtonStyle())
          .fixedSize()
          .accessibilityLabel(Text(verbatim: CheckupPaneCopy.run))
          .help(CheckupPaneCopy.runNote)
      }
      .id("health.top")
      .onChange(of: actions.checkupRevealID) { _, _ in
        proxy.scrollTo("health.top", anchor: .top)
      }
      if model.isSafeMode {
        SettingsNotice {
          Text(verbatim: SafeModeCopy.careSessionNotice)
          SettingsCaption("The figures below were recorded before this session.")
        }
      }
      if !model.displays.isEmpty {
        SettingsCardSection(title: "Displays") {
          ForEach(model.displays, id: \.display.persistenceKey) { state in
            if state.id != model.displays.first?.id { SettingsCardDivider() }
            HealthDisplayCard(state: state)
          }
        }
      }
      CheckupPane(directory: directory)
    })
  }
}

// MARK: - One display's card

/// A display's record at a glance, with an explicit button to the Heat Map:
/// the destination is a separate window, which a whole-card tap does not
/// promise. A display with no record names the enrollment coupling rather than
/// hiding it; decoupling measurement from enrollment is filed as its own work.
@MainActor
private struct HealthDisplayCard: View {
  let state: AppModel.DisplayState

  @State private var justCopied = false
  /// Cancelled and replaced on every copy, so a second click restarts the two
  /// seconds instead of inheriting the first click's timer.
  @State private var confirmationTask: Task<Void, Never>?
  @State private var saveError: String?

  @Environment(AppModel.self) private var model
  @Environment(SettingsActions.self) private var actions
  @Environment(\.oledCarePath) private var oledCarePath
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var persistenceKey: String { state.display.persistenceKey }
  private var prefs: DisplayPrefs { DisplayPrefs(persistenceKey: persistenceKey) }

  private var name: String {
    DisplayOrdering.title(friendlyName: prefs.friendlyName, hardwareName: state.display.name)
  }

  var body: some View {
    let summary = model.oledCare.healthSummary(for: persistenceKey)
    let recording = prefs.oledCareEnrolled
    HStack(alignment: .center, spacing: 14) {
      PanelExposureMiniSurface(
        cells: summary.cells,
        displayID: state.display.id,
        showsMap: recording && summary.confidence == .measured)
      VStack(alignment: .leading, spacing: 3) {
        Text(verbatim: name)
          .font(.system(size: 15, weight: .semibold, design: .rounded))
          .foregroundStyle(SettingsTheme.titleColor)
          .lineLimit(1)
          .truncationMode(.middle)
        Text(verbatim: statusLine(summary: summary, recording: recording))
          .font(.callout)
          .foregroundStyle(SettingsTheme.bodyColor)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 12)
      if recording {
        Button("Open Heat Map") { actions.openDisplayHealth(persistenceKey) }
          .buttonStyle(SettingsSecondaryButtonStyle())
          // Otherwise every card speaks the same label, naming the button
          // but not the display.
          .accessibilityLabel(Text(verbatim: "Open Heat Map for \(name)"))
      } else {
        Button("Open OLED Care") {
          // A reveal clears the destination's stack. Seed this display
          // immediately afterwards so the user doesn't have to pick it twice.
          actions.reveal(.pane(.oledCare))
          oledCarePath.wrappedValue = [.display(persistenceKey)]
        }
          .buttonStyle(SettingsSecondaryButtonStyle())
          .accessibilityLabel(Text(verbatim: "Open OLED Care for \(name)"))
      }
      // A display can have checkup records even without OLED enrollment.
      Menu {
        Button(ProvenanceCopy.export) { exportProvenance() }
        Button(ProvenanceCopy.copySummary) { copySummary() }
      } label: {
        Label("Display records for \(name)", systemImage: justCopied ? "checkmark" : "ellipsis")
          .labelStyle(.iconOnly)
          .frame(width: 22, height: 24)
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .accessibilityLabel(Text(verbatim: justCopied ? "Copied provenance summary for \(name)" : "Display records for \(name)"))
      .help(ProvenanceCopy.note)
    }
    .padding(.vertical, SettingsTheme.rowVerticalPadding)
    .alert(
      ProvenanceCopy.exportFailed,
      isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
    ) {
      Button(ProvenanceCopy.acknowledge) { saveError = nil }
    } message: {
      Text(verbatim: saveError ?? "")
    }
  }

  /// The kit's own encoder, so two exports of one record are byte-identical and
  /// the verifier answers the same on both.
  private func exportProvenance() {
    let record = ProvenanceExporter.record(for: state, model: model)
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = ProvenanceEnvelope.exportFileName(for: record)
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try ProvenanceEnvelope.encoded(try ProvenanceEnvelope(record: record)).write(to: url, options: .atomic)
    } catch {
      // A save that did not happen has to say so; silence looks like a file.
      saveError = error.localizedDescription
    }
  }

  private func copySummary() {
    let record = ProvenanceExporter.record(for: state, model: model)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(ProvenanceSummaryText.render(record), forType: .string)
    withAnimation(Motion.notice(reduceMotion: reduceMotion)) { justCopied = true }
    confirmationTask?.cancel()
    confirmationTask = Task {
      try? await Task.sleep(for: .seconds(2))
      guard !Task.isCancelled else { return }
      withAnimation(Motion.notice(reduceMotion: reduceMotion)) { justCopied = false }
    }
  }

  /// Shares `OledCareCardCopy` with the OLED Care overview, so the two surfaces
  /// cannot report one display's readings differently. The dim state the
  /// overview prepends is left off: this pane is about what was recorded.
  private func statusLine(summary: PanelHealthSummary, recording: Bool) -> String {
    guard recording else {
      return "Measurement is off. Set it up in OLED Care."
    }
    return OledCareCardCopy.measurementLine(
      hours: PanelHealthCopy.hours(model.oledCare.hoursTracker(for: persistenceKey).totalHours),
      summary: summary,
      safeMode: model.isSafeMode,
      grantPresent: CGPreflightScreenCaptureAccess())
  }
}
