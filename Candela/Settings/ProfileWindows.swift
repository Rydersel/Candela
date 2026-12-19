import AppKit
import KeyboardShortcuts
import SwiftUI

/// The same non-restorable windows serve Settings and the status menu.
/// Review suspends the operation without running a modal event loop.
@MainActor final class ProfileWindows: NSObject, NSWindowDelegate {
  private static let shared = ProfileWindows()
  private enum Kind: Hashable { case editor, review, report }
  private var windows: [Kind: NSWindow] = [:]
  private var decision: CheckedContinuation<Bool, Never>?

  static func reset() {
    for window in Array(shared.windows.values) { window.close() }
  }

  static func capture(_ model: AppModel) {
    shared.show(.editor, title: "Save Current Settings") { close in
      ProfileEditor(model: model, profile: nil, close: close)
    }
  }

  static func apply(_ profile: DisplayProfile, in model: AppModel, reviewRequested: Bool = false) {
    perform(in: model) {
      guard model.profiles.profiles.contains(profile) else { throw ProfileLibrary.missing }
      return try await model.profileApply.apply(
        profile, in: model, automation: false, reviewRequested: reviewRequested
      ) { plan in
        await withCheckedContinuation { continuation in
          shared.decision = continuation
          shared.show(.review, title: "Review Profile") { close in
            ProfileReview(name: profile.name, plan: plan, cancel: close) {
              shared.finishReview(true)
              close()
            }
          }
        }
      }
    }
  }

  static func undo(_ model: AppModel) {
    perform(in: model) { try await model.profileApply.undo(in: model) }
  }

  private static func perform(in model: AppModel, operation: @escaping @MainActor () async throws -> ProfileResult) {
    Task {
      do {
        let result = try await operation()
        model.hdrFeedback.show(result.message, on: nil)
        if !result.success {
          shared.windows[.report]?.close()
          shared.show(.report, title: "Profile Results") { close in
            VStack(alignment: .leading, spacing: 12) {
              Text(result.message).font(.headline)
              ProfileRows {
                ForEach(result.rows, id: \.target.id) { row in
                  ProfileDetail(name: row.target.label,
                                value: row.state.replacingOccurrences(of: "_", with: " ").capitalized,
                                detail: row.detail)
                }
              }
              HStack {
                Spacer()
                Button("Done", action: close).buttonStyle(SettingsPrimaryButtonStyle()).keyboardShortcut(.defaultAction)
              }
            }
            .onExitCommand(perform: close)
          }
        }
      } catch is CancellationError {
        return
      } catch {
        model.hdrFeedback.show(error.localizedDescription, on: nil)
      }
    }
  }

  private func show<Content: View>(_ kind: Kind, title: String,
                                   @ViewBuilder content: (@escaping () -> Void) -> Content) {
    NSApp.activate(ignoringOtherApps: true)
    if let existing = windows[kind] {
      existing.makeKeyAndOrderFront(nil)
      return
    }
    let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = title
    window.titlebarAppearsTransparent = true
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = NSColor(SettingsTheme.noticeFill)
    window.isRestorable = false
    window.isReleasedWhenClosed = false
    window.delegate = self
    let host = NSHostingView(rootView: content { [weak window] in window?.close() }
      .environment(\.settingsAccent, SettingsRegistry.descriptor(for: .profiles).accent)
      .preferredColorScheme(.dark)
      .padding(16)
      .frame(width: kind == .editor ? 550 : 420)
      .fixedSize(horizontal: false, vertical: true)
      .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak window] height in
        // Keep the disclosure under the pointer when the options open.
        guard let window, window.isVisible, height > 0 else { return }
        var frame = window.frame
        let delta = ceil(height) - window.contentRect(forFrameRect: frame).height
        guard abs(delta) >= 1 else { return }
        frame.origin.y -= delta
        frame.size.height += delta
        if let screen = window.screen { frame = window.constrainFrameRect(frame, to: screen) }
        window.setFrame(frame, display: true)
      })
    host.sizingOptions = [.intrinsicContentSize]
    let size = host.fittingSize
    window.contentView = host
    window.setContentSize(size)
    windows[kind] = window
    window.center()
    window.makeKeyAndOrderFront(nil)
  }

  private func finishReview(_ confirmed: Bool) {
    decision?.resume(returning: confirmed)
    decision = nil
  }

  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? NSWindow,
          let kind = windows.first(where: { $0.value === window })?.key else { return }
    windows[kind] = nil
    if kind == .review { finishReview(false) }
  }
}

/// A display can leave while either editor is open. Retain its identity and
/// choices until the user removes it, but always save fresh readings.
struct ProfileDraft {
  var keys: Set<String>
  var choices: [String: Set<ProfileControl>] = [:]
  private(set) var names: [String: String] = [:]

