import AppKit

/// A link follows app updates. Never replace an existing installation or
/// remove anything other than a link to this exact bundle resource.
struct AutomationLink {
  let source: URL
  let destination: URL

  enum State { case available, installed, missingSource, occupied }

  var state: State {
    let files = FileManager.default
    if let target = try? files.destinationOfSymbolicLink(atPath: destination.path) {
      guard target == source.path else { return .occupied }
      return files.fileExists(atPath: source.path) ? .installed : .missingSource
    }
    return files.fileExists(atPath: destination.path) ? .occupied : .available
  }

  var installed: Bool { state == .installed }

  func install() throws {
    let files = FileManager.default
    guard files.fileExists(atPath: source.path) else {
      throw AutomationError("missing", "The bundled file is missing. Reinstall Candela.")
    }
    switch state {
    case .installed: return
    case .occupied: throw AutomationError("occupied", "Another file or link already uses this location. Candela left it unchanged.")
    case .available, .missingSource: break
    }
    try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try files.createSymbolicLink(at: destination, withDestinationURL: source)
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
