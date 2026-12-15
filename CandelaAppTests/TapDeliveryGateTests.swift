import AppKit
import Foundation
import Testing

/// [MEASURED 2026-12-15] A watchdog ping posted while the screens slept or the
/// screen was locked was dropped, never delivered late: one sat 60 s, another
/// 44 s. While delivery is suspended the watchdog is blind, so the active tap is
/// released rather than left unguarded, and re-armed when delivery resumes.
@Suite("When the media-key tap may run")
struct TapDeliveryGateTests {
  private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

  @Test func aFreshGateIsOpenAndSettled() {
    let state = TapDeliveryState()
    #expect(!state.suspended)
    #expect(state.settled(at: t0))
  }

  @Test func screenSleepSuspendsAndWakeResumes() {
    var state = TapDeliveryState()
    #expect(state.note(.screensSlept, at: t0) == .suspended)
    #expect(state.note(.screensWoke, at: t0.addingTimeInterval(60)) == .resumed)
    #expect(state.resumedAt == t0.addingTimeInterval(60))
  }

  @Test func wakingIntoTheLockScreenStaysSuspendedUntilUnlock() {
    var state = TapDeliveryState()
    state.note(.screensSlept, at: t0)
    #expect(state.note(.locked, at: t0.addingTimeInterval(1)) == nil)
    #expect(state.note(.screensWoke, at: t0.addingTimeInterval(60)) == nil)
    #expect(state.suspended)
    #expect(state.note(.unlocked, at: t0.addingTimeInterval(75)) == .resumed)
    #expect(state.resumedAt == t0.addingTimeInterval(75))
  }

  @Test func aSwitchedOutSessionSuspends() {
    var state = TapDeliveryState()
    #expect(state.note(.sessionResigned, at: t0) == .suspended)
    #expect(state.note(.sessionActivated, at: t0.addingTimeInterval(30)) == .resumed)
  }

  @Test func aRepeatedWakeWhileOpenChangesNothing() {
    var state = TapDeliveryState()
    state.note(.screensSlept, at: t0)
    state.note(.screensWoke, at: t0.addingTimeInterval(10))
    #expect(state.note(.screensWoke, at: t0.addingTimeInterval(500)) == nil)
    #expect(state.resumedAt == t0.addingTimeInterval(10))
  }

  @Test func pingsWaitOutTheGraceAfterUnlock() {
    var state = TapDeliveryState(locked: true)
    #expect(!state.settled(at: t0))
    state.note(.unlocked, at: t0)
    #expect(!state.settled(at: t0.addingTimeInterval(1)))
    #expect(state.settled(at: t0.addingTimeInterval(TapDeliveryState.resumeGrace)))
  }

  /// The grace is a window in which a live tap goes unguarded by the ping. A
  /// wedge formed in it clears only once the grace and the 5 s ping deadline
  /// have both run, so the grace may not grow past a few seconds' slack.
  @Test func theUnguardedWindowAfterResumeStaysShort() {
    #expect(TapDeliveryState.resumeGrace <= 12)
    #expect(TapDeliveryState.resumeGrace >= 2)
  }

  // MARK: Releasing the tap on suspension

  /// Input can wedge seconds before a suspension (a lid closed on a frozen Mac).
  /// Releasing the tap does not clear an established wedge, so an unanswered
  /// ping at release must end in process death, never a quiet release.
  @Test func aReleaseWithAPingOutstandingRelaunches() {
    #expect(TapDeliveryState.onSuspension(pingConfirmed: true, pingOutstanding: true) == .relaunch)
  }

  /// A tap rebuilt at a resume posts nothing during the grace, so "nothing
  /// outstanding" there proves nothing: a wedge formed in the grace looks the
  /// same. Only a tap that has had a ping answered may release quietly.
  @Test func aReleaseBeforeTheTapEverConfirmedAPingRelaunches() {
    #expect(TapDeliveryState.onSuspension(pingConfirmed: false, pingOutstanding: false) == .relaunch)
  }

  @Test func aReleaseAfterAnAnsweredPingWithNothingOutstandingIsQuiet() {
    #expect(TapDeliveryState.onSuspension(pingConfirmed: true, pingOutstanding: false) == .releaseQuietly)
  }

  // MARK: Reconcile: a missed notification must not strand the gate

  @Test func anUnknownReadingKeepsWhatTheNotificationsSet() {
    var state = TapDeliveryState()
    state.note(.screensSlept, at: t0)
    state.note(.locked, at: t0)
    #expect(state.reconcile(screensAsleep: nil, locked: nil, sessionInactive: nil, at: t0) == nil)
    #expect(state.screensAsleep && state.locked)
  }

  // MARK: Readings: only positive evidence may clear a flag

