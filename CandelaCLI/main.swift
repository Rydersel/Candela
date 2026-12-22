import Foundation

let help = """
Usage
  candela [--json] doctor       Check app access, permissions, helper and default links.
  candela [--json] status | capabilities
  candela [--json] awake start [options] [--key KEY]
  candela [--json] awake list
  candela [--json] awake stop --id ID
  candela awake [options] -- command [arguments...]
  candela [--json] display COMMAND
  candela [--json] profile list
  candela [--json] profile info NAME
  candela [--json] profile apply NAME [--dry-run]

Profiles
  Save brightness, contrast, volume, HDR or display mode in Candela.
  Quote names with spaces. Use --dry-run to check controls and permissions.
  Sliders use percentages. HDR uses 1 for on and 0 for off.
  A mode combines resolution and refresh rate. If a preview is requested,
  choose Keep on this Mac, then run the profile again to continue.

Keep Awake options
  --name NAME        Label for the session.
  --max DURATION     Limit the hold, e.g. 30s, 45m, 8h. Defaults to 1h.
  --lid-closed       Request a closed-lid session on a MacBook.
  --display          Keep displays awake too. By default displays may sleep.

Use a random --key (e.g. from uuidgen) to retry a start request while its
session is active. Save the returned ID privately and stop only your session.
A wrapped command releases its session on exit and keeps its own output
and exit status. The time limit ends the hold without stopping the command.

Display commands
  list                           Show displays, IDs and selectors.
  info TARGET                    Inspect a display.
  brightness TARGET 10..100      Set brightness as a percentage.
  contrast TARGET 0..100         Set contrast as a percentage.
  volume TARGET 1..100           Set volume as a percentage.
  mute TARGET on|off             Set mute.
  hdr TARGET on|off              Set HDR.
  modes TARGET                   List resolution modes.
  mode TARGET MODE_ID            Preview a mode and confirm in Candela.
  resolution TARGET WIDTHxHEIGHT [--hidpi|--lodpi] [--hz HZ] [--dry-run]
                                 Match a mode. Omit --dry-run to preview.

TARGET is an ID, selector, exact display name, primary or builtin.
Use +5 or -5 to adjust brightness, contrast or volume by percentage points.
Confirm resolution changes on this Mac to keep them.

Open Candela and check Settings > Automation to allow commands.
Use --json before the command or after its options for structured replies.
Exit codes: 0 success, 1 request failed, 2 usage, 3 connection failed.

Command reference and examples
  https://candela.fyi/docs/cli/
"""

func jsonLine(_ value: Response) -> String {
  let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
  return data.map { String(decoding: $0, as: UTF8.self) }
    ?? #"{"ok":false,"error":{"code":"encoding","message":"Could not format the response."}}"#
}

func pretty(_ value: Any, indent: String = "") -> String {
  if let object = value as? Response {
    if object.isEmpty { return "Done" }
    return object.keys.sorted().map { key in
      let field = object[key]!
      let nested = field is Response || (field as? [Any])?.isEmpty == false
      let next = nested ? indent + "  " : indent
      return key + (nested ? ":\n" + next : ": ") + pretty(field, indent: next)
    }.joined(separator: "\n" + indent)
  }
  if let array = value as? [Any] {
    if array.isEmpty { return "None" }
    return array.map { "- " + pretty($0, indent: indent + "  ") }.joined(separator: "\n" + indent)
  }
  if let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
    return number.boolValue ? "Yes" : "No"
  }
  if value is NSNull { return "Unavailable" }
  if let string = value as? String, string.rangeOfCharacter(from: .controlCharacters) != nil {
    return String(reflecting: string)
  }
  return String(describing: value)
}

let raw = CommandLine.arguments.dropFirst()
let separator = raw.firstIndex(of: "--") ?? raw.endIndex
let options = raw[..<separator]
let json = options.contains("--json")
let arguments = options.filter { $0 != "--json" }
let wrapping = separator != raw.endIndex

func report(_ error: Failure) {
  if json, !wrapping, let details = error.details,
     let result = try? JSONSerialization.jsonObject(with: details) as? Response {
    print(jsonLine(result))
    return
  }
  let message = json
    ? jsonLine(["ok": false, "error": ["code": error.code, "message": error.message]])
    : "candela: \(error.message)"
  let output = json && !wrapping ? FileHandle.standardOutput : FileHandle.standardError
  output.write(Data((message + "\n").utf8))
}

do {
  if (!wrapping && arguments.isEmpty) || arguments == ["help"]
    || arguments.contains("--help") || arguments.contains("-h") {
    print(json ? jsonLine(["ok": true, "help": help]) : help)
  } else if wrapping {
    guard arguments.first == "awake" else {
      throw Failure("usage", "Use candela awake [options] -- command arguments.", status: 2)
    }
    let command = Array(raw[raw.index(after: separator)...])
    exit(try Wrapper.run(options: Array(arguments.dropFirst()), command: command, report: report))
  } else if arguments == ["doctor"] {
    let (reply, status) = Doctor.run()
    print(json ? jsonLine(reply) : pretty(reply.filter { $0.key != "ok" }))
    exit(status)
  } else {
    let reply = try Client.request(arguments)
    print(json ? jsonLine(reply) : pretty(reply.filter { $0.key != "ok" }))
  }
} catch let error as Failure {
  report(error)
  exit(error.status)
} catch {
  report(Failure("request_failed", error.localizedDescription))
  exit(1)
}
