import AppKit
import ServiceManagement
import SwiftUI

@MainActor
struct AutomationPane: View {
  @Environment(AppModel.self) private var model
  @State private var installationMessage: String?
  @State private var installationRevision = 0
  @State private var pendingUpdate: AutomationLink?
  @State private var showingHistory = false

  var body: some View {
    @Bindable var grants = model.automation
    SettingsPageScaffold {
      SettingsPageHeader(
        title: "Automation",
        subtitle: "Let local tools keep your Mac awake or control displays while Candela is running."
      )
      if model.isSafeMode {
        Text("Automation is unavailable in Safe Mode.")
      } else if let error = model.automationError {
        Text(error)
      } else {
        SettingsCardSection(title: "Access") {
          SettingRow(accessNote(grants)) {
            permission("Allow local commands", $grants.enabled)
          }
        }
        sessions
        if grants.enabled {
          power
          displays
        }
        integrations
      }
    }
    .disabled(model.isResetting)
    .task { if !model.isSafeMode { await model.lidSleep?.checkSetup() } }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      installationRevision += 1
      if !model.isSafeMode { Task { await model.lidSleep?.checkSetup() } }
    }
  }

  private func accessNote(_ grants: AutomationPolicy) -> LocalizedStringKey {
    if !grants.enabled && (grants.awake || grants.readDisplays) {
      return "Turning this on restores your previous permissions for all programs running under your Mac account."
    }
    return "These permissions apply to all programs running under your Mac account. Turning this off ends all automated sessions."
  }

  private func permission(_ title: LocalizedStringKey, _ binding: Binding<Bool>) -> some View {
    Toggle(title, isOn: binding)
      .themedSwitch()
      .accessibilityLabel(title)
  }

  private var power: some View {
    @Bindable var grants = model.automation
    return SettingsCardSection(title: "Keep Awake") {
      SettingRow(grants.awake && (grants.displayAwake || grants.lidClosed)
        ? "Turning this off ends automated sessions and clears the extra Keep Awake permissions below."
        : "Displays can sleep unless you also allow commands to keep them on.") {
        permission("Allow commands to keep the Mac awake", $grants.awake)
      }
      if grants.awake {
        SettingsCardDivider()
        SettingRow {
          permission("Allow commands to keep displays awake", $grants.displayAwake)
        }
        if let lid = model.lidSleep {
          SettingsCardDivider()
          lidControls(lid)
        }
        SettingsCardDivider()
        SettingRow {
          Stepper("Maximum session length · \(grants.maxHours) hr", value: $grants.maxHours, in: 1...24)
        }
        if model.lidSleep != nil {
          SettingsCardDivider()
          SettingRow {
            permission("Require external power", $grants.requireAC)
          }
          if !grants.requireAC {
            SettingsCardDivider()
            SettingRow {
              Stepper("End sessions at \(grants.minimumBattery)% battery", value: $grants.minimumBattery,
                      in: 10...90, step: 5)
            }
          }
        }
      }
    }
  }

  @ViewBuilder private func lidControls(_ lid: LidSleepController) -> some View {
    @Bindable var grants = model.automation
    let blocked = model.sessions.active.contains(where: \.lidClosed)
      || model.sessions.errorMessage != nil
    if lid.setupState == .ready || grants.lidClosed {
      SettingRow("The helper restores normal sleep when the last timer or job ends. Keep your Mac on a ventilated surface.") {
        permission("Allow commands to keep the Mac awake with the lid closed", $grants.lidClosed)
      }
    }
    switch lid.setupState {
    case .ready:
      SettingRow("To remove permission, end lid-closed sessions first, then turn off Candela under background activity in System Settings.") {
        LabeledContent("Background helper") {
          Button("Manage in System Settings…") { SMAppService.openSystemSettingsLoginItems() }
            .buttonStyle(SettingsSecondaryButtonStyle())
        }
      }
    case .checking:
      SettingRow { Text("Checking the background helper…") }
    case .needsSetup, .needsApproval, .needsUpdate, .unavailable:
      let action: String = switch lid.setupState {
      case .needsApproval: "Open System Settings…"
      case .needsUpdate: "Update Helper…"
      case .unavailable: "Check Again"
      default: "Set Up Helper…"
      }
      let explanation: LocalizedStringKey = switch lid.setupState {
      case .needsApproval: "Turn on Candela under background activity, then come back here to allow commands."
      case .needsUpdate: "Update the helper so Candela can restore normal sleep when a job ends early."
      case .unavailable: "Candela couldn’t reach the helper. Check that background activity is allowed."
      default: "Closing the lid normally puts your Mac to sleep. A helper lets Candela keep jobs running and restore normal sleep when they finish."
      }
      SettingRow(explanation) {
        LabeledContent("Keep awake with the lid closed") {
          Button(action) { Task { await lid.setupForAutomation() } }
            .buttonStyle(SettingsSecondaryButtonStyle())
            .disabled(lid.isBusy || (blocked && lid.setupState == .needsUpdate))
        }
      }
    }
    if let error = lid.errorMessage { SettingRow { Text(error).foregroundStyle(.secondary) } }
  }

  private var displays: some View {
    @Bindable var grants = model.automation
    return SettingsCardSection(title: "Display controls") {
      SettingRow(grants.readDisplays && (grants.brightness || grants.contrast || grants.audio || grants.configuration)
        ? "Turning this off also revokes permission to change display settings." : nil) {
        permission("Read display information", $grants.readDisplays)
      }
      if grants.readDisplays {
        SettingsCardDivider()
        SettingRow { permission("Change brightness", $grants.brightness) }
        SettingsCardDivider()
        SettingRow { permission("Change contrast", $grants.contrast) }
        SettingsCardDivider()
        SettingRow { permission("Change volume and mute", $grants.audio) }
        SettingsCardDivider()
        SettingRow("Changing HDR or resolution can briefly interrupt the picture. Confirm a resolution change on this Mac to keep it.") {
          permission("Change HDR and preview resolutions", $grants.configuration)
        }
      }
    }
  }

  @ViewBuilder private var sessions: some View {
    let manager = model.sessions
    if let error = manager.errorMessage { Text(error) }
    if !manager.active.isEmpty {
      SettingsCardSection(title: "Active sessions") {
        ForEach(manager.active) { item in
          SettingRow {
            HStack {
              VStack(alignment: .leading) {
                Text(verbatim: item.name).lineLimit(2)
                Text("\(item.display ? "Mac and displays" : "Mac")\(item.lidClosed ? " · Lid can close" : "") · Until \(item.deadline.formatted(date: .abbreviated, time: .shortened))")
                  .font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              Button("End") { Task { try? await manager.stop(id: item.id) } }
                .buttonStyle(SettingsSecondaryButtonStyle())
                .accessibilityLabel("End \(item.name)")
            }
          }
        }
        if manager.active.count > 1 {
          SettingsCardDivider()
          SettingRow {
            Button("End All Sessions") { Task { await manager.stopAll() } }
              .buttonStyle(SettingsSecondaryButtonStyle())
          }
        }
      }
    }
    if !manager.history.isEmpty {
      SettingsCardSection {
        SettingRow {
          DisclosureGroup("Recent sessions", isExpanded: $showingHistory) {
            ForEach(manager.history) { item in
              LabeledContent(item.name, value: [item.reason, item.endedAt?.formatted()].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).padding(.vertical, 3)
            }
          }
        }
      }
    }
  }

  private var integrations: some View {
    let root = Bundle.main.bundleURL
    let home = FileManager.default.homeDirectoryForCurrentUser
    let _ = installationRevision
    return SettingsCardSection(title: "Tools") {
      linkRow("Command line", link: AutomationLink(source: root.appendingPathComponent("Contents/Helpers/candela"),
              destination: home.appendingPathComponent(".local/bin/candela")),
              hint: "Adds ~/.local/bin/candela. Include ~/.local/bin in your shell’s PATH.")
      SettingsCardDivider()
      let skill = AutomationLink.skill(in: home.appendingPathComponent(".agents/skills"))
      linkRow("Agent skill", link: skill,
              hint: "Links instructions in ~/.agents/skills/candela. Restart your agent to load them.")
      SettingsCardDivider()
      SettingRow("Paste the instructions into a chat to check setup without changing any settings.") {
        HStack {
          Button("Copy Agent Instructions") {
            do {
              try AgentInstructions.copy(from: skill.source.appendingPathComponent("SKILL.md"))
              installationMessage = "Copied. Paste into your agent’s chat."
            } catch { installationMessage = error.localizedDescription }
          }
          Button("Choose Another Skills Folder…") {
            Task { await chooseFolder() }
          }
          .confirmationDialog("Update the agent skill?",
            isPresented: Binding(get: { pendingUpdate != nil }, set: { if !$0 { pendingUpdate = nil } }),
            titleVisibility: .visible, presenting: pendingUpdate
          ) { link in
            Button("Update Skill") { change(link, remove: false, custom: true, update: true) }
            Button("Cancel", role: .cancel) {}
          } message: { link in
            Text("Replace the old file link with a folder link at \(link.destination.path).")
          }
        }
        .buttonStyle(SettingsSecondaryButtonStyle())
      }
      if let installationMessage {
        SettingRow { Text(installationMessage).textSelection(.enabled) }
      }
    }
  }

  private func chooseFolder() async {
    guard let window = NSApp.keyWindow else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.showsHiddenFiles = true
    panel.prompt = "Install Skill"
    if await panel.beginSheetModal(for: window) == .OK, let url = panel.url {
      let link = AutomationLink.skill(in: url)
      if link.state == .legacySkill {
        pendingUpdate = link
        return
      }
      change(link, remove: false, custom: true)
    }
  }

  private func linkRow(_ title: String, link: AutomationLink, hint: LocalizedStringKey) -> some View {
    let state = link.state
    let managed = state == .installed || state == .missingSource
    let status: String = switch state {
    case .installed: "Installed"
    case .available: "Not installed"
    case .occupied: "Location in use"
    case .missingSource: "Missing file"
    case .legacySkill: "Old file link"
    }
    return SettingRow(state == .occupied ? "Another file or link is already here. Candela won’t replace it." : hint) {
      LabeledContent(title) {
        HStack(spacing: 10) {
          Text(verbatim: status).font(.caption).foregroundStyle(SettingsTheme.bodyColor)
          if state == .occupied {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([link.destination]) }
              .accessibilityLabel("Show \(title) in Finder")
          } else if state == .legacySkill {
            Button("Update Skill") { change(link, remove: false, update: true) }
          } else {
            Button(managed ? "Remove" : "Install") { change(link, remove: managed) }
              .accessibilityLabel("\(managed ? "Remove" : "Install") \(title)")
          }
        }
        .buttonStyle(SettingsSecondaryButtonStyle())
      }
    }
  }

  private func change(_ link: AutomationLink, remove: Bool, custom: Bool = false, update: Bool = false) {
    installationMessage = nil
    do {
      if remove { try link.remove() } else { try link.install(updatingLegacySkill: update) }
      if custom { installationMessage = "Installed at \(link.destination.path). Restart your agent to load the skill." }
    } catch {
      installationMessage = "\(link.destination.path)\n\(error.localizedDescription)"
    }
    installationRevision += 1
  }
}
