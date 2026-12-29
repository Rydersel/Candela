import Foundation

@MainActor
enum AutomationCommands {
  private static let usage = AutomationError("usage", "Check the arguments with candela --help.")

  static func reply(to data: Data, model: AppModel?,
                    isConnected: @escaping @MainActor () -> Bool = { true }) async -> Data {
    var result: [String: Any]
    do {
      guard let model, !model.isSafeMode, !model.isResetting else {
        throw AutomationError("unavailable", "Automation is unavailable during reset or in Safe Mode.")
      }
      guard data.count <= 8192, let args = try? JSONDecoder().decode([String].self, from: data) else {
        throw usage
      }
      result = try await run(args, model: model, isConnected: isConnected)
      result["ok"] = result["error"] == nil
    } catch {
      let failure = error as? AutomationError ?? AutomationError("failed", error.localizedDescription)
      result = ["ok": false, "error": ["code": failure.code, "message": failure.message]]
    }
    return (try? JSONSerialization.data(withJSONObject: result))
      ?? Data(#"{"ok":false,"error":{"code":"encoding","message":"Invalid response."}}"#.utf8)
  }

  private static func run(_ args: [String], model: AppModel,
                          isConnected: @escaping @MainActor () -> Bool) async throws -> [String: Any] {
    let policy = model.automation
    let sessions = model.sessions
    let doctor = args == ["doctor"]
    if doctor || args == ["capabilities"] {
      if policy.enabled && (doctor || (policy.awake && policy.lidClosed)) {
        await model.lidSleep?.checkSetup()
      }
      guard policy.enabled else {
        if doctor { return ["enabled": false, "helper": "disabled", "appVersion": AppInfo.version] }
        return ["enabled": false]
      }
      let permissions: [String: Any] = [
        "enabled": true, "awake": policy.awake, "displayAwake": policy.awake && policy.displayAwake,
        "lidClosed": policy.awake && policy.lidClosed && sessions.lidAvailable,
        "maxHours": policy.maxHours, "minimumBattery": policy.minimumBattery,
        "requireAC": policy.requireAC, "readDisplays": policy.readDisplays,
        "brightness": policy.readDisplays && policy.brightness, "contrast": policy.readDisplays && policy.contrast,
        "audio": policy.readDisplays && policy.audio, "configuration": policy.readDisplays && policy.configuration,
      ]
      if doctor {
        return ["enabled": true, "appVersion": AppInfo.version, "permissions": permissions,
                "helper": model.lidSleep?.setupState.rawValue ?? "unsupported"]
      }
      return permissions
    }
    guard policy.enabled else {
      throw AutomationError("disabled", "Allow local commands in Candela Settings → Automation.")
    }
    if args.first == "profile" {
      return try await ProfileCommands.run(Array(args.dropFirst()), model: model)
    }
    if args.first == "display" {
      if model.profileApply.busy, let action = args.dropFirst().first,
         !["list", "info", "modes"].contains(action) {
        throw AutomationError("display_busy", "Wait for the profile change to finish.")
      }
      guard !model.isCheckupRunning else {
        throw AutomationError("busy", "Wait for Checkup to finish before controlling displays.")
      }
      return try await DisplayCommands.run(Array(args.dropFirst()), model: model, policy: policy)
    }
    if args == ["status"] || args == ["awake", "list"] {
      await sessions.refresh()
      guard policy.enabled else { throw AutomationError("disabled", "Automation was turned off.") }
      // A session ID authorizes stopping it. Never enumerate those IDs.
      var result: [String: Any] = ["sessions": sessions.active.map { describe($0) }]
      if args == ["status"] {
        var manualLid: Bool? = false
        if let lid = model.lidSleep { manualLid = await lid.manualStatus() }
        guard policy.enabled else { throw AutomationError("disabled", "Automation was turned off.") }
        result["power"] = AwakeSessions.Power.current().status(lidClosed: LidSleepController.isLidClosed)
        result["manualLidClosed"] = manualLid.map { $0 as Any } ?? NSNull()
        result["manualKeepAwake"] = model.keepAwake.isOn || manualLid == true
      }
      return result
    }
    if args.count == 4, args.prefix(3) == ["awake", "stop", "--id"] {
      try await sessions.stop(id: args[3])
      return ["stopped": true]
    }
    guard args.prefix(2) == ["awake", "start"] else { throw usage }
    var values: [String: String] = [:]
    var options = args.dropFirst(2)
    while let option = options.popFirst() {
      guard values[option] == nil else { throw usage }
      switch option {
      case "--display", "--lid-closed": values[option] = "yes"
      case "--name", "--key", "--max":
        guard let value = options.popFirst(), !value.hasPrefix("--") else { throw usage }
        values[option] = value
      default: throw usage
      }
    }
    let duration = values["--max"] ?? "1h"
    guard let unit = duration.last, let factor = ["s": 1.0, "m": 60, "h": 3600][String(unit)],
          let count = UInt(duration.dropLast()), count > 0 else { throw usage }
    if values["--lid-closed"] != nil, policy.awake, policy.lidClosed, !sessions.lidAvailable {
      await model.lidSleep?.checkSetup()
    }
    let item = try await sessions.start(
      name: values["--name"] ?? "Command line", seconds: Double(count) * factor,
      display: values["--display"] != nil, lidClosed: values["--lid-closed"] != nil, key: values["--key"],
      isConnected: isConnected)
    var response = describe(item)
    response["id"] = item.id
    return ["session": response]
  }

  private static func describe(_ item: AwakeSessions.Session) -> [String: Any] {
    ["name": item.name, "startedAt": item.startedAt.ISO8601Format(),
     "deadline": item.deadline.ISO8601Format(), "display": item.display, "lidClosed": item.lidClosed]
  }
}
