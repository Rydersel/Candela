import AppKit
import CandelaKit
import CoreGraphics
import Foundation
import Testing

/// What one care tick is allowed to cost. The driver runs at up to 10 Hz while
/// a dim is up, with the telemetry gate riding it at its own 60 s cadence.
/// Everything pinned here is about WHERE a reading happens, never what it answers.
@Suite("Care tick cost") @MainActor
struct OledCareTickCostTests {
  /// Not a real display: the transform resolves to nil, which ends the pass
  /// before any capture is issued.
  private static let absentDisplay: CGDirectDisplayID = 0xFFFF_FFFE

  @MainActor private final class ReadCount {
    var reads = 0
  }

  private func enrolled() -> OledCareCoordinator.PerDisplay {
    OledCareCoordinator.PerDisplay(
      engine: IdleDimmingEngine(config: OledDimConfig(
        idleDimSeconds: 600, idleDimBrightness: 0.5, lockDim: false,
        blackoutEnabled: false, blackoutSeconds: 900, unfocusedDimEnabled: false,
        unfocusedDimSeconds: 300, unfocusedDimBrightness: 0.5)),
      unfocusedDimEnabled: false, hoursTracking: true, telemetryEnabled: true,
      windowObservationEnabled: false)
  }

  @Test("Moving the pointer updates hover every batch without refreshing geometry every batch")
  func pointerOnlyMovementKeepsTheWindowFollowInterval() {
    var state = enrolled()
    let start = SuspendingClock.now
    var refreshes: [Int] = []
    for step in 0...10 {
      let point = CGPoint(x: step * 10, y: 5)
      state.updateAdaptiveActivity(.init(
        isFocusedDisplay: true, frontmostPID: 7, pointerPosition: point))
      #expect(state.adaptiveActivity.pointerPosition == point)
      if state.takeNominationRefresh(at: start + .milliseconds(step * 100)) {
        refreshes.append(step)
      }
    }
    #expect(refreshes == [0, 10])
  }

  @Test("A change of app or focused display immediately refreshes window geometry")
  func focusChangesInvalidateGeometry() {
    var state = enrolled()
    let start = SuspendingClock.now
    for (step, activity) in [
      AdaptiveRegionProtection.Activity(isFocusedDisplay: true, frontmostPID: 7, pointerPosition: .zero),
      .init(isFocusedDisplay: true, frontmostPID: 8, pointerPosition: .zero),
      .init(isFocusedDisplay: false, frontmostPID: 8, pointerPosition: .zero),
      .init(isFocusedDisplay: nil, frontmostPID: 8, pointerPosition: .zero),
    ].enumerated() {
      state.updateAdaptiveActivity(activity)
      let refresh = state.takeNominationRefresh(at: start + .milliseconds(step * 100))
      #expect(refresh)
    }
  }

  @Test("Window changes within one app bypass the throttle while typing and scrolling do not")
  func sameAppWindowChangesRefreshGeometry() {
    var state = enrolled()
    let start = SuspendingClock.now
    let activity = AdaptiveRegionProtection.Activity(
      isFocusedDisplay: true, frontmostPID: 7, pointerPosition: .zero)
    state.updateAdaptiveActivity(activity)
    let first = state.takeNominationRefresh(at: start)
    #expect(first)
    func refresh(_ type: NSEvent.EventType, modifiers: NSEvent.ModifierFlags = []) -> Bool {
      state.updateAdaptiveActivity(activity,
        windowChange: OledCareCoordinator.mayChangeWindows(type, modifiers: modifiers))
      return state.takeNominationRefresh(at: start + .milliseconds(100))
    }
    #expect(!refresh(.mouseMoved))
    #expect(!refresh(.scrollWheel))
    #expect(!refresh(.keyDown, modifiers: .shift))
    #expect(refresh(.leftMouseDown))
    #expect(refresh(.leftMouseDragged))
    #expect(refresh(.keyDown, modifiers: .command))
  }

