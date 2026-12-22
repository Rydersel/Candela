import SwiftUI

/// Keep all window presentation and asynchronous work outside NSMenu tracking.
/// The normal close refresh can rebind display writers, so wait for it before
/// capturing or applying display settings.
@MainActor
func afterProfileMenuTracking(_ action: @escaping @MainActor () -> Void) {
  PanelMenu.endTracking()
  Task { @MainActor in
    await PanelMenu.closeRefresh?.value
    action()
  }
}

struct ProfileEntry: View {
  let visible: Bool
  let open: () -> Void
  @Environment(AppModel.self) private var model

  var body: some View {
    let empty = model.profiles.profiles.isEmpty
    let value = empty ? "Save current…" : (visible ? model.profiles.match(in: model)?.name : nil) ?? "Custom"
    ProfileButton(title: "Profiles", symbol: "square.3.layers.3d", value: value, height: 30) {
      if empty { afterProfileMenuTracking { ProfileWindows.capture(model) } }
      else { open() }
    }
    .padding(.vertical, 4)
    .accessibilityValue(value)
    ProfileNotice(model: model, inPanel: true)
      .padding(.horizontal, 14)
  }
}

struct ProfileNotice: View {
  let model: AppModel
  var inPanel = false

  var body: some View {
    let operation = model.profileApply
    if operation.message != nil || operation.canUndo {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        if let message = operation.message {
          Text(message)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        if operation.canUndo {
          Button("Undo") {
            if inPanel { afterProfileMenuTracking { ProfileWindows.undo(model) } }
            else { ProfileWindows.undo(model) }
          }
          .disabled(operation.busy)
        }
        if operation.message != nil {
          Button("Dismiss", systemImage: "xmark") {
            if inPanel { PanelMenu.prepareForDisclosureChange() }
            operation.dismissMessage()
            if inPanel { PanelMenu.refitAfterDisclosureChange() }
          }
          .labelStyle(.iconOnly)
        }
      }
      .font(.system(size: 11))
      .buttonStyle(.link)
      .padding(.bottom, 8)
    }
  }
}

struct ProfileList: View {
  let maximumHeight: CGFloat?
  let visible: Bool
  let back: () -> Void
  @Environment(AppModel.self) private var model
  @State private var hoveringBack = false

  static func summary(_ profile: DisplayProfile, current: Bool) -> String {
    if current { return "Matches current settings" }
    let count = profile.displayCount
    let displays = count == 1 ? "1 display" : "\(count) displays"
    if profile.brightnessOnly { return "Brightness · \(displays)" }
    if profile.targets.count == 1, let target = profile.targets.first {
      let title = target.control == .mode ? "Mode preview" : target.control.title
      return "\(title) · \(displays)"
    }
    let summary = "\(profile.targets.count) settings · \(displays)"
    return profile.includesModes ? "\(summary) · Mode preview" : summary
  }

  var body: some View {
    let match = visible ? model.profiles.match(in: model)?.id : nil
    PanelLayout(maximumHeight: maximumHeight) {
      ZStack {
        Text("Profiles").font(.system(size: 13, weight: .semibold))
        HStack {
          Button(action: back) {
            Image(systemName: "chevron.left")
              .font(.system(size: 11, weight: .medium))
              .frame(width: 30, height: 30)
          }
          .buttonStyle(PanelRowButtonStyle(isHovering: hoveringBack))
          .onHover { hoveringBack = $0 }
          .accessibilityLabel("Back")
          .keyboardShortcut(.cancelAction)
          .padding(4)
          Spacer()
        }
      }
      Divider()
      ScrollView {
        VStack(spacing: 0) {
          ForEach(model.profiles.profiles) { profile in
            let checked = match == profile.id
            let summary = Self.summary(profile, current: checked)
            ProfileButton(title: profile.name, symbol: checked ? "checkmark" : nil,
                          summary: summary, height: 50) {
              afterProfileMenuTracking { ProfileWindows.apply(profile, in: model) }
            }
            .accessibilityLabel(Text(verbatim: "Apply \(profile.name)"))
            .accessibilityValue(Text(verbatim: summary + ", " + profile.summary))
            .disabled(model.profileApply.busy)
          }
        }
        .padding(.vertical, 6)
        .background(OverlayScrollers())
      }
      .layoutValue(key: PanelDisplayViewport.self, value: true)
      .scrollBounceBehavior(.basedOnSize)
      Divider()
      VStack(spacing: 0) {
        ProfileButton(title: "Save Current Settings…", symbol: "plus", height: 33) {
          afterProfileMenuTracking { ProfileWindows.capture(model) }
        }
        ProfileButton(title: "Manage Profiles…", symbol: "slider.horizontal.3", height: 33) {
          SettingsOpener.open(at: .pane(.profiles))
        }
      }
      .padding(.vertical, 5)
    }
    .onExitCommand(perform: back)
  }
}

private struct ProfileButton: View {
  let title: String
  let symbol: String?
  var value: String?
  var summary: String?
  let height: CGFloat
  let action: () -> Void
  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Group {
          if let symbol {
            Image(systemName: symbol)
              .foregroundStyle(summary == nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
          } else { Color.clear }
        }
        .frame(width: 14, height: 14)
        VStack(alignment: .leading, spacing: 3) {
          Text(verbatim: title).fontWeight(summary == nil ? .regular : .semibold)
          if let summary {
            Text(summary).font(.system(size: 11)).foregroundStyle(.secondary)
          }
        }
        .layoutPriority(1)
        Spacer(minLength: 0)
        if let value {
          Text(verbatim: value).foregroundStyle(.secondary)
          Image(systemName: "chevron.right").font(.system(size: 10))
        }
      }
      .font(.system(size: value == nil ? 13 : 12))
      .lineLimit(1)
      .padding(.horizontal, 8)
      .frame(height: height)
      .contentShape(Rectangle())
    }
    .buttonStyle(PanelRowButtonStyle(isHovering: hovering, cornerRadius: 9))
    .onKeyPress(.return) { action(); return .handled }
    .onHover { hovering = $0 }
    .onDisappear { hovering = false }
    .padding(.horizontal, 6)
    .accessibilityLabel(Text(verbatim: title))
  }
}
