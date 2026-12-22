import CandelaKit
import Foundation

extension DisplayProfile {
  var includesModes: Bool { targets.contains { $0.control == .mode } }
}

/// Mode IDs are local to one enumeration. Profiles persist the complete
/// picture and resolve it again before every preview, including Undo.
enum ProfileMode {
  static func valid(_ descriptor: DisplayModeDescriptor) -> Bool {
    descriptor.logicalWidth > 0 && descriptor.logicalHeight > 0 &&
      descriptor.pixelWidth > 0 && descriptor.pixelHeight > 0 &&
      descriptor.refreshHz.isFinite && descriptor.refreshHz > 0 &&
      descriptor.refreshHz < Double(Int.max)
  }

  static func matches(_ lhs: DisplayModeDescriptor, _ rhs: DisplayModeDescriptor) -> Bool {
    lhs.logicalWidth == rhs.logicalWidth && lhs.logicalHeight == rhs.logicalHeight &&
      lhs.pixelWidth == rhs.pixelWidth && lhs.pixelHeight == rhs.pixelHeight &&
      DisplayMode.quantizedRefresh(lhs.refreshHz) == DisplayMode.quantizedRefresh(rhs.refreshHz)
  }

  static func text(_ mode: DisplayModeDescriptor) -> String {
    guard valid(mode) else { return "Unavailable" }
    return "\(DisplayModeCopy.size(mode)) · \(DisplayModeCopy.refresh(mode.refreshHz))"
  }

  static func detail(_ mode: DisplayModeDescriptor) -> String {
    let size = text(mode)
    guard mode.pixelWidth != mode.logicalWidth || mode.pixelHeight != mode.logicalHeight else { return size }
    let pixels = DisplayModeCopy.size(width: mode.pixelWidth, height: mode.pixelHeight)
    return "\(size) · \(pixels) pixels"
  }

  static func resolve(_ descriptor: DisplayModeDescriptor, in offered: [DisplayMode]) -> DisplayMode? {
    guard valid(descriptor) else { return nil }
    let matches = offered.filter { !$0.isSynthesized && Self.matches(descriptor, $0.descriptor) }
    // Never guess between different timings described by the same geometry.
    guard let first = matches.first, matches.allSatisfy({ $0.ioModeID == first.ioModeID }) else { return nil }
    return first
  }

  @MainActor
  static func reading(_ state: AppModel.DisplayState, in model: AppModel, live: Bool) -> ProfileValue {
    func blocked(_ message: String) -> ProfileValue {
      ProfileValue(level: nil, reason: message, known: false)
    }
    if model.isSafeMode { return blocked("Display modes are unavailable in Safe Mode.") }
    if model.synthesis.isEngaged(displayID: state.id) {
      return blocked("Switch away from the rendered size before using a profile mode.")
    }
    if state.controller.isHDRSettling || state.controller.hasPendingBrightnessWrite ||
      state.contrast.hasPendingValueWrite || state.volume.hasPendingValueWrite {
      return blocked("Wait for the display to finish changing.")
    }
    let modes = model.displayModes
    let display: ConfiguredDisplay
    let current: DisplayMode?
    let offered: [DisplayMode]
    if live {
      let online = modes.configurator.displays()
      guard let connected = online.first(where: { $0.id == state.id }),
            online.filter({ $0.identity == connected.identity }).count == 1 else {
        return blocked("Candela can’t identify this display uniquely.")
      }
      if let cached = modes.catalogs[state.id], cached.display.identity != connected.identity {
        return blocked("The display changed. Refresh the display before continuing.")
      }
      display = connected
      let snapshot = modes.configurator.modeSnapshot(for: state.id)
      current = snapshot.current
      offered = snapshot.modes
    } else {
      guard let catalog = modes.catalogs[state.id] else { return blocked("Checking display modes…") }
      display = catalog.display
      current = catalog.current
      offered = catalog.all
    }
    guard !display.isInMirrorSet else { return blocked("Stop mirroring to change this display independently.") }
    guard let current, !current.isSynthesized, valid(current.descriptor),
          offered.contains(where: { !$0.isSynthesized && matches(current.descriptor, $0.descriptor) }) else {
      return blocked("The current resolution and refresh rate couldn’t be verified.")
    }
    return ProfileValue(level: nil, reason: nil, mode: current.descriptor, offered: offered)
  }
}