  init(_ sources: [ProfileSource]) {
    keys = Set(sources.filter { $0.visible && $0.reading(.brightness).available }.map(\.key))
    remember(sources)
  }

  mutating func remember(_ sources: [ProfileSource]) {
    for (index, source) in sources.enumerated() {
      // Match the numbered labels in the display picker.
      let duplicate = sources.contains { $0.key != source.key && $0.name == source.name }
      names[source.key] = duplicate ? "\(source.name) (\(index + 1))" : source.name
    }
  }

  func disconnected(from sources: [ProfileSource]) -> [String] {
    keys.subtracting(sources.map(\.key)).sorted()
  }

  // Include disconnected keys so even a stale Save action fails closed.
  var selections: [String: Set<ProfileControl>] {
    Dictionary(uniqueKeysWithValues: keys.map { ($0, choices[$0] ?? [.brightness]) })
  }
}

struct ProfileEditor: View {
  let model: AppModel
  let profile: DisplayProfile?
  let close: () -> Void
  @State private var name: String
  @State private var shortcut: KeyboardShortcuts.Shortcut?
  @State private var draft: ProfileDraft
  @State private var expanded = false
  @State private var reading = false
  @State private var readNotice: String?
  let inSettings: Bool
  @State private var failure: String?
  @FocusState private var focused: Bool

  init(model: AppModel, profile: DisplayProfile?, inSettings: Bool = false, close: @escaping () -> Void) {
    self.model = model
    self.profile = profile
    self.inSettings = inSettings
    self.close = close
    _shortcut = State(initialValue: profile.flatMap { model.profiles.shortcuts.assignments[$0.id] })
    _name = State(initialValue: profile?.name ?? "")
    let sources = profile == nil ? model.profiles.sources(in: model) : []
    _draft = State(initialValue: ProfileDraft(sources))
  }

  private func validate(_ chord: KeyboardShortcuts.Shortcut) -> KeyboardShortcuts.ValidationResult {
    ShortcutAssignments.validate(chord, for: profile.map { .profile($0.id) }, profiles: model.profiles.profiles)
  }

