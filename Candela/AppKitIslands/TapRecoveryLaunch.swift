import Foundation

/// The chain of watchdog relaunches whose tap never confirmed a ping.
///
/// A system that never delivers the ping would relaunch forever, so each
/// unconfirmed relaunch waits longer before arming, and the chain ends at the
/// next wake or unlock rather than a timer. It must not end at the first link:
/// a post-wake delivery stall outlasts the relaunch delay.
enum TapRecoveryLaunch {
  enum Plan: Equatable, Sendable {
    case armNow
    case armAfter(Duration)
    /// No timed retry: arm at the next wake, unlock or session switch back.
    case armAtNextWake
  }

  static let attemptArgument = "--tap-recovery-attempt"
  /// The previous process released its tap on suspension and relaunched; the
  /// screens are still asleep or locked.
  static let launchedSuspendedArgument = "--launched-suspended"
  /// Older builds relaunched with this and disarmed at once. An update can land
  /// between the exit and the relaunch, so it counts as the first attempt.
  static let legacyArgument = "--skip-media-key-tap"

  /// Indexed by attempt - 1; past the end, the launch waits for a wake.
  static let armingDelays: [Duration] = [.seconds(30), .seconds(120)]

  static func attempt(in arguments: [String]) -> Int {
    if let index = arguments.firstIndex(of: attemptArgument),
       index + 1 < arguments.count,
       let value = Int(arguments[index + 1]), value > 0 {
      return value
    }
    return arguments.contains(legacyArgument) ? 1 : 0
  }

  static func plan(forAttempt attempt: Int) -> Plan {
    guard attempt > 0 else { return .armNow }
    return attempt <= armingDelays.count ? .armAfter(armingDelays[attempt - 1]) : .armAtNextWake
  }

  /// The `/bin/sh` argument vector for the detached relauncher. The bundle path
  /// travels as `$1` so no quoting in it can reach the script.
  /// `thisTapConfirmed` alone is not enough: the tap is rebuilt at every resume
  /// and starts with no ping seen, so `processConfirmed` carries the proof from
  /// earlier taps in the same process.
  static func relauncherArguments(
    bundlePath: String, thisTapConfirmed: Bool, processConfirmed: Bool, attempt: Int,
    launchedSuspended: Bool, suspension: TapDeliveryState? = nil
  ) -> [String] {
    let pingConfirmed = thisTapConfirmed || processConfirmed
    var appArguments: [String] = []
    // A confirmed ping proves this system delivers it, so the next launch starts
    // a fresh chain.
    if !pingConfirmed { appArguments += [attemptArgument, String(attempt + 1)] }
    if launchedSuspended {
      appArguments.append(launchedSuspendedArgument)
      if let suspension {
        if suspension.screensAsleep { appArguments.append("--tap-screens-asleep") }
        if suspension.locked { appArguments.append("--tap-locked") }
        if suspension.sessionInactive { appArguments.append("--tap-inactive") }
      }
    }
    var arguments = ["-c", "sleep 2; /usr/bin/open \"$@\"", "candela-relaunch", bundlePath]
    if !appArguments.isEmpty { arguments += ["--args"] + appArguments }
    return arguments
  }

  /// A lock or session change alone does not imply display sleep. A false
  /// sleep flag would strand a mixed-display setup after unlock.
  static func suspension(in arguments: [String]) -> [TapDeliveryState.Signal] {
    guard launchedSuspended(in: arguments) else { return [] }
    var signals: [TapDeliveryState.Signal] = []
    if arguments.contains("--tap-screens-asleep") { signals.append(.screensSlept) }
    if arguments.contains("--tap-locked") { signals.append(.locked) }
    if arguments.contains("--tap-inactive") { signals.append(.sessionResigned) }
    // A previous version passed only --launched-suspended.
    return signals.isEmpty ? [.screensSlept] : signals
  }

  static func launchedSuspended(in arguments: [String]) -> Bool {
    arguments.contains(launchedSuspendedArgument)
  }
}