  /// The IOKit power-source copy is read at the 60 s decision point, never on
  /// the tick, which holds only while the throttle runs BEFORE the qualification.
  @Test("The battery read happens once a sampling slot, not once a tick")
  func batteryIsReadOnlyAtTheSamplingSlot() {
    let counter = ReadCount()
    let coordinator = OledCareCoordinator(
      windowList: { _ in [] },
      lowBattery: {
        counter.reads += 1
        return false
      })
    let target = OledTelemetryTarget(panel: Self.absentDisplay, topology: MirrorTopology([]))
    let now = SuspendingClock.now
    var state = enrolled()
    var captures: [OledCareCoordinator.CaptureRequest] = []

    state.lastSampleAt = now - .seconds(5)
    coordinator.updateTelemetry(
      for: "panel", state: &state, dimState: .active, on: target, panelIsAwake: true, at: now,
      into: &captures)
    #expect(counter.reads == 0)
    // The throttle turned the tick away, so the slot it belongs to is untouched.
    #expect(state.lastSampleAt == now - .seconds(5))

    state.lastSampleAt = now - .seconds(61)
    coordinator.updateTelemetry(
      for: "panel", state: &state, dimState: .active, on: target, panelIsAwake: true, at: now,
      into: &captures)
    #expect(counter.reads == 1)
    #expect(state.lastSampleAt == now)
    // The transform gate ends the pass before a capture is queued.
    #expect(captures.isEmpty)
  }

  /// A slot is taken only when both gates pass, so an unqualified display keeps
  /// waiting from its last accepted sample rather than resetting its clock.
  @Test("An unqualified display takes no sampling slot")
  func unqualifiedDisplayKeepsItsSlot() {
    let counter = ReadCount()
    let coordinator = OledCareCoordinator(
      windowList: { _ in [] },
      lowBattery: {
        counter.reads += 1
        return false
      })
    let target = OledTelemetryTarget(panel: Self.absentDisplay, topology: MirrorTopology([]))
    let now = SuspendingClock.now
    var state = enrolled()
    var captures: [OledCareCoordinator.CaptureRequest] = []
    state.lastSampleAt = now - .seconds(61)

    // Asleep: the qualification refuses it after the throttle has let it by.
    coordinator.updateTelemetry(
      for: "panel", state: &state, dimState: .active, on: target, panelIsAwake: false, at: now,
      into: &captures)
    #expect(state.lastSampleAt == now - .seconds(61))
    #expect(counter.reads == 0)

    // Dimmed: refused before the battery is ever consulted.
    coordinator.updateTelemetry(
      for: "panel", state: &state, dimState: .idleDim, on: target, panelIsAwake: true, at: now,
      into: &captures)
    #expect(state.lastSampleAt == now - .seconds(61))
    #expect(counter.reads == 0)
    #expect(captures.isEmpty)
  }

  @Test("Low battery defers all overdue panels without consuming their sampling slots")
  func lowBatteryRetriesOnceAcrossPanelsAndRecovers() {
    let counter = ReadCount()
    let coordinator = OledCareCoordinator(windowList: { _ in [] }, lowBattery: {
      counter.reads += 1
      return counter.reads <= 2
    })
    let target = OledTelemetryTarget(panel: Self.absentDisplay, topology: MirrorTopology([]))
    let other = OledTelemetryTarget(panel: Self.absentDisplay - 1, topology: MirrorTopology([]))
    let start = SuspendingClock.now
    var first = enrolled()
    var second = enrolled()
    first.lastSampleAt = start - .seconds(61)
    var captures: [OledCareCoordinator.CaptureRequest] = []
    func tick(at now: SuspendingClock.Instant) {
      coordinator.updateTelemetry(for: "first", state: &first, dimState: .active,
        on: target, panelIsAwake: true, at: now, into: &captures)
      coordinator.updateTelemetry(for: "second", state: &second, dimState: .active,
        on: other, panelIsAwake: true, at: now, into: &captures)
    }

    for step in 0..<50 { tick(at: start + .milliseconds(100 * step)) }
    #expect(counter.reads == 1)
    tick(at: start + .seconds(5))
    tick(at: start + .milliseconds(9_999))
    #expect(counter.reads == 2)
    #expect(first.lastSampleAt == start - .seconds(61))
    #expect(second.lastSampleAt == nil)

    // A healthy reading never exempts another display from checking power.
    tick(at: start + .seconds(10))
    #expect(counter.reads == 4)
    #expect(first.lastSampleAt == start + .seconds(10))
    #expect(second.lastSampleAt == first.lastSampleAt)
    tick(at: start + .seconds(11))
    #expect(counter.reads == 4)
    #expect(captures.isEmpty)
  }

