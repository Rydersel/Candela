import CandelaKit
import Foundation

/// Profiles expose only the chosen display labels, controls and values. Storage
/// keys can contain hardware serial numbers and never enter a CLI reply.
@MainActor
enum ProfileCommands {
  /// Keep these names in sync with the grants reported by `candela capabilities`.
  private static func permission(_ control: ProfileControl) -> String {
    switch control {
    case .brightness, .contrast: control.rawValue
    case .volume: "audio"
    case .hdr, .mode: "configuration"
    }
  }

  private static func describe(_ mode: DisplayModeDescriptor) -> [String: Any] {
    ["width": mode.logicalWidth, "height": mode.logicalHeight,
     "pixelWidth": mode.pixelWidth, "pixelHeight": mode.pixelHeight,
     "refreshHz": mode.refreshHz, "hiDPI": mode.logicalWidth > 0 && mode.pixelWidth / 2 >= mode.logicalWidth]
  }

  private static func describe(_ target: ProfileTarget) -> [String: Any] {
    var entry: [String: Any] = ["name": target.name, "control": target.control.rawValue]
    if target.control == .mode { entry["target"] = target.mode.map { describe($0) } }
    else { entry["target"] = target.level }
    return entry
  }

  private static func requiresConfirmation(_ row: ProfilePlanRow) -> Bool {
    row.target.control == .mode && row.reason == nil && !row.unchanged
  }

  static func run(_ args: [String], model: AppModel) async throws -> [String: Any] {
    let policy = model.automation
    guard policy.enabled, policy.readDisplays else {
      throw AutomationError("permission_denied", "Allow reading display information in Automation settings.")
    }
    let library = model.profiles
    if args == ["list"] {
      let current = library.match(in: model)
      let profiles: [[String: Any]] = library.profiles.map {
        ["name": $0.name, "displays": $0.displayCount, "matches": current?.id == $0.id]
      }
      return ["profiles": profiles]
    }
    let dry = args.count == 3 && args.first == "apply" && args.last == "--dry-run"
    guard dry || (args.count == 2 && (args[0] == "info" || args[0] == "apply")) else {
      throw AutomationError("usage", "Use candela profile list, info NAME or apply NAME [--dry-run].")
    }
    let apply = !dry && args[0] == "apply"
    guard let profile = library.profiles.first(where: { $0.name.lowercased() == args[1].lowercased() })
    else { throw ProfileLibrary.missing }
    let controls = Set(profile.targets.map(\.control))
    let missing = ProfileControl.allCases.filter { controls.contains($0) && !$0.action.allowed(by: policy) }
    if apply && !missing.isEmpty {
      let names = missing.map { $0 == .hdr ? $0.title : $0.title.lowercased() }
      let list = names.formatted(.list(type: .and))
      throw AutomationError("permission_denied", "Allow \(list) changes in Automation settings.")
    }
    let plan = model.profileApply.plan(profile, in: model)
    let rows: [[String: Any]] = plan.rows.map { row in
      var entry = describe(row.target)
      if row.target.control == .mode {
        entry["current"] = row.priorMode.map { describe($0) }
        entry["requiresLocalConfirmation"] = requiresConfirmation(row)
      } else {
        entry["current"] = row.prior
      }
      entry["reason"] = row.reason
      entry["warning"] = row.warning
      return entry
    }
    var response: [String: Any] = ["name": profile.name, "displays": rows]
    response["blocker"] = plan.blocker
    response["requiresLocalConfirmation"] = plan.rows.contains { requiresConfirmation($0) }
    if !apply {
      response["result"] = dry ? "dry_run" : "info"
      response["source"] = "controller"
      if dry {
        var grants: [String] = []
        for control in missing {
          let grant = permission(control)
          if !grants.contains(grant) { grants.append(grant) }
        }
        response["missingPermissions"] = grants
      }
      response["complete"] = (!dry || missing.isEmpty) && plan.blocker == nil &&
        plan.rows.allSatisfy { $0.reason == nil && $0.warning == nil }
      return response
    }

    do {
      // Return before the local countdown. A later explicit request checks
      // the entire profile again before applying any remaining settings.
      if controls.contains(.mode), try model.profileApply.requestModePreview(profile, in: model) {
        response["result"] = "preview_requested"
        response["complete"] = false
        response["requiresLocalConfirmation"] = true
        response["message"] = "Choose Keep in Candela, then run the profile again to continue. No other settings changed."
        if let selection = model.displayModes.applyingSelection,
           let status = model.displayModes.previewStatus(for: selection.displayID),
           status.state == "requested", status.mode == selection.mode {
          response["displayID"] = selection.displayID
          response["preview"] = DisplayCommands.preview(status, live: nil)
        }
        return response
      }
      let result = try await model.profileApply.apply(profile, in: model, automation: true, review: { _ in false })
      response["displays"] = result.rows.map { row -> [String: Any] in
        var entry = describe(row.target)
        entry["state"] = row.state
        entry["detail"] = row.detail
        return entry
      }
      response["result"] = result.success ? "applied" : "incomplete"
      response["message"] = result.message
      if !result.success {
        response["error"] = ["code": "profile_incomplete", "message": result.message]
      }
    } catch let error as AutomationError {
      response["error"] = ["code": error.code, "message": error.message]
    }
    guard policy.enabled, policy.readDisplays else {
      throw AutomationError("permission_denied", "Display access was turned off.")
    }
    return response
  }
}
