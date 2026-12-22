import CandelaKit
import Foundation

enum ProfileControl: String, CaseIterable, Codable, Hashable {
  case brightness, contrast, volume, hdr, mode

  var title: String {
    switch self {
    case .brightness: "Brightness"
    case .contrast: "Contrast"
    case .volume: "Volume"
    case .hdr: "HDR"
    case .mode: "Display mode"
    }
  }

  var action: DisplayCommands.Action {
    switch self {
    case .brightness: .brightness
    case .contrast: .contrast
    case .volume: .volume
    case .hdr: .hdr
    case .mode: .mode
    }
  }

  var range: ClosedRange<Int> {
    switch self {
    case .brightness: 10...100
    case .contrast: 0...100
    case .volume: 1...100
    case .hdr: 0...1
    case .mode: 0...0
    }
  }

  func valueText(_ level: Int) -> String {
    self == .hdr ? (level == 1 ? "On" : "Off") : "\(level)%"
  }
}

struct ProfileValue {
  let level: Int?
  let reason: String?
  var known = true
  var canRead = false
  var mode: DisplayModeDescriptor?
  var offered: [DisplayMode] = []
  var available: Bool { reason == nil && (level != nil || mode != nil) }

  func valueText(_ control: ProfileControl) -> String {
    if control == .mode { return mode.map(ProfileMode.text) ?? "Unavailable" }
    return level.map(control.valueText) ?? "Unavailable"
  }
}

/// One target per control keeps preflight, results and Undo independent.
/// The first preview archive omitted the control for brightness.
struct ProfileTarget: Identifiable, Equatable, Codable {
  struct ID: Hashable {
    let key: String
    let control: ProfileControl
  }

  let key: String
  let name: String
  let level: Int
  let control: ProfileControl
  let mode: DisplayModeDescriptor?
  var id: ID { ID(key: key, control: control) }
  var valueText: String { mode.map(ProfileMode.detail) ?? control.valueText(level) }
  var label: String { "\(name) · \(control.title)" }

  init(key: String, name: String, level: Int, control: ProfileControl = .brightness,
       mode: DisplayModeDescriptor? = nil) {
    self.key = key
    self.name = name
    self.level = level
    self.control = control
    self.mode = mode
  }

  static let legacyArchive = CodingUserInfoKey(rawValue: "legacyBrightnessProfile")!

  init(from decoder: Decoder) throws {
    let fields = try decoder.container(keyedBy: CodingKeys.self)
    key = try fields.decode(String.self, forKey: .key)
    name = try fields.decode(String.self, forKey: .name)
    level = try fields.decode(Int.self, forKey: .level)
    mode = try fields.decodeIfPresent(DisplayModeDescriptor.self, forKey: .mode)
    if decoder.userInfo[Self.legacyArchive] as? Bool == true, !fields.contains(.control) {
      control = .brightness
    } else {
      control = try fields.decode(ProfileControl.self, forKey: .control)
    }
  }

  static func valid(_ targets: [Self]) -> Bool {
    guard !targets.isEmpty, Set(targets.map(\.id)).count == targets.count,
          targets.allSatisfy({ target in
            guard !target.key.isEmpty, target.control.range.contains(target.level) else { return false }
            if target.control == .mode { return target.mode.map(ProfileMode.valid) == true }
            return target.mode == nil
          }) else { return false }
    // An HDR transition changes the brightness path and can close the DDC wire.
    return Dictionary(grouping: targets, by: \.key).values.allSatisfy { group in
      group.count == 1 || !group.contains { $0.control == .hdr }
    }
  }
}

extension DisplayProfile {
  var displayCount: Int { Set(targets.map(\.key)).count }
  var brightnessOnly: Bool { targets.allSatisfy { $0.control == .brightness } }

  var summary: String {
    let percentagesOnly = brightnessOnly
    let grouped = Dictionary(grouping: targets, by: \.key)
    var seen = Set<String>()
    return targets.compactMap { target -> String? in
      guard seen.insert(target.key).inserted, let controls = grouped[target.key] else { return nil }
      let values = controls.map {
        percentagesOnly ? $0.valueText : "\($0.control.title) \($0.valueText)"
      }.joined(separator: ", ")
      return "\(target.name) \(values)"
    }.joined(separator: "  ·  ")
  }
}
