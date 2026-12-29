import AppKit

/// A link follows app updates. Never replace an existing installation or
/// remove anything other than a link to this exact bundle resource.
struct AutomationLink {
  let source: URL
  let destination: URL
  var isSkill = false

  static func skill(in folder: URL, bundle: URL = Bundle.main.bundleURL) -> AutomationLink {
    AutomationLink(source: bundle.appendingPathComponent("Contents/Resources/candela"),
                   destination: folder.appendingPathComponent("candela"), isSkill: true)
  }

  enum State { case available, installed, missingSource, occupied, legacySkill }

  private var sourceExists: Bool {
    let files = FileManager.default
    guard isSkill else { return files.fileExists(atPath: source.path) }
    let file = source.appendingPathComponent("SKILL.md")
    return (try? files.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType) == .typeRegular
  }

  var state: State {
    let files = FileManager.default
    if let target = try? files.destinationOfSymbolicLink(atPath: destination.path) {
      guard target == source.path else { return .occupied }
      return sourceExists ? .installed : .missingSource
    }
    if isSkill,
       (try? files.attributesOfItem(atPath: destination.path)[.type] as? FileAttributeType) == .typeDirectory,
       (try? files.destinationOfSymbolicLink(atPath: destination.appendingPathComponent("SKILL.md").path))
         == source.deletingLastPathComponent().appendingPathComponent("SKILL.md").path {
      return .legacySkill
    }
    return files.fileExists(atPath: destination.path) ? .occupied : .available
  }

  var installed: Bool { state == .installed }

  func install(updatingLegacySkill: Bool = false) throws {
    let files = FileManager.default
    guard sourceExists else {
      throw AutomationError("missing", "The bundled file is missing. Reinstall Candela.")
    }
    switch state {
    case .installed: return
    case .legacySkill:
      // Never replace a user's folder or follow another installation's link.
      guard updatingLegacySkill else {
        throw AutomationError("legacy", "Choose Update Skill to replace the old file link.")
      }
      guard try files.contentsOfDirectory(atPath: destination.path) == ["SKILL.md"] else {
        throw AutomationError("occupied", "This folder contains other files. Move them before updating the skill.")
      }
      guard state == .legacySkill, unlink(destination.appendingPathComponent("SKILL.md").path) == 0,
            rmdir(destination.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
    case .occupied: throw AutomationError("occupied", "Another file or link already uses this location. Candela left it unchanged.")
    case .available, .missingSource: break
    }
    try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try files.createSymbolicLink(atPath: destination.path, withDestinationPath: source.path)
  }

  func remove() throws {
    guard (try? FileManager.default.destinationOfSymbolicLink(atPath: destination.path)) == source.path else { return }
    if unlink(destination.path) != 0 { throw CocoaError(.fileWriteUnknown) }
  }
}

@MainActor
enum AgentInstructions {
  static func copy(from source: URL, to pasteboard: NSPasteboard = .general) throws {
    let skill = try String(contentsOf: source, encoding: .utf8)
    guard skill.hasPrefix("---\n"), let end = skill.range(of: "\n---\n") else {
      throw AutomationError("missing", "The bundled instructions are incomplete. Reinstall Candela.")
    }
    let body = skill[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
    guard !body.isEmpty else { throw AutomationError("missing", "The bundled instructions are empty.") }
    let prompt = "Check Candela’s setup and tell me what’s available. Wait for a request before changing anything."
    pasteboard.clearContents()
    guard pasteboard.setString(prompt + "\n\n" + body, forType: .string) else {
      throw AutomationError("clipboard", "Couldn’t copy instructions. Try again.")
    }
  }
}
