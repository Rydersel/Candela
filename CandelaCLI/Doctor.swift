import Foundation

enum Doctor {
  static func run() -> (reply: Response, status: Int32) {
    var suggestions: [String] = []
    var result = localChecks(suggestions: &suggestions)
    do {
      let reply = try Client.request(["doctor"])
      guard let flag = reply["enabled"] as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID(),
            let version = reply["appVersion"] as? String else { throw Failure.invalidResponse }
      result["appVersion"] = version
      result["enabled"] = flag.boolValue
      if flag.boolValue {
        guard let helper = reply["helper"] as? String, let permissions = reply["permissions"] as? Response
        else { throw Failure.invalidResponse }
        result["permissions"] = permissions
        result["helper"] = helper
        if let tip = helperTip(helper) { suggestions.append(tip) }
      } else {
        result["helper"] = "disabled"
        suggestions.append("To use local commands, allow them in Candela Settings > Automation.")
      }
      result["suggestions"] = suggestions
      result["ok"] = true
      result["connected"] = true
      return (result, 0)
    } catch {
      let failure = error as? Failure ?? Failure.invalidResponse
      result["ok"] = false
      result["connected"] = failure.status != 3
      result["suggestions"] = suggestions
      if failure.code == "usage" {
        result["error"] = ["code": "unsupported", "message": "Update Candela to use doctor."]
        return (result, 1)
      }
      let message = failure.status == 3 && failure.code == "unavailable"
        ? "Open Candela and run doctor again. The check works even when local commands are off."
        : failure.message
      result["error"] = ["code": failure.code, "message": message]
      return (result, failure.status)
    }
  }

  private static func helperTip(_ state: String) -> String? {
    switch state {
    case "needsApproval": "For lid closure, allow Candela under background activity in System Settings."
    case "needsSetup": "For lid closure, choose Set Up Helper in Candela Settings > Automation."
    case "needsUpdate": "For lid closure, choose Update Helper in Candela Settings > Automation."
    case "checking": "The helper check is in progress. Run candela doctor again shortly."
    case "unavailable": "Check the background helper in Candela Settings > Automation."
    default: nil
    }
  }

  private static func localChecks(suggestions: inout [String]) -> Response {
    let home = FileManager.default.homeDirectoryForCurrentUser
    let executable = Bundle.main.executableURL?.resolvingSymlinksInPath()
    let resources = executable?.deletingLastPathComponent().deletingLastPathComponent()
    let cli = link(home.appendingPathComponent(".local/bin/candela"), to: executable)
    let skillDirectory = home.appendingPathComponent(".agents/skills/candela")
    let skillFile = skillDirectory.appendingPathComponent("SKILL.md")
    let files = FileManager.default
    var skill = link(skillDirectory, to: resources?.appendingPathComponent("Resources/candela"))
    if skill == "installed",
       (try? files.attributesOfItem(atPath: skillFile.path)[.type] as? FileAttributeType) != .typeRegular {
      skill = "broken"
    }
    let legacySkill = skill == "other" && resources != nil &&
      (try? files.attributesOfItem(atPath: skillDirectory.path)[.type] as? FileAttributeType) == .typeDirectory &&
      (try? files.destinationOfSymbolicLink(atPath: skillFile.path)) == resources?.appendingPathComponent("Resources/SKILL.md").path
    let onPath = executable != nil && firstOnPath()?.path == executable?.path
    if cli == "installed" && !onPath {
      suggestions.append("Put ~/.local/bin first in PATH to use the installed candela command.")
    }
    for (state, label) in [(cli, "CLI"), (skill, "skill")] {
      if label == "skill", legacySkill {
        suggestions.append("Choose Update Skill in Candela Settings > Automation to replace the old file link.")
        continue
      }
      switch state {
      case "missing": suggestions.append("To use the default \(label) link, install it in Candela Settings > Automation.")
      case "broken": suggestions.append("The \(label) link is broken. Check its destination before reinstalling.")
      case "other": suggestions.append("The default \(label) location contains a different file or link. Check it before installing.")
      default: break
      }
    }
    return ["links": ["cli": cli, "skill": skill], "onPath": onPath]
  }

  // Report conflicts without disclosing another installation's path or contents.
  private static func link(_ url: URL, to source: URL?) -> String {
    let files = FileManager.default
    let exists = files.fileExists(atPath: url.path)
    guard (try? files.destinationOfSymbolicLink(atPath: url.path)) != nil else {
      return exists ? "other" : "missing"
    }
    guard exists else { return "broken" }
    return url.resolvingSymlinksInPath().path == source?.resolvingSymlinksInPath().path ? "installed" : "other"
  }

  private static func firstOnPath() -> URL? {
    guard let path = ProcessInfo.processInfo.environment["PATH"] else { return nil }
    for entry in path.split(separator: ":", omittingEmptySubsequences: false) {
      let url = URL(fileURLWithPath: entry.isEmpty ? "." : String(entry)).appendingPathComponent("candela")
      var directory: ObjCBool = false
      if FileManager.default.fileExists(atPath: url.path, isDirectory: &directory), !directory.boolValue,
         FileManager.default.isExecutableFile(atPath: url.path) {
        return url.resolvingSymlinksInPath()
      }
    }
    return nil
  }
}
