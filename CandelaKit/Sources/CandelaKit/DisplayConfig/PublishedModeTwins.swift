import CandelaPrivateAPIs
import CoreGraphics
import Foundation
import os

/// A picker row can stand for several desktop-usable CoreGraphics handles.
/// Remember only a different handle seen running for that exact row. Nothing
/// persists, and no caller gets a second attempt or a substitute size or rate.
struct PublishedModeTwins: Sendable {
  /// CoreGraphics reports the ceiling of a variable mode as its rate. A numeric
  /// rate change should select the fixed variant. A size-only change preserves
  /// adaptive sync. Never infer which is which from enumeration order or ID.
  static func refreshChoice(
    requested: DisplayMode, published: [DisplayMode], active: DisplayMode?,
    scope: DisplayConfigScope, matchingVariableRefresh: Bool? = nil, isVariable: (DisplayMode) -> Bool?
  ) -> DisplayMode? {
    guard scope != .permanent, requested.provenance == .coreGraphics else { return nil }
    let pair = published.filter {
      $0.provenance == .coreGraphics && $0.isNative == requested.isNative
        && $0.descriptor == requested.descriptor
    }
    guard pair.count == 2, pair.contains(requested), pair[0].ioModeID != pair[1].ioModeID else { return nil }
    if let matchingVariableRefresh {
      guard scope == .session, let first = isVariable(pair[0]), let second = isVariable(pair[1]),
            first != second else { return nil }
      return first == matchingVariableRefresh ? pair[0] : pair[1]
    }
    guard let active else { return nil }
    if pair.contains(active) { return active }
    guard scope == .preview, let first = isVariable(pair[0]), let second = isVariable(pair[1]),
          first != second else { return nil }
    let preserveAdaptive: Bool
    if active.refreshHz == requested.refreshHz {
      guard let variable = isVariable(active) else { return nil }
      preserveAdaptive = variable
    } else {
      preserveAdaptive = false
    }
    return first == preserveAdaptive ? pair[0] : pair[1]
  }

  private struct Observation: Sendable {
    let connection: String
    let row: DisplayMode
    let active: DisplayMode
  }

  private struct State: Sendable {
    var generation: UInt64 = 0
    var observations: [CGDirectDisplayID: [DisplayModeDescriptor: Observation]] = [:]
  }

  private let state = OSAllocatedUnfairLock(initialState: State())

  // Standalone configurators have no connection listener. Never trust a
  // positional ID across independent calls without that listener.
  var generation: UInt64 { state.withLock { $0.generation } }

  func start() {
    state.withLock { $0.generation = 1 }
  }

  func invalidate() {
    state.withLock {
      guard $0.generation != 0 else { return }
      $0.generation &+= 1
      $0.observations.removeAll()
    }
  }

  func observe(
    displayID: CGDirectDisplayID, generation: UInt64, active: DisplayMode?, row: DisplayMode?,
    published: [DisplayMode], connection: () -> String?
  ) {
    guard generation != 0, let row, let active, row.provenance == .coreGraphics,
          active.provenance == .coreGraphics, active.descriptor == row.descriptor else { return }
    let observed: Observation?
    if active.ioModeID != row.ioModeID, active.isNative == row.isNative,
       published.contains(active), published.contains(row), let connection = connection() {
      observed = Observation(connection: connection, row: row, active: active)
    } else {
      // A later sighting of the ordinary row supersedes an earlier twin.
      observed = nil
    }
    state.withLock {
      guard $0.generation == generation else { return }
      if let observed {
        $0.observations[displayID, default: [:]][row.descriptor] = observed
      } else {
        $0.observations[displayID]?[row.descriptor] = nil
      }
    }
  }

  /// The caller supplies a fresh lookup from its already-filtered published
  /// list. Compare both full handles, not the approximate refresh tolerance of
  /// a post-commit reading. An ID reassigned to 59.9 Hz cannot stand for 60.
  func preferred(
    displayID: CGDirectDisplayID, requested: DisplayMode, resolved: DisplayMode,
    scope: DisplayConfigScope, connection: () -> String?, lookup: (Int32) -> DisplayMode?,
    current: () -> DisplayMode?
  ) -> DisplayMode? {
    guard scope != .permanent, requested == resolved,
          let (generation, seen) = state.withLock({ state in
            state.observations[displayID]?[requested.descriptor].map { (state.generation, $0) }
          }),
          seen.row == requested, lookup(seen.active.ioModeID) == seen.active,
          // A session commit may keep an already showing preview. Do not
          // change which mode an unattended restore or reapply will try.
          scope == .preview || current() == seen.active,
          connection() == seen.connection, self.generation == generation else { return nil }
    return seen.active
  }
}

/// One synchronous lookup per ambiguous preview. No retained display objects
/// across reconfigurations, and no MonitorPanel work during menu enumeration.
struct DisplayRefreshReader {
  private let manager: NSObject
  private let display: MPDisplay

  private static let managerType: NSObject.Type? = {
    guard dlopen("/System/Library/PrivateFrameworks/MonitorPanel.framework/MonitorPanel", RTLD_LAZY) != nil
    else { return nil }
    return NSClassFromString("MPDisplayMgr") as? NSObject.Type
  }()

  init?(displayID: CGDirectDisplayID) {
    guard let type = Self.managerType else { return nil }
    manager = type.init()
    guard manager.responds(to: #selector(MPDisplayMgr.displays)) else { return nil }
    let mgr = unsafeBitCast(manager, to: MPDisplayMgr.self)
    for case let item as NSObject in mgr.displays() {
      guard item.responds(to: #selector(getter: MPDisplay.displayID)),
            item.responds(to: #selector(MPDisplay.mode(number:))) else { continue }
      let panel = unsafeBitCast(item, to: MPDisplay.self)
      if panel.displayID == displayID {
        display = panel
        return
      }
    }
    return nil
  }

  func isVariable(_ mode: DisplayMode) -> Bool? {
    guard let item = display.mode(number: mode.ioModeID) as? NSObject,
          Self.required.allSatisfy({ item.responds(to: $0) }) else { return nil }
    let reading = unsafeBitCast(item, to: MPRefreshMode.self)
    guard reading.modeNumber == mode.ioModeID,
          reading.width == mode.logicalWidth, reading.height == mode.logicalHeight,
          reading.pixelsWide == mode.pixelWidth, reading.pixelsHigh == mode.pixelHeight,
          Self.refreshHz(reading.fixPtRefreshRate) == mode.refreshHz else { return nil }
    return reading.isVRR
  }

  // The integer refreshRate accessor truncates 59.94 Hz to 59. Compare the
  // 16.16 reading using the same precision as our CoreGraphics descriptor.
  static func refreshHz(_ fixedPoint: Int32) -> Double {
    DisplayMode.quantizedRefresh(Double(fixedPoint) / 65_536)
  }

  private static let required = [
    #selector(getter: MPRefreshMode.modeNumber), #selector(getter: MPRefreshMode.width),
    #selector(getter: MPRefreshMode.height), #selector(getter: MPRefreshMode.pixelsWide),
    #selector(getter: MPRefreshMode.pixelsHigh), #selector(getter: MPRefreshMode.fixPtRefreshRate),
    #selector(getter: MPRefreshMode.isVRR),
  ]
}