  /// The fast input-response gate receives no added slack; the slower cadences
  /// explicitly allow coalescing. These values do not bound sampling drift.
  @Test("Tolerance is zero on the fast cadence and a tenth of the slower ones")
  func toleranceFollowsTheCadence() {
    #expect(OledCareCoordinator.sleepTolerance(for: OledCareCadence.fast) == .zero)
    #expect(
      OledCareCoordinator.sleepTolerance(for: OledCareCadence.windowFollow)
        == .milliseconds(100))
    #expect(
      OledCareCoordinator.sleepTolerance(for: OledCareCadence.slow) == .milliseconds(200))
    #expect(OledCareCoordinator.sleepTolerance(for: OledCareCadence.idle) == .seconds(3))
  }

  @Test("Repeated slow-tick deferrals are accumulated before the sampling slot")
  func repeatedDeferralsDoNotPretendToBeOneSixtySecondDeadline() {
    let counter = ReadCount()
    let coordinator = OledCareCoordinator(windowList: { _ in [] }, lowBattery: {
      counter.reads += 1
      return false
    })
    let target = OledTelemetryTarget(panel: Self.absentDisplay, topology: MirrorTopology([]))
    let start = SuspendingClock.now
    var now = start
    var state = enrolled()
    state.lastSampleAt = start
    var captures: [OledCareCoordinator.CaptureRequest] = []
    let deferredInterval = OledCareCadence.slow
      + OledCareCoordinator.sleepTolerance(for: OledCareCadence.slow)

    // Drive the real throttle with an allowed sequence of fully deferred ticks.
    // No wall-clock wait or assumption about what the kernel normally chooses.
    for _ in 0..<27 {
      now += deferredInterval
      coordinator.updateTelemetry(for: "panel", state: &state, dimState: .active,
        on: target, panelIsAwake: true, at: now, into: &captures)
    }
    #expect(counter.reads == 0)
    #expect(state.lastSampleAt == start)
    now += deferredInterval
    coordinator.updateTelemetry(for: "panel", state: &state, dimState: .active,
      on: target, panelIsAwake: true, at: now, into: &captures)
    #expect(counter.reads == 1)
    #expect(state.lastSampleAt == start + .milliseconds(61_600))
  }

  /// A cadence the enum does not name is a cadence nobody has reasoned about,
  /// so it gets the strict answer rather than the nearest neighbour's.
  @Test("An unrecognized interval gets no tolerance")
  func unknownIntervalHasNoTolerance() {
    #expect(OledCareCoordinator.sleepTolerance(for: .milliseconds(250)) == .zero)
    #expect(OledCareCoordinator.sleepTolerance(for: .seconds(7)) == .zero)
  }

  /// Neither half enabled is the cheapest tick there is, and it stays that way.
  @Test("A display with telemetry off reads nothing")
  func telemetryOffReadsNothing() {
    let counter = ReadCount()
    let coordinator = OledCareCoordinator(
      windowList: { _ in [] },
      lowBattery: {
        counter.reads += 1
        return false
      })
    let target = OledTelemetryTarget(panel: Self.absentDisplay, topology: MirrorTopology([]))
    let now = SuspendingClock.now
    var state = enrolled()
    var captures: [OledCareCoordinator.CaptureRequest] = []
    state.telemetryEnabled = false
    state.lastSampleAt = now - .seconds(61)

    coordinator.updateTelemetry(
      for: "panel", state: &state, dimState: .active, on: target, panelIsAwake: true, at: now,
      into: &captures)
    #expect(counter.reads == 0)
    #expect(state.lastSampleAt == now - .seconds(61))
    #expect(captures.isEmpty)
  }
}
