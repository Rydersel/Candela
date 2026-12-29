import Foundation
import Testing

/// A relaunch that starts inside a post-wake delivery stall (about 13 s) sees its
/// first ping go unanswered. These pin the chain so that never ends in keys that
/// stay off until a manual quit.
@Suite("Relaunching after a watchdog exit")
struct TapRecoveryLaunchTests {
  private let bundle = "/Applications/Candela.app"

  /// The arguments `open` passes to the relaunched app, read back the way the
  /// relaunched process will see them.
  private func appArguments(_ relauncher: [String]) -> [String] {
    guard let index = relauncher.firstIndex(of: "--args") else { return [] }
    return Array(relauncher[(index + 1)...])
  }

  @Test func anOrdinaryLaunchArmsAtOnce() {
    let attempt = TapRecoveryLaunch.attempt(in: [bundle + "/Contents/MacOS/Candela"])
    #expect(attempt == 0)
    #expect(TapRecoveryLaunch.plan(forAttempt: attempt) == .armNow)
  }

  @Test func aFireAfterAConfirmedPingRelaunchesPlainly() {
    let argv = TapRecoveryLaunch.relauncherArguments(
      bundlePath: bundle, thisTapConfirmed: true, processConfirmed: true, attempt: 0, launchedSuspended: false)
    #expect(argv == ["-c", "sleep 2; /usr/bin/open \"$@\"", "candela-relaunch", bundle])
  }

  @Test func theBundlePathTravelsAsAnArgumentNotInsideTheScript() {
    let odd = "/Users/x/Apps/Candela \"beta\"; rm.app"
    let argv = TapRecoveryLaunch.relauncherArguments(bundlePath: odd, thisTapConfirmed: false, processConfirmed: false, attempt: 0, launchedSuspended: false)
    #expect(argv[1] == "sleep 2; /usr/bin/open \"$@\"")
    #expect(argv[3] == odd)
  }

  @Test func aSingleUnconfirmedRelaunchIsDeferredNotDisarmed() {
    let argv = TapRecoveryLaunch.relauncherArguments(
      bundlePath: bundle, thisTapConfirmed: false, processConfirmed: false, attempt: 0, launchedSuspended: false)
    let attempt = TapRecoveryLaunch.attempt(in: ["Candela"] + appArguments(argv))
    #expect(attempt == 1)
    guard case .armAfter(let delay) = TapRecoveryLaunch.plan(forAttempt: attempt) else {
      Issue.record("attempt 1 must re-arm later, never disarm")
      return
    }
    // Longer than the 13 s stall the report measured, so the deferred arm lands
    // after the stall rather than inside it.
    #expect(delay > .seconds(13))
  }

  /// The reported sequence: a fire with a confirmed ping, then a fire inside the
  /// same stall before the relaunched copy saw its first ping.
  @Test func theReportedDoubleFireEndsWithTheTapReArmed() {
    var launchArguments = ["Candela"]
    for confirmed in [true, false] {
      let attempt = TapRecoveryLaunch.attempt(in: launchArguments)
      let argv = TapRecoveryLaunch.relauncherArguments(
        bundlePath: bundle, thisTapConfirmed: confirmed, processConfirmed: confirmed, attempt: attempt, launchedSuspended: false)
      launchArguments = ["Candela"] + appArguments(argv)
    }
    let plan = TapRecoveryLaunch.plan(forAttempt: TapRecoveryLaunch.attempt(in: launchArguments))
    #expect(plan != .armAtNextWake)
  }

  /// The tap is rebuilt at every wake and unlock, and a rebuilt tap starts with
  /// no ping seen. A process whose earlier taps confirmed pings has already
  /// proved the system delivers them, so one slow wake is not a step towards
  /// disarming.
  @Test func aRebuiltTapInAProvenProcessRelaunchesPlainly() {
    let argv = TapRecoveryLaunch.relauncherArguments(
      bundlePath: bundle, thisTapConfirmed: false, processConfirmed: true, attempt: 0, launchedSuspended: false)
    #expect(TapRecoveryLaunch.attempt(in: ["Candela"] + appArguments(argv)) == 0)
  }

  @Test func aConfirmedPingResetsTheChain() {
    let argv = TapRecoveryLaunch.relauncherArguments(
      bundlePath: bundle, thisTapConfirmed: true, processConfirmed: true, attempt: 2, launchedSuspended: false)
    #expect(TapRecoveryLaunch.attempt(in: ["Candela"] + appArguments(argv)) == 0)
  }