  /// [MEASURED 2026-12-15] The session dictionary carries the lock key only while
  /// locked; unlocked, it is absent.
  @Test func aReadableSessionWithoutTheLockKeyIsUnlocked() {
    let reading = TapDeliveryState.Reading(
      session: ["kCGSSessionOnConsoleKey": true], displaysAsleep: [false])
    #expect(reading.locked == false)
    #expect(reading.sessionInactive == false)
  }

  @Test func aLockedSessionReadsLocked() {
    let reading = TapDeliveryState.Reading(
      session: ["CGSSessionScreenIsLocked": true, "kCGSSessionOnConsoleKey": true], displaysAsleep: [true])
    #expect(reading.locked == true)
  }

  @Test func aSwitchedOutSessionReadsInactive() {
    let reading = TapDeliveryState.Reading(
      session: ["kCGSSessionOnConsoleKey": false], displaysAsleep: [false])
    #expect(reading.sessionInactive == true)
  }

  @Test func anUnreadableSessionIsUnknownNotUnlocked() {
    let reading = TapDeliveryState.Reading(session: nil, displaysAsleep: [false])
    #expect(reading.locked == nil)
    #expect(reading.sessionInactive == nil)
  }

  @Test func screensReadAsleepOnlyWhenEveryDisplayIs() {
    #expect(TapDeliveryState.Reading(session: [:], displaysAsleep: [true, true]).screensAsleep == true)
    #expect(TapDeliveryState.Reading(session: [:], displaysAsleep: [false, false]).screensAsleep == false)
  }

  /// A virtual or wireless display may not report sleep at all, so a mixed
  /// reading proves nothing either way.
  @Test func aMixedOrEmptyDisplayReadingIsUnknown() {
    #expect(TapDeliveryState.Reading(session: [:], displaysAsleep: [true, false]).screensAsleep == nil)
    #expect(TapDeliveryState.Reading(session: [:], displaysAsleep: []).screensAsleep == nil)
  }

  /// The case a fail-open reconcile got wrong: display sleep with a display that
  /// never reports asleep must not reopen the gate.
  @Test func displaySleepWithAnAwakeReportingVirtualDisplayStaysSuspended() {
    var state = TapDeliveryState()
    state.note(.screensSlept, at: t0)
    let reading = TapDeliveryState.Reading(
      session: ["kCGSSessionOnConsoleKey": true], displaysAsleep: [true, true, false])
    #expect(state.reconcile(reading, at: t0.addingTimeInterval(5)) == nil)
    #expect(state.suspended)
  }

  @Test func aMissedUnlockIsRepairedByReconcile() {
    var state = TapDeliveryState(locked: true)
    let change = state.reconcile(
      screensAsleep: false, locked: false, sessionInactive: false, at: t0)
    #expect(change == .resumed)
    #expect(!state.suspended)
    #expect(state.resumedAt == t0)
  }

  @Test func aReconcileThatAgreesChangesNothing() {
    var state = TapDeliveryState(locked: true)
    #expect(state.reconcile(screensAsleep: false, locked: true, sessionInactive: false, at: t0) == nil)
    #expect(state.resumedAt == nil)
  }

  @Test func aReconcileCanSuspendToo() {
    var state = TapDeliveryState()
    #expect(state.reconcile(screensAsleep: false, locked: true, sessionInactive: false, at: t0) == .suspended)
  }

  // MARK: The notifications that drive it

  @MainActor
  @Test func eachWorkspaceNotificationDrivesItsOwnSignal() {
    let table = Dictionary(uniqueKeysWithValues: StatusItemController.tapDeliverySignals.map {
      ($0.name.rawValue, $0.signal)
    })
    #expect(table[NSWorkspace.screensDidSleepNotification.rawValue] == .screensSlept)
    #expect(table[NSWorkspace.screensDidWakeNotification.rawValue] == .screensWoke)
    #expect(table[NSWorkspace.sessionDidResignActiveNotification.rawValue] == .sessionResigned)
    #expect(table[NSWorkspace.sessionDidBecomeActiveNotification.rawValue] == .sessionActivated)
    #expect(table["com.apple.screenIsLocked"] == .locked)
    #expect(table["com.apple.screenIsUnlocked"] == .unlocked)
    #expect(table.count == 6)
  }

  /// Every signal that suspends has a partner that resumes, or a gate fed by
  /// the table could suspend for good.
  @MainActor
  @Test func everySuspendingSignalInTheTableHasAResumingPartner() {
    let signals = Set(StatusItemController.tapDeliverySignals.map(\.signal))
    for (down, up) in [(TapDeliveryState.Signal.screensSlept, TapDeliveryState.Signal.screensWoke),
                       (.locked, .unlocked), (.sessionResigned, .sessionActivated)] {
      #expect(signals.contains(down) == signals.contains(up))
    }
  }
}
