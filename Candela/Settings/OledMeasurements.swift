import CandelaKit
import CoreGraphics
import SwiftUI

/// The display page already owns the switcher. Its key scopes every reading,
/// preference and Heat Map action here, including before enrollment.
@MainActor
struct OledMeasurements: View {
  let persistenceKey: String
  let summary: PanelHealthSummary?

  @Environment(AppModel.self) private var model
  @Environment(SettingsActions.self) private var actions

  var body: some View {
    let _ = model.prefsRevision
    let prefs = DisplayPrefs(persistenceKey: persistenceKey)
    SettingsCardSection(title: "Measurement") {
      if !prefs.oledCareEnrolled {
        OledInlineNote(Text("Your choices are saved now. Measurement starts when you enroll this display in OLED care."))
          .padding(.vertical, 8)
        SettingsCardDivider()
      }
      MeasurementControls(persistenceKey: persistenceKey)
      SettingsCardDivider()
      HoursToggle(persistenceKey: persistenceKey)
      if prefs.oledCareEnrolled {
        SettingsCardDivider()
        NavigationRow(
          title: "Heat Map",
          value: healthRowPreview,
          action: { actions.openDisplayHealth(persistenceKey) })
      }
    }
    collectedSection(telemetry: prefs.oledTelemetry)
    if prefs.showModelComparison {
      OledModelComparisonSection(persistenceKey: persistenceKey)
    }
  }

  private var healthRowPreview: String? {
    guard let summary, summary.confidence == .measured, let relative = summary.hottestRelative,
      let multiple = PanelHealthCopy.multiple(relative)
    else { return nil }
    return "Hottest area \(multiple) average"
  }

  // MARK: - Collected so far

  @ViewBuilder private func collectedSection(telemetry: Bool) -> some View {
    let tracker = model.oledCare.wearTracker(for: persistenceKey)
    let buckets = tracker.secondsByBucket()
    let hasHistogram = buckets.contains(where: { $0 > 0 })
    if hasHistogram || telemetry {
      SettingsCardSection(title: "Collected so far") {
        if hasHistogram {
          usageHistogram(tracker: tracker, buckets: buckets)
        }
        if hasHistogram, telemetry {
          SettingsCardDivider()
        }
        if telemetry, let summary {
          OledTelemetryTicker(
            sampleCount: summary.sampleCount,
            lastSample: summary.lastSample,
            grantPresent: CGPreflightScreenCaptureAccess())
            .padding(.vertical, 6)
        }
      }
    }
  }

  /// How long this display ran at each brightness, and the share of
  /// MASK-COULD-APPLY time spent in a protective dim.
  ///
  /// The two do NOT share a denominator (ruled 2026-08-18): the bars cover every
  /// state, the percentage only the time the mask could act in. That is what the
  /// caption is for, and why the percentage is not rewritten to match the bars.
  private func usageHistogram(tracker: WearSignalTracker, buckets: [Double]) -> some View {
    let fraction = tracker.wearWeightableFraction
    return VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text("Time at brightness")
          .font(.caption)
          .foregroundStyle(SettingsTheme.faintColor)
        Spacer(minLength: 8)
        if let fraction, fraction > 0 {
          Text(verbatim: "\(Int((fraction * 100).rounded()))% of tracked time in a protective dim")
            .font(.caption)
            .foregroundStyle(SettingsTheme.faintColor)
        }
      }
      OledBrightnessHistogram(secondsByBucket: buckets)
      // Only with the percentage on screen: otherwise there are not two
      // readings to tell apart.
      if let fraction, fraction > 0 {
        Text(verbatim: OledCareCopy.wearFractionScope)
          .font(.caption)
          .foregroundStyle(SettingsTheme.faintColor)
      }
    }
    .padding(.vertical, 6)
  }
}

/// The two data sources behind a display's record, ordered by what they cost:
/// the one that needs a system permission first, then the one that needs none.
@MainActor
private struct MeasurementControls: View {
  let persistenceKey: String

  @Environment(AppModel.self) private var model
  @Environment(SettingsActions.self) private var actions

  private var prefs: DisplayPrefs { DisplayPrefs(persistenceKey: persistenceKey) }
  private var writer: DisplayPrefWriter {
    DisplayPrefWriter(persistenceKey: persistenceKey, actions: actions)
  }

  /// Reads the comparison record because its paired-reading clock is the only
  /// per-sample timestamp the coordinator keeps. A missing grant has its own note.
  ///
  /// The stall window, not the liveness one: this note accuses macOS of taking
  /// the grant. Its copy says "over 10 minutes" and must keep agreeing.
  private var isSamplingStalled: Bool {
    guard prefs.oledCareEnrolled, prefs.oledTelemetry, !model.isSafeMode, CGPreflightScreenCaptureAccess(),
      let last = model.oledCare.modelComparison(for: persistenceKey).lastPair
    else { return false }
    return Date().timeIntervalSince(last) > OledCareCadence.stallWarningSeconds
  }