  @Test func eachUnconfirmedLaunchWaitsLongerThanTheLast() {
    var previous = Duration.zero
    var attempt = 1
    while case .armAfter(let delay) = TapRecoveryLaunch.plan(forAttempt: attempt) {
      #expect(delay > previous)
      previous = delay
      attempt += 1
    }
  }

  /// Positive control for the deferral: a system that never delivers the ping at
  /// all must stop relaunching, or the app blinks forever.
  @Test func aSystemThatNeverDeliversThePingStopsRelaunching() {
    var launchArguments = ["Candela"]
    var launches = 0
    while TapRecoveryLaunch.plan(forAttempt: TapRecoveryLaunch.attempt(in: launchArguments)) != .armAtNextWake {
      let argv = TapRecoveryLaunch.relauncherArguments(
        bundlePath: bundle, thisTapConfirmed: false, processConfirmed: false,
        attempt: TapRecoveryLaunch.attempt(in: launchArguments), launchedSuspended: false)
      launchArguments = ["Candela"] + appArguments(argv)
      launches += 1
      if launches > 10 { break }
    }
    #expect(launches <= 3)
  }

  /// The chain's end is a hold, never a launch-long disarm: keys come back at
  /// the next wake or unlock without a manual quit.
  @Test func theChainEndsWaitingForAWakeNotDisarmed() {
    let past = TapRecoveryLaunch.armingDelays.count + 1
    #expect(TapRecoveryLaunch.plan(forAttempt: past) == .armAtNextWake)
  }

  @Test func onlyAReturnSignalReleasesAHeldLaunch() {
    let returns: Set<TapDeliveryState.Signal> = [.screensWoke, .unlocked, .sessionActivated]
    for signal in [TapDeliveryState.Signal.screensSlept, .screensWoke, .locked, .unlocked,
                   .sessionResigned, .sessionActivated] {
      #expect(signal.isReturn == returns.contains(signal))
    }
  }

  /// A relaunch made because the tap was released on suspension must start
  /// suspended: the screens are still asleep or locked, and a launch reading can
  /// miss that when a display never reports sleep.
  @Test func aRelaunchOnSuspensionStartsSuspended() {
    let argv = TapRecoveryLaunch.relauncherArguments(
      bundlePath: bundle, thisTapConfirmed: true, processConfirmed: true, attempt: 0,
      launchedSuspended: true)
    let launched = ["Candela"] + appArguments(argv)
    #expect(TapRecoveryLaunch.launchedSuspended(in: launched))
    #expect(TapRecoveryLaunch.attempt(in: launched) == 0)
  }

  @Test func anUnconfirmedRelaunchOnSuspensionCarriesBothArguments() {
    let argv = TapRecoveryLaunch.relauncherArguments(
      bundlePath: bundle, thisTapConfirmed: false, processConfirmed: false, attempt: 1,
      launchedSuspended: true)
    let launched = ["Candela"] + appArguments(argv)
    #expect(TapRecoveryLaunch.launchedSuspended(in: launched))
    #expect(TapRecoveryLaunch.attempt(in: launched) == 2)
    #expect(argv.filter { $0 == "--args" }.count == 1)
  }

  @Test func anOrdinaryLaunchIsNotLaunchedSuspended() {
    #expect(!TapRecoveryLaunch.launchedSuspended(in: ["Candela"]))
  }

  @Test func theFlagShippedIn106ReadsAsTheFirstRecoveryAttempt() {
    #expect(TapRecoveryLaunch.attempt(in: ["Candela", "--skip-media-key-tap"]) == 1)
  }

  @Test func aMalformedAttemptReadsAsAnOrdinaryLaunch() {
    #expect(TapRecoveryLaunch.attempt(in: ["Candela", "--tap-recovery-attempt"]) == 0)
    #expect(TapRecoveryLaunch.attempt(in: ["Candela", "--tap-recovery-attempt", "x"]) == 0)
    #expect(TapRecoveryLaunch.attempt(in: ["Candela", "--tap-recovery-attempt", "-4"]) == 0)
  }
}

