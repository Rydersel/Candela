import CoreGraphics
import os

/// A picker row can stand for several desktop-usable CoreGraphics handles.
/// Remember only a different handle seen running for that exact row. Nothing
/// persists, and no caller gets a second attempt or a substitute size or rate.
struct PublishedModeTwins: Sendable {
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