  var body: some View {
    // This leaf owns the bindings; a parent refresh can skip its unchanged inputs.
    let _ = model.prefsRevision
    // Spec §4's prompt copy, verbatim, so the reason is on screen BEFORE
    // macOS's own dialog, which can only say "record the contents of your
    // screen". The product name is interpolated: the working name is not final.
    SettingRow(caption: SettingsCaption("\(AppInfo.productName) measures how bright each part of the display is, at about the resolution of this grid, once a minute. Nothing is recorded or stored as an image, and nothing leaves this Mac.")) {
      VStack(alignment: .leading, spacing: 8) {
        Toggle("Measure how bright each part of this display is", isOn: Binding(
          get: { prefs.oledTelemetry },
          set: { on in
            // Save the choice before opening Settings: macOS may restart the
            // app when the grant lands. The sampler itself never requests access.
            writer.write(.oledTelemetry) { $0.oledTelemetry = on }
            if on { PermissionGuide.shared.request(.screenRecording) }
          }
        ))
        .themedSwitch()
        .accessibilityLabel("Measure how bright each part of this display is")
        .prefIdentifier(.oledTelemetry, persistenceKey: persistenceKey)
        // What "the resolution of this grid" means, at the size it means it.
        PanelGridMark()
        // The one control here with its own safe-mode note, because it is the
        // one that spends something: switching it ON raises the Screen Recording
        // dialog, so without this a safe-mode session grants a permission to a
        // sampler that cannot run until the next normal launch, with every
        // visible signal saying it worked.
        //
        // Safe Mode WINS over the grant note rather than joining it: both are
        // true, but two reasons for one silence read as a bug.
        if model.isSafeMode {
          OledInlineNote(Text("Safe Mode is on for this session, so nothing is being measured whatever this is set to, and Screen Recording is not needed until the next normal launch."))
        } else if prefs.oledTelemetry, !CGPreflightScreenCaptureAccess() {
          OledInlineNote(Text(verbatim: ScreenRecordingCopy.message(.measurement)))
          PermissionSettingsButton()
        } else if isSamplingStalled {
          OledInlineNote(Text(verbatim: ScreenRecordingCopy.message(.stalled)))
          PermissionSettingsButton()
        }
      }
    }

    SettingsCardDivider()

    // The battery clause is stated ONCE, on the last row of the group:
    // `OledCareCoordinator.samplingQualifies` gates BOTH toggles on the same
    // signal, so below the threshold both counters freeze. The number mirrors
    // `OledCareSignalSources.lowBatteryPercent` (20, at or below, on battery
    // only); "on low battery" would not say whether a frozen counter is the
    // gate or a bug.
    SettingRow("Uses app names and window positions to label the heat map. It needs no permission and never reads window titles or contents. Both measurements pause on battery at 20% charge or less.") {
      Toggle("Note which apps are on this display", isOn: Binding(
        get: { prefs.oledWindowObservation },
        set: { on in writer.write(.oledWindowObservation) { $0.oledWindowObservation = on } }
      ))
      .themedSwitch()
      .accessibilityLabel("Note which apps are on this display")
      .prefIdentifier(.oledWindowObservation, persistenceKey: persistenceKey)
    }
  }
}

/// "Hours of use", never "panel hours", in every visible string.
///
/// The caption's second sentence is the honest limit of the number: macOS
/// reports a DPMS-blanked panel as awake at full resolution, so soft standby is
/// indistinguishable from a lit panel. Whether a monitor's own power button
/// reaches soft standby or deasserts hot-plug detect (a real departure, handled
/// correctly) is untested per monitor. Display sleep, system sleep and mirroring
/// are all handled correctly, so don't let the caption imply otherwise.
@MainActor
private struct HoursToggle: View {
  let persistenceKey: String

  @Environment(AppModel.self) private var model
  @Environment(SettingsActions.self) private var actions

  private var prefs: DisplayPrefs { DisplayPrefs(persistenceKey: persistenceKey) }
  private var writer: DisplayPrefWriter {
    DisplayPrefWriter(persistenceKey: persistenceKey, actions: actions)
  }

  var body: some View {
    let _ = model.prefsRevision
    SettingRow("Counted while the display is awake and not mirrored, and kept per display even when it is unplugged. A display switched off at the monitor itself can still be counted, because macOS reports a blanked display as awake.") {
      Toggle("Count hours of use", isOn: Binding(
        get: { prefs.oledHoursTracking },
        set: { on in writer.write(.oledHoursTracking) { $0.oledHoursTracking = on } }
      ))
      .themedSwitch()
      .accessibilityLabel("Count hours of use")
      .prefIdentifier(.oledHoursTracking, persistenceKey: persistenceKey)
    }
  }
}
