import SwiftUI

struct ProfilesPage: View {
  @Environment(AppModel.self) private var model
  @Environment(\.profilePath) private var path
  @State private var deleting: DisplayProfile?
  @State private var failure: String?

  var body: some View {
    // One snapshot for both the artwork and the saved list. Only Apply
    // needs a fresh hardware check, including for a row marked Current.
    let sources = model.profiles.sources(in: model, forCapture: false, including: model.profiles.savedControls)
    let current = model.profiles.match(in: model, sources: sources)?.id
    let available = Dictionary(uniqueKeysWithValues: sources.map { ($0.key, $0) })
    SettingsPageScaffold {
      HStack(alignment: .top) {
        SettingsPageHeader(title: "Profiles", subtitle: "Switch settings for one or more displays.")
        Button("Save Current Settings…", systemImage: "plus") {
          path.wrappedValue.append(.save)
        }
        .buttonStyle(SettingsPrimaryButtonStyle())
        .fixedSize()
        .disabled(model.profileApply.busy || sources.isEmpty)
      }

      VStack(alignment: .leading, spacing: 5) {
        SettingsSectionTitle(text: "Current brightness")
        ProfileDisplays(model: model, sources: sources)
      }
      ProfileNotice(model: model)
      SettingsCardSection(title: "Saved profiles") {
        if model.profiles.profiles.isEmpty {
          Text("No saved profiles yet. Set up your displays, then choose which settings to save here.")
            .font(.callout)
            .foregroundStyle(SettingsTheme.bodyColor)
            .padding(.vertical, SettingsTheme.rowVerticalPadding)
        }
        ForEach(model.profiles.profiles) { profile in
          if profile.id != model.profiles.profiles.first?.id { SettingsCardDivider() }
          // Capture the action shown here. A display can reconnect before
          // the fresh preflight, but Review must still wait for approval.
          let needsReview = profile.id != current && profile.targets.contains { target in
            guard let source = available[target.key] else { return true }
            let reading = source.reading(target.control)
            if reading.reason != nil { return true }
            guard let saved = target.mode else { return false }
            if let current = reading.mode, ProfileMode.matches(saved, current) { return false }
            return ProfileMode.resolve(saved, in: reading.offered) == nil
          }
          SavedProfileRow(
            profile: profile, current: profile.id == current, needsReview: needsReview,
            apply: { ProfileWindows.apply(profile, in: model, reviewRequested: needsReview) },
            edit: { path.wrappedValue.append(.edit(profile.id)) },
            delete: { deleting = profile })
            .disabled(model.profileApply.busy)
        }
      }
      if let failure { Text(failure).foregroundStyle(SettingsTheme.dangerTint) }
    }
    .task(id: sources.map(\.key)) {
      if model.profiles.savedControls.contains(.mode) { model.profiles.prepareModes(in: model) }
    }
    .alert("Delete “\(deleting?.name ?? "")”?",
           isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
           presenting: deleting) { profile in
      Button("Delete", role: .destructive) {
        do { try model.profiles.delete(id: profile.id); failure = nil }
        catch { failure = error.localizedDescription }
      }
      Button("Cancel", role: .cancel) {}
    } message: { _ in Text("Your current display settings will stay the same.") }
  }
}

private struct SavedProfileRow: View {
  let profile: DisplayProfile
  @Environment(AppModel.self) private var model
  let current: Bool
  let needsReview: Bool
  let apply: () -> Void
  let edit: () -> Void
  let delete: () -> Void
  @Environment(\.settingsAccent) private var lighting

  private var symbol: String {
    guard profile.brightnessOnly else { return "slider.horizontal.3" }
    let average = profile.targets.reduce(0) { $0 + $1.level } / max(1, profile.targets.count)
    return average < 40 ? "moon" : average < 70 ? "sunset" : "sun.max"
  }

  var body: some View {
    let summary = profile.summary
    HStack(spacing: 12) {
      Image(systemName: symbol)
        .font(.system(size: 17))
        .frame(width: 24)
        .foregroundStyle(current ? lighting.accent : SettingsTheme.bodyColor)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: profile.name)
          .fontWeight(.semibold)
          .foregroundStyle(SettingsTheme.titleColor)
        Text(verbatim: summary)
          .font(.callout)
          .foregroundStyle(SettingsTheme.bodyColor)
          .fixedSize(horizontal: false, vertical: true)
        if model.profiles.shortcuts.unavailable(profile.id) {
          Text("Shortcut unavailable. Choose a different key combination.")
            .font(.callout)
            .foregroundStyle(SettingsTheme.dangerTint)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: 0)
      if let shortcut = model.profiles.shortcuts.assignments[profile.id] {
        Button(action: edit) {
          Text(verbatim: shortcut.description)
            .font(.callout.monospacedDigit())
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Edit shortcut for \(profile.name)")
        .accessibilityValue(shortcut.description)
        .help("Edit keyboard shortcut")
      }
      if current {
        Button("Current", systemImage: "checkmark", action: apply)
          .buttonStyle(.plain)
          .font(.callout.weight(.medium))
          .foregroundStyle(lighting.accent)
          .accessibilityLabel("Apply \(profile.name)")
          .accessibilityValue("Matches current settings")
          .help("Reapply \(profile.name)")
      } else {
        Button(needsReview ? "Review…" : "Apply", action: apply)
          .buttonStyle(SettingsSecondaryButtonStyle())
          .accessibilityLabel(Text(verbatim: (needsReview ? "Review " : "Apply ") + profile.name))
          .fixedSize()
      }
      Menu {
        Button("Edit Name and Shortcut…", action: edit)
        Button("Delete…", role: .destructive, action: delete)
      } label: {
        Label("More options for \(profile.name)", systemImage: "ellipsis")
          .labelStyle(.iconOnly)
          .frame(width: 22, height: 24)
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .accessibilityLabel("More options for \(profile.name)")
    }
    .padding(.vertical, 9)
  }
}

struct ProfileSettingsEditor: View {
  let profileID: UUID?
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let profile = model.profiles.profiles.first { $0.id == profileID }
    SettingsPageScaffold {
      SubPageHeader(title: profileID == nil ? "Save Profile" : "Edit Profile",
                    currentKey: "", displays: [], onSwitch: { _ in })
      if profileID == nil || profile != nil {
        ProfileEditor(model: model, profile: profile, inSettings: true) { dismiss() }
      } else {
        Text("This profile is no longer available.")
      }
    }
  }
}