extension TapRecoveryLaunchTests {
  @Test func lockOnlyRelaunchDoesNotStrandMixedDisplays() {
    for previous in [TapDeliveryState(locked: true), TapDeliveryState(sessionInactive: true)] {
      let args = TapRecoveryLaunch.relauncherArguments(
        bundlePath: bundle, thisTapConfirmed: false, processConfirmed: false, attempt: 2,
        launchedSuspended: true, suspension: previous)
      let gate = TapDeliveryGate()
      for signal in TapRecoveryLaunch.suspension(in: appArguments(args)) { _ = gate.note(signal) }
      #expect(gate.snapshot.suspended)
      #expect(!gate.snapshot.screensAsleep)
      let returned = TapDeliveryState.Reading(
        session: ["kCGSSessionOnConsoleKey": true], displaysAsleep: [true, false])
      #expect(gate.reconcile(returned, since: gate.snapshot.signalCount) == .resumed)
      #expect(!gate.snapshot.suspended)
    }
  }

  @Test func wakeDuringRelaunchRequiresEvidenceThatScreenSleepEnded() {
    let previous = TapDeliveryState(screensAsleep: true, locked: true)
    let args = TapRecoveryLaunch.relauncherArguments(
      bundlePath: bundle, thisTapConfirmed: false, processConfirmed: false, attempt: 2,
      launchedSuspended: true, suspension: previous)
    let gate = TapDeliveryGate()
    for signal in TapRecoveryLaunch.suspension(in: appArguments(args)) { _ = gate.note(signal) }
    let mixed = TapDeliveryState.Reading(session: ["kCGSSessionOnConsoleKey": true], displaysAsleep: [true, false])
    #expect(gate.reconcile(mixed, since: gate.snapshot.signalCount) == nil)
    #expect(gate.snapshot.screensAsleep)
    let awake = TapDeliveryState.Reading(session: ["kCGSSessionOnConsoleKey": true], displaysAsleep: [false, false])
    #expect(gate.reconcile(awake, since: gate.snapshot.signalCount) == .resumed)
    #expect(awake.activeSession)
    #expect(TapRecoveryLaunch.suspension(in: ["--launched-suspended"]) == [.screensSlept])
    #expect(TapRecoveryLaunch.suspension(in: ["--tap-recovery-attempt", "3"]).isEmpty)
  }

  @Test func aNewLockWinsOverAStaleRetryReading() {
    let gate = TapDeliveryGate()
    let count = gate.snapshot.signalCount
    let awake = TapDeliveryState.Reading(session: ["kCGSSessionOnConsoleKey": true], displaysAsleep: [false])
    _ = gate.note(.locked)
    #expect(gate.reconcile(awake, since: count) == nil)
    #expect(gate.snapshot.locked)
    #expect(!TapDeliveryState.Reading(session: nil, displaysAsleep: [false]).activeSession)
    let invalid = TapDeliveryState.Reading(
      session: ["kCGSSessionOnConsoleKey": true, "CGSSessionScreenIsLocked": "unknown"], displaysAsleep: [false])
    #expect(!invalid.activeSession)
    #expect(gate.reconcile(invalid, since: gate.snapshot.signalCount) == nil)
    #expect(gate.snapshot.locked)
  }

  @MainActor @Test func lockObserverSeedsAnAlreadyLockedLaunchExactlyOnce() {
    let observer = LockStateObserver()
    var locks = 0
    var unlocks = 0
    observer.onLock = { locks += 1 }
    observer.onUnlock = { unlocks += 1 }
    observer.seed(session: ["CGSSessionScreenIsLocked": true])
    observer.seed(session: ["CGSSessionScreenIsLocked": true])
    observer.seed(session: nil)
    #expect(observer.isLocked)
    #expect(locks == 1)
    observer.seed(session: ["kCGSSessionOnConsoleKey": true])
    #expect(!observer.isLocked)
    #expect(unlocks == 1)
  }

  @MainActor @Test func retryNoticeClearsWhenArmedAndPermanentFailuresCannotBecomeRetryable() {
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(), audioDevices: FakeAudio())
    model.noteTapDisarmed(.awaitingWake)
    #expect(model.tapPause == .awaitingWake)
    model.noteTapArmed(.init(watchedKeys: [.brightnessUp], interceptAlternateBrightnessKeys: false))
    #expect(model.tapPause == nil)
    model.noteTapPermanentlyUnavailable()
    model.noteTapDisarmed(.suspended)
    #expect(model.tapPause == .incompatible)
  }
}