  var body: some View {
    let sources = profile == nil ? model.profiles.sources(in: model, including: Set(ProfileControl.allCases)) : []
    let missing = draft.disconnected(from: sources)
    let selections = draft.selections
    let unavailable = sources.contains { source in
      selections[source.key]?.contains { !source.reading($0).available } == true
    }
    let incomplete = sources.contains { selections[$0.key]?.isEmpty == true }
    let nameError = model.profiles.nameError(name, excluding: profile?.id)
    VStack(alignment: .leading, spacing: inSettings ? 15 : 12) {
      if profile == nil {
        Text("Brightness is included by default. Saving won’t change your displays.")
          .font(.callout)
          .foregroundStyle(SettingsTheme.bodyColor)
      }
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 5) {
          SettingsSectionTitle(text: "Profile name")
          TextField("Profile name", text: $name, prompt: Text("Evening"))
            .labelsHidden()
            .accessibilityLabel("Profile name")
            .controlSize(.large)
            .focused($focused)
        }
        VStack(alignment: .leading, spacing: 5) {
          SettingsSectionTitle(text: "Shortcut")
          KeyboardShortcuts.Recorder(shortcut: $shortcut)
            .shortcutValidation(validate)
            .accessibilityLabel("Keyboard shortcut for this profile")
            .help("Optional. Apply this profile from any app.")
            .controlSize(.large)
        }
        .fixedSize()
      }
      if let profile {
        Text(verbatim: profile.summary)
          .font(.callout)
          .foregroundStyle(SettingsTheme.bodyColor)
      }
      if shortcut != nil, profile?.includesModes ?? selections.values.contains(where: { $0.contains(.mode) }) {
        Text("Resolution changes still need confirmation on this Mac.")
          .font(.callout)
          .foregroundStyle(SettingsTheme.bodyColor)
      }
      if profile == nil && (!sources.isEmpty || !missing.isEmpty) {
        displayPicker(sources, missing: missing, selections: selections.filter { !missing.contains($0.key) })
      }
      if let error = failure ?? (name.isEmpty ? nil : nameError) {
        Text(error).foregroundStyle(SettingsTheme.dangerTint)
      } else if profile == nil && draft.keys.isEmpty {
        Text(sources.isEmpty ? "No controllable displays are connected." : "Select at least one available display.")
          .foregroundStyle(SettingsTheme.bodyColor)
      } else if unavailable {
        Text("A selected setting is unavailable. Deselect it or remove that display.")
          .foregroundStyle(SettingsTheme.bodyColor)
      } else if incomplete {
        Text("Choose at least one available setting for each selected display.")
          .foregroundStyle(SettingsTheme.bodyColor)
      }
      HStack {
        if profile == nil && !draft.keys.isEmpty {
          Text(draft.keys.count == 1 ? "1 display selected" : "\(draft.keys.count) displays selected")
            .font(.callout)
            .foregroundStyle(SettingsTheme.bodyColor)
        }
        Spacer()
        Button("Cancel", action: close)
          .buttonStyle(SettingsSecondaryButtonStyle())
          .keyboardShortcut(.cancelAction)
        Button(profile == nil ? "Save Profile" : "Save Changes") {
          do {
            // Another editor may have committed this chord since recording.
            if let shortcut, case let .disallow(reason) = validate(shortcut) {
              failure = reason
              return
            }
            let id: UUID
            if let profile {
              try model.profiles.rename(id: profile.id, to: name)
              id = profile.id
            } else {
              id = try model.profiles.save(name: name, selections: selections, in: model).id
            }
            model.profiles.shortcuts.assign(shortcut, to: id, in: model)
            close()
          } catch { failure = error.localizedDescription }
        }
        .buttonStyle(SettingsPrimaryButtonStyle())
        .keyboardShortcut(.defaultAction)
        .disabled(model.isSafeMode || model.isResetting || nameError != nil || (profile == nil && draft.keys.isEmpty)
                  || !missing.isEmpty || unavailable || incomplete || reading || model.profileApply.busy)
      }
    }
    .onAppear { focused = true }
    .onChange(of: sources.map { [$0.key, $0.name] }) {
      draft.remember(sources)
      readNotice = nil
      failure = nil
    }
    .task(id: sources.map(\.key)) {
      if profile == nil { model.profiles.prepareModes(in: model) }
    }
    .task(id: reading) {
      guard reading else { return }
      defer { reading = false }
      do {
        let failed = try await model.profiles.readLevels(for: draft.keys, in: model)
        readNotice = failed == 0 ? nil : "Some levels couldn’t be read. Check the monitor’s controls."
      } catch { readNotice = error.localizedDescription }
    }
    .onChange(of: name) { failure = nil }
    .onChange(of: shortcut) { failure = nil }
    .onChange(of: draft.choices) { failure = nil }
    .onChange(of: draft.keys) { previous, current in
      failure = nil
      readNotice = nil
      for source in sources where current.contains(source.key) && !previous.contains(source.key) {
        // A display that only supports other controls needs an explicit choice.
        if !source.reading(.brightness).available && draft.choices[source.key] == nil {
          draft.choices[source.key] = []
        }
        if draft.choices[source.key]?.isEmpty == true { expanded = true }
      }
    }
    .onChange(of: model.profiles.profiles) {
      if let profile, !model.profiles.profiles.contains(where: { $0.id == profile.id }) { close() }
    }
  }

  private func disconnectedDisplays(_ missing: [String]) -> some View {
    SettingsCard {
      VStack(spacing: 6) {
        ForEach(missing, id: \.self) { key in
          let title = draft.names[key] ?? "Display"
          HStack {
            Text(title).lineLimit(1).truncationMode(.middle)
            Text("Disconnected").font(.callout).foregroundStyle(SettingsTheme.bodyColor)
            Spacer(minLength: 4)
            Button("Remove from profile") { draft.keys.remove(key) }
              .buttonStyle(SettingsSecondaryButtonStyle())
              .accessibilityLabel("Remove \(title) from this profile")
          }
        }
        Text("Reconnect to keep your selections.")
          .font(.caption)
          .foregroundStyle(SettingsTheme.bodyColor)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }

  private func displayPicker(_ sources: [ProfileSource], missing: [String],
                             selections: [String: Set<ProfileControl>]) -> some View {
    let controls = ProfileControl.allCases.filter { control in
      control == .brightness || sources.contains { $0.reading(control).available || $0.reading(control).canRead }
        || selections.values.contains { $0.contains(control) }
    }
    return VStack(alignment: .leading, spacing: 5) {
      HStack {
        SettingsSectionTitle(text: "Include displays")
        Spacer()
        if expanded && sources.contains(where: { source in
          draft.keys.contains(source.key) && source.values.values.contains(where: \.canRead)
        }) {
          Button(reading ? "Reading…" : "Read levels", systemImage: "arrow.clockwise") {
            readNotice = nil
            reading = true
          }
          .buttonStyle(.plain)
          .font(.callout.weight(.medium))
          .help("Read contrast and volume from the selected displays without changing their settings.")
          .disabled(reading || model.profileApply.busy)
          Divider().frame(height: 12)
        }
        if !sources.isEmpty && (controls.count > 1 || expanded || selections.values.contains(where: \.isEmpty)) {
          Button(expanded ? "Hide options" : "Customize what’s saved",
                 systemImage: expanded ? "chevron.down" : "chevron.right") {
            expanded.toggle()
          }
          .buttonStyle(.plain)
          .font(.callout.weight(.medium))
          .foregroundStyle(SettingsTheme.titleColor)
        }
      }
      let picker = VStack(spacing: 6) {
        if !missing.isEmpty {
          disconnectedDisplays(missing)
        }
        if !sources.isEmpty {
          ProfileDisplays(model: model, sources: sources, selection: $draft.keys,
                          choices: $draft.choices, controls: controls, expanded: expanded)
        }
      }
      if inSettings || sources.count + missing.count <= 3 {
        picker
      } else {
        ScrollView { picker }.frame(height: 335)
      }
      if expanded, let readNotice {
        Text(readNotice).font(.caption).foregroundStyle(SettingsTheme.bodyColor)
      }
      if selections.values.contains(where: { $0.contains(.mode) }) {
        Text("When you apply this profile, confirm each resolution or refresh rate change on this Mac.")
          .font(.caption)
          .foregroundStyle(SettingsTheme.bodyColor)
          .fixedSize(horizontal: false, vertical: true)
      }
      if expanded && controls.contains(.hdr) {
        Text("Save HDR on its own for each display. Switching HDR can affect other controls.")
          .font(.caption)
          .foregroundStyle(SettingsTheme.bodyColor)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

struct ProfileReview: View {
  let name: String
  let plan: ProfilePlan
  let cancel: () -> Void
  let apply: () -> Void

  var body: some View {
    let changes = plan.rows.filter { $0.reason == nil && !$0.unchanged }
    let count = Set(changes.map(\.target.key)).count
    let matches = plan.blocker == nil && !plan.rows.isEmpty &&
      plan.rows.allSatisfy { $0.reason == nil && $0.unchanged }
    VStack(alignment: .leading, spacing: 12) {
      Text(matches ? name : "Apply \(name)?").font(.title2.weight(.semibold))
      if let blocker = plan.blocker {
        Text(blocker)
      } else if matches {
        Text("Your displays already match this profile.")
      } else if count == 0 {
        Text("No connected displays can change right now.")
      } else if plan.rows.contains(where: { $0.reason != nil }) {
        Text("Only the available settings below will change.")
      }
      if plan.blocker == nil, changes.contains(where: { $0.target.control == .mode }) {
        Text("Choose Keep on this Mac during each display preview. If the countdown ends, Candela reverts that change.")
          .font(.callout)
          .foregroundStyle(SettingsTheme.bodyColor)
          .fixedSize(horizontal: false, vertical: true)
      }
      ProfileRows {
        ForEach(plan.rows) { row in
          let before = row.beforeText ?? "Unknown"
          let value = reviewValue(row, before: before)
          ProfileDetail(name: row.target.label, value: value, detail: row.reason ?? row.warning)
        }
      }
      HStack {
        Spacer()
        if matches {
          Button("Done", action: cancel).buttonStyle(SettingsPrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            .onExitCommand(perform: cancel)
        } else {
          Button("Cancel", action: cancel).buttonStyle(SettingsSecondaryButtonStyle()).keyboardShortcut(.cancelAction)
          Button(count == 1 ? "Apply to 1 Display" : "Apply to \(count) Displays", action: apply)
            .buttonStyle(SettingsPrimaryButtonStyle())
            .keyboardShortcut(.defaultAction)
            .disabled(count == 0 || plan.blocker != nil)
        }
      }
    }
  }

  private func reviewValue(_ row: ProfilePlanRow, before: String) -> String {
    if row.reason != nil { return "Skipped" }
    if row.unchanged { return "\(row.target.valueText) · Unchanged" }
    if row.target.control == .mode {
      return "From \(before)\nTo \(row.target.valueText)"
    }
    return "\(before) → \(row.target.valueText)"
  }
}

private struct ProfileDetail: View {
  let name: String
  let value: String
  let detail: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      let reading = Text(value).foregroundStyle(.secondary).monospacedDigit()
      ViewThatFits(in: .horizontal) {
        HStack {
          Text(name)
          Spacer(minLength: 8)
          reading
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(name)
          reading
        }
        .fixedSize(horizontal: false, vertical: true)
      }
      if let detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
    }
    .accessibilityElement(children: .combine)
  }
}

private struct ProfileRows<Content: View>: View {
  @ViewBuilder let content: () -> Content

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 10, content: content)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }
    .scrollBounceBehavior(.basedOnSize)
    .frame(maxHeight: 280)
    .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.separator))
  }
}
