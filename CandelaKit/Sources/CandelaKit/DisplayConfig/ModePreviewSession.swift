import CoreGraphics
import Foundation
import os

/// The applied-but-unresolved preview a UI renders, and the value an answer
/// carries back so it can only ever resolve the preview it was given for.
public struct PreviewedMode: Sendable, Equatable {
  public let displayID: CGDirectDisplayID
  public let mode: DisplayMode
  /// Latest evidence of a commit that did not achieve its request. A verified
  /// late landing can clear an initial framebuffer mismatch.
  /// Answers still match by display and mode, so an older caption cannot block
  /// a revert or bypass recovery-only confirmation.
  public let unhonouredCommit: DisplayConfigError.UnhonouredCommit?

  public init(
    displayID: CGDirectDisplayID,
    mode: DisplayMode,
    unhonouredCommit: DisplayConfigError.UnhonouredCommit? = nil
  ) {
    self.displayID = displayID
    self.mode = mode
    self.unhonouredCommit = unhonouredCommit
  }
}

/// Preview, confirm, commit, with a countdown that defaults to revert.
///
/// A mode can leave a display unreadable, and then nobody can click "Keep", so
/// the safe outcome is the one that happens when nobody answers.
/// `.preview` scope is a second backstop: `kCGConfigureForAppOnly` reverts if
/// the app dies. Guarded session previews must instead arm an independent
/// recovery process first. An actor because the countdown and the answer race.
///
/// Invariants the safety argument rests on:
/// - No preview begins until the fallback mode has been read.
/// - A recovery can only become keepable after an initial framebuffer
///   mismatch is verified on recheck. Guarded previews retain their
///   original deadline even when the requested mode appears late.
/// - A preview stays outstanding until a resolution succeeds, which is why every
///   guard asks "is a preview applied?" and never "was an answer given?". A
///   throw never invalidates the fallback: a refusal left the display alone, and
///   an unhonoured commit moved it without touching the pre-preview mode.
public actor ModePreviewSession {
  /// One value so no path can pair one preview's display ID with another's
  /// fallback mode.
  private struct OutstandingPreview {
    let displayID: CGDirectDisplayID
    /// Captured before the preview was applied. Survives failed resolutions.
    let previousMode: DisplayMode
    let previewedMode: DisplayMode
    /// The fallback must not follow a reused display ID onto new hardware.
    let displayIdentity: DisplayConfigIdentity
    /// Updated only after a committed failure; precommit refusals move nothing.
    var unhonouredCommit: DisplayConfigError.UnhonouredCommit?
    var selection: PublishedModeSelection?
    var awaitingFramebuffer = false
    var hasScanout = false
  }

  private let configurator: any DisplayConfiguring
  private let countdownSeconds: Int
  private let protection: ModePreviewProtection?
  private var guarded: (change: ProtectedSwitch, watch: any ModeWatch)?
  private var reverting = false
  private var staging = false
  public private(set) var lastProtection: String?

  private var outstanding: OutstandingPreview?
  private var countdown = PreviewCountdown()
  private var lastOutcome: PreviewOutcome?

  /// Survives expiry so the report can describe the final read even after
  /// the actor has restored the original mode. Each new preview starts fresh.
  public struct RecoveryCheck: Sendable {
    public let number: Int
    public let achieved: DisplayMode?
    public let timing: ScanoutTiming?
    public let verified: Bool
  }
  public private(set) var latestRecoveryCheck: RecoveryCheck?

  /// Thirty seconds, matching `MirrorPreviewSession`. Fifteen was not long
  /// enough to find and read a confirmation on a display whose text just halved.
  public init(configurator: any DisplayConfiguring, countdownSeconds: Int = 30,
              protection: ModePreviewProtection? = nil) {
    self.protection = protection
    self.configurator = configurator
    self.countdownSeconds = countdownSeconds
  }

  public var secondsRemaining: Int { countdown.remaining }

  /// True while a preview is applied and unresolved, including after a
  /// resolution that threw. `revert()` is worth calling exactly while it holds.
  public var hasOutstandingPreview: Bool { outstanding != nil }

  /// What is applied and unresolved. A UI rebuilds its state from this.
  public var previewedMode: PreviewedMode? {
    outstanding.map {
      PreviewedMode(
        displayID: $0.displayID, mode: $0.previewedMode, unhonouredCommit: $0.unhonouredCommit
      )
    }
  }

  /// Reported rather than inferred: a failed expiry disarms the countdown
  /// while a failed commit leaves it armed.
  public var isCountingDown: Bool { countdown.isArmed && outstanding != nil }

  /// The display is gone: drop the preview without applying anything.
  ///
  /// `begin()` on another display refuses when it cannot revert an outstanding
  /// preview, so one departed display would otherwise wedge mode switching for
  /// every other display. Stop recovery so a reused ID cannot inherit it.
  @discardableResult
  public func discard(displayID: CGDirectDisplayID) -> Bool {
    guard outstanding?.displayID == displayID else { return false }
    guarded?.watch.stop()
    guarded = nil
    outstanding = nil
    countdown.disarm()
    lastOutcome = .reverted
    return true
  }

  public func begin(
    mode: DisplayMode, on displayID: CGDirectDisplayID, allowProtection: Bool = true
  ) -> Result<Void, DisplayConfigError> {
    lastProtection = nil
    if let outstanding, !displayStillMatches(outstanding.displayID, identity: outstanding.displayIdentity) {
      discard(displayID: outstanding.displayID)
      lastOutcome = .stale
      // A request for the same display ID was composed for hardware that is no
      // longer there. One for another display is still valid, and failing it
      // would only cost a second pick.
      if outstanding.displayID == displayID {
        return .failure(DisplayConfigError(cgErrorCode: CGError.invalidOperation.rawValue))
      }
    }
    // An unknown identity would make every later identity check pass, so a
    // fallback could follow a reused display ID onto other hardware.
    guard let displayIdentity = outstanding?.displayID == displayID
      ? outstanding?.displayIdentity
      : configurator.displays().first(where: { $0.id == displayID })?.identity
    else {
      return .failure(DisplayConfigError(cgErrorCode: CGError.invalidOperation.rawValue))
    }
    // Capture the requested display's identity before reverting. A revert
    // can clear the only record that the ID belonged to another panel.
    if guarded != nil {
      if case let .failed(error) = revertOutstanding() { return .failure(error) }
    }
    let previous: DisplayMode

    if let outstanding {
      if outstanding.displayID == displayID {
        // Keep the ORIGINAL fallback: the mode on screen is the unconfirmed
        // preview, which is never safe to fall back to.
        previous = outstanding.previousMode
      } else {
        // End a live preview on another display first, or its fallback gets
        // retargeted here and that display is left in preview with no
        // countdown. Refuse if the revert fails rather than strand it.
        //
        // That error describes the OTHER display; `DisplayConfigError` carries no
        // display ID, and widening it would touch every caller.
        if case let .failed(error) = revertOutstanding() { return .failure(error) }
        guard let read = configurator.modeForRestoration(for: displayID) else {
          return .failure(DisplayConfigError(cgErrorCode: CGError.failure.rawValue))
        }
        previous = read
      }
    } else {
      // Capture before applying: revert restores this exact mode, not
      // whatever macOS considers the default.
      guard let read = configurator.modeForRestoration(for: displayID) else {
        // No readable mode means no way back, so refuse the preview.
        return .failure(DisplayConfigError(cgErrorCode: CGError.failure.rawValue))
      }
      previous = read
    }

    var unhonoured: DisplayConfigError.UnhonouredCommit?
    var selection: PublishedModeSelection?
    guard displayStillMatches(displayID, identity: displayIdentity) else {
      discard(displayID: displayID)
      lastOutcome = .stale
      return .failure(DisplayConfigError(cgErrorCode: CGError.invalidOperation.rawValue))
    }
    var protectionForApply: (change: ProtectedSwitch, watch: any ModeWatch)?
    if outstanding == nil, allowProtection, let protection,
       let change = ProtectedSwitch(display: displayID, identity: displayIdentity, original: previous,
                                    target: mode, using: configurator) {
      if let watch = protection.arm(change) {
        guard watch.isRunning, change.live(in: configurator) == previous else {
          watch.stop()
          return .failure(DisplayConfigError(cgErrorCode: CGError.invalidOperation.rawValue))
        }
        protectionForApply = (change, watch)
        lastProtection = "guarded session"
      } else {
        lastProtection = "temporary preview, recovery helper unavailable"
      }
    }
    do {
      let scope: DisplayConfigScope = protectionForApply == nil ? .preview : .session
      selection = try configurator.apply(mode, to: displayID, scope: scope, matchingVariableRefresh: nil)
      if let change = protectionForApply?.change, change.live(in: configurator) != mode {
        throw DisplayConfigError(unhonouredCommit: .init(
          requested: mode, achieved: configurator.achievedMode(for: displayID), selection: selection))
      }
    } catch let error as DisplayConfigError {
      // A commit the display did not honour is not a refusal: the display is on a
      // mode nobody picked, and failing here would leave it there with no
      // countdown. So it is captured like a success; the fallback read before the
      // apply is still the way back, and the countdown takes it.
      guard let commit = error.unhonouredCommit else {
        protectionForApply?.watch.stop()
        return .failure(error)
      }
      unhonoured = commit
      guard displayStillMatches(displayID, identity: displayIdentity) else {
        discard(displayID: displayID)
        lastOutcome = .stale
        return .failure(error)
      }
      if commit.scanoutTiming != nil {
        // A confirmed controller mismatch needs no visual vote. Try the
        // captured fallback now; a failed restore keeps the countdown below.
        do {
          try configurator.restore(previous, to: displayID, scope: .session)
          guard displayStillMatches(displayID, identity: displayIdentity) else {
            discard(displayID: displayID)
            lastOutcome = .stale
            return .failure(error)
          }
          protectionForApply?.watch.stop()
          outstanding = nil
          countdown.disarm()
          lastOutcome = .reverted
          return .failure(DisplayConfigError(unhonouredCommit: .init(
            requested: commit.requested, achieved: commit.achieved,
            scanoutTiming: commit.scanoutTiming, fallbackRestored: true)))
        } catch {
          // Retain the original failure and fallback for recovery and retry.
        }
      }
    } catch {
      return .failure(DisplayConfigError(cgErrorCode: -1))
    }
    guard displayStillMatches(displayID, identity: displayIdentity) else {
      discard(displayID: displayID)
      lastOutcome = .stale
      return .failure(DisplayConfigError(cgErrorCode: CGError.invalidOperation.rawValue))
    }
    guarded = protectionForApply
    reverting = false
    staging = false
    // Only the exact original framebuffer, observed again after the direct
    // request settled, permits the one alternative path. No timer, failed
    // Keep, unknown mode or controller mismatch can initiate another write.
    if let guarded, let commit = unhonoured,
       commit.scanoutTiming == nil, commit.achieved == previous,
       let bridge = guarded.change.bridge,
       guarded.change.live(in: configurator) == previous, guarded.watch.stage(true) {
      staging = true
      lastProtection = "guarded session via 3008 × 1692 at 60 Hz"
      do {
        guard guarded.watch.isRunning, guarded.change.live(in: configurator) == previous else {
          throw DisplayConfigError(cgErrorCode: CGError.invalidOperation.rawValue)
        }
        try configurator.apply(bridge, to: displayID, scope: .session)
        guard guarded.watch.isRunning, guarded.change.live(in: configurator) == bridge else {
          throw DisplayConfigError(cgErrorCode: CGError.cannotComplete.rawValue)
        }
        selection = try configurator.apply(mode, to: displayID, scope: .session, matchingVariableRefresh: nil)
        guard guarded.change.live(in: configurator) == mode, guarded.watch.stage(false) else {
          throw DisplayConfigError(cgErrorCode: CGError.cannotComplete.rawValue)
        }
        staging = false
        unhonoured = nil
      } catch {
        // Never return a keepable preview of the intermediate. Attempt
        // recovery now and retain the original countdown if it fails.
        let failure = DisplayConfigError(unhonouredCommit: .init(
          requested: mode, achieved: configurator.achievedMode(for: displayID), selection: commit.selection))
        outstanding = OutstandingPreview(displayID: displayID, previousMode: previous,
          previewedMode: mode, displayIdentity: displayIdentity, unhonouredCommit: failure.unhonouredCommit)
        countdown.arm(seconds: countdownSeconds)
        latestRecoveryCheck = nil
        if case .failed = revertOutstanding() { return .success(()) }
        return .failure(failure)
      }
    }
    // Retain the requested mode to match answers, even when recovery is the
    // only available action.
    outstanding = OutstandingPreview(
      displayID: displayID, previousMode: previous, previewedMode: mode,
      displayIdentity: displayIdentity,
      unhonouredCommit: unhonoured,
      selection: selection ?? unhonoured?.selection,
      awaitingFramebuffer: unhonoured != nil && unhonoured?.scanoutTiming == nil
        && ModeApplyVerification.verdict(requested: mode, achieved: unhonoured?.achieved,
                                         selection: unhonoured?.selection) == .unhonoured,
      hasScanout: unhonoured?.hadScanout == true ||
        (unhonoured != nil && configurator.scanoutTiming(for: displayID) != nil)
    )
    latestRecoveryCheck = nil
    // Cleared here, not on entry: a begin() that fails establishes nothing, so
    // the last thing that really happened to the display stays the last outcome.
    lastOutcome = nil
    countdown.arm(seconds: countdownSeconds)
    return .success(())
  }

  /// Keep the original safe target when an unattended apply and its immediate
  /// rollback both failed. It is recovery-only and cannot replace a live preview.
  @discardableResult
  public func retainRecovery(
    after commit: DisplayConfigError.UnhonouredCommit, previousMode: DisplayMode,
    on displayID: CGDirectDisplayID, identity: DisplayConfigIdentity
  ) -> Bool {
    guard outstanding == nil,
          configurator.displays().contains(where: { $0.id == displayID && $0.identity == identity })
    else { return false }
    outstanding = OutstandingPreview(
      displayID: displayID, previousMode: previousMode, previewedMode: commit.requested,
      displayIdentity: identity, unhonouredCommit: commit)
    latestRecoveryCheck = nil
    lastOutcome = nil
    countdown.arm(seconds: countdownSeconds)
    return true
  }

  /// Commits the preview the caller was looking at.
  ///
  /// `answered` is the `PreviewedMode` that was rendered. If a second selection
  /// landed since, the answer is stale: committing would make a mode the user
  /// never saw permanent at session scope while reporting success.
  public func confirm(_ answered: PreviewedMode) -> PreviewOutcome {
    guard let outstanding else {
      // Nothing applied: repeat the last outcome rather than invent a
      // reversion. Never begun reports reverted, since nothing is kept.
      return lastOutcome ?? .reverted
    }
    guard matches(answered, outstanding) else { return .stale }
    if let commit = outstanding.unhonouredCommit {
      let failure = PreviewOutcome.failed(DisplayConfigError(unhonouredCommit: commit))
      lastOutcome = failure
      return failure
    }
    guard answered.unhonouredCommit == nil, !reverting else { return .stale }
    return resolve(
      applying: outstanding.previewedMode, to: outstanding.displayID, success: .committed,
      restoring: false
    )
  }

  /// Safe to retry for the same preview. Failed attempts preserve the original
  /// fallback, even when the display committed a different mode.
  public func revert(_ answered: PreviewedMode) -> PreviewOutcome {
    guard let outstanding else { return lastOutcome ?? .reverted }
    guard matches(answered, outstanding) else { return .stale }
    return revertOutstanding()
  }

  /// Call once per second. Returns nil while the countdown runs, and the
  /// outcome when it expires.
  public func tick() -> PreviewOutcome? {
    guard let current = outstanding, countdown.isArmed else { return nil }
    if let guarded, !guarded.watch.isRunning { return revertOutstanding() }
    if let guarded, current.unhonouredCommit == nil, !reverting {
      let live = guarded.change.live(in: configurator)
      if live != current.previewedMode {
        latestRecoveryCheck = nil
        outstanding?.unhonouredCommit = .init(requested: current.previewedMode, achieved: live,
                                              selection: current.selection)
        outstanding?.awaitingFramebuffer = true
      }
    }
    let expired = countdown.tick()
    // Screen notifications can all arrive before readback settles. Use the
    // existing clock for two early reads, then the final check at expiry.
    // Only a verified late change can restart the confirmation window.
    if current.awaitingFramebuffer && !(expired && guarded != nil) {
      let elapsed = countdownSeconds - countdown.remaining
      if expired || elapsed == 1 || elapsed == 3 {
        if recheckRecovery(on: current.displayID) { return nil }
      }
    }
    return expired ? revertOutstanding() : nil
  }

  /// Only a late initial apply can become a normal preview. A failed Keep,
  /// failed restore, or timing mismatch must retain the original way back.
  @discardableResult
  public func recheckRecovery(on displayID: CGDirectDisplayID) -> Bool {
    guard let item = outstanding, item.displayID == displayID, item.awaitingFramebuffer,
          let commit = item.unhonouredCommit, commit.scanoutTiming == nil,
          displayStillMatches(displayID, identity: item.displayIdentity) else { return false }
    let mode = item.previewedMode
    let achieved = configurator.achievedMode(for: displayID)
    let timing = configurator.scanoutTiming(for: displayID)
    if timing != nil { outstanding?.hasScanout = true }
    let matches = ModeApplyVerification.verdict(requested: mode, achieved: achieved, selection: commit.selection) == .honoured
    // Revealed modes are staged by ID. A different handle with identical
    // geometry cannot authorize Keep, just as on the initial apply.
    let sameHandle = !mode.isRevealed || achieved?.ioModeID == mode.ioModeID
    let exactWhenGuarded = guarded == nil || achieved == mode
    let verified = matches && sameHandle && exactWhenGuarded && (timing == nil ? !item.hasScanout : ScanoutVerification.verdict(
      requested: mode, nativePixels: configurator.nativePixels(for: displayID), timing: timing) == .verified)
    guard displayStillMatches(displayID, identity: item.displayIdentity) else { return false }
    func geometry(_ value: DisplayMode) -> String {
      "\(value.logicalWidth)x\(value.logicalHeight) px\(value.pixelWidth)x\(value.pixelHeight) @\(value.refreshHz)Hz"
    }
    let details = "requested \(geometry(mode)), reports \(achieved.map(geometry) ?? "nothing"), "
      + "timing \(timing?.diagnosticDescription ?? "unreadable"), verified \(verified)"
    Logger(subsystem: "com.rydersel.Candela", category: "topology").notice(
      "Resolution recheck on display \(displayID): \(details, privacy: .public)")
    latestRecoveryCheck = RecoveryCheck(
      number: (latestRecoveryCheck?.number ?? 0) + 1, achieved: achieved, timing: timing, verified: verified)
    if verified {
      outstanding?.unhonouredCommit = nil
      outstanding?.awaitingFramebuffer = false
      // The independent rescue deadline does not restart after a late read.
      if guarded == nil { countdown.arm(seconds: countdownSeconds) }
      lastOutcome = nil
    } else {
      outstanding?.unhonouredCommit = .init(
        requested: mode, achieved: achieved, hadScanout: item.hasScanout || timing != nil,
        selection: commit.selection)
    }
    return verified
  }

  // MARK: - Private

  /// The expiry and the cross-display hand-off skip the intent check: they are
  /// the session's own decisions, not a person's answer. Only answers go stale.
  private func revertOutstanding() -> PreviewOutcome {
    guard let outstanding else { return lastOutcome ?? .reverted }
    // Even a refusal before the restore commits must not turn a requested
    // revert into a Keep offer on a later display notification.
    self.outstanding?.awaitingFramebuffer = false
    if guarded != nil { reverting = true }
    return resolve(
      applying: outstanding.previousMode, to: outstanding.displayID, success: .reverted,
      restoring: true
    )
  }

  private func displayStillMatches(_ displayID: CGDirectDisplayID, identity: DisplayConfigIdentity?) -> Bool {
    guard let identity else { return false }
    return configurator.displays().contains {
      $0.id == displayID && $0.identity == identity
    }
  }

  private func matches(_ answered: PreviewedMode, _ outstanding: OutstandingPreview) -> Bool {
    answered.displayID == outstanding.displayID && answered.mode == outstanding.previewedMode
  }

  /// Only success clears the outstanding preview. A refusal moved nothing, and an
  /// unhonoured commit moved the display to a third mode without touching the
  /// record of the pre-preview mode, so session state is kept in both cases.
  ///
  /// A failed commit leaves the countdown armed on purpose, so a mode that
  /// could not be made permanent still falls back to one the user can see.
  private func resolve(
    applying mode: DisplayMode, to displayID: CGDirectDisplayID,
    success: PreviewOutcome, restoring: Bool
  ) -> PreviewOutcome {
    let displayIdentity = outstanding?.displayIdentity
    if let outstanding, !displayStillMatches(displayID, identity: displayIdentity) {
      discard(displayID: outstanding.displayID)
      lastOutcome = .stale
      return .stale
    }
    do {
      if let guarded {
        let change = guarded.change
        if restoring {
          guard let live = change.live(in: configurator) else {
            throw DisplayConfigError(cgErrorCode: CGError.cannotComplete.rawValue)
          }
          if live != change.target && live != change.original && !(staging && live == change.bridge) {
            discard(displayID: displayID)
            lastOutcome = .stale
            return .stale
          }
          guard change.live(in: configurator) == live else {
            throw DisplayConfigError(cgErrorCode: CGError.cannotComplete.rawValue)
          }
          if live != change.original {
            try configurator.restore(change.original, to: displayID, scope: .session)
          }
          guard change.live(in: configurator) == change.original else {
            throw DisplayConfigError(unhonouredCommit: .init(
              requested: change.original, achieved: configurator.achievedMode(for: displayID)))
          }
          guarded.watch.stop()
        } else {
          // The mode already belongs to the session. Keep must never replay a
          // mode that disappeared before the person could inspect it.
          guard change.canKeep(in: configurator), guarded.watch.keep() else {
            throw DisplayConfigError(unhonouredCommit: .init(
              requested: mode, achieved: configurator.achievedMode(for: displayID),
              selection: outstanding?.selection))
          }
        }
        self.guarded = nil
      } else if restoring {
        try configurator.restore(mode, to: displayID, scope: .session)
      } else {
        // A late match can disappear before the user sees it. Compare the
        // two live readings, since one picker row can represent two modes.
        if let check = latestRecoveryCheck, check.verified {
          let live = configurator.achievedMode(for: displayID)
          guard live == check.achieved else {
            throw DisplayConfigError(unhonouredCommit: .init(
              requested: mode, achieved: live, hadScanout: outstanding?.hasScanout == true,
              selection: outstanding?.selection))
          }
        }
        _ = try configurator.apply(mode, to: displayID, scope: .session,
                                   matchingVariableRefresh: outstanding?.selection?.variable)
      }
    } catch let error as DisplayConfigError {
      if let commit = error.unhonouredCommit {
        outstanding?.awaitingFramebuffer = false
        outstanding?.unhonouredCommit = commit
        latestRecoveryCheck = nil
        guard displayStillMatches(displayID, identity: displayIdentity) else {
          discard(displayID: displayID)
          lastOutcome = .failed(error)
          return .failed(error)
        }
        if commit.scanoutTiming != nil, success == .committed,
           revertOutstanding() == .reverted,
           displayStillMatches(displayID, identity: displayIdentity) {
          let restored = DisplayConfigError(unhonouredCommit: .init(
            requested: commit.requested, achieved: commit.achieved,
            scanoutTiming: commit.scanoutTiming, fallbackRestored: true))
          lastOutcome = .failed(restored)
          return .failed(restored)
        }
      }
      lastOutcome = .failed(error)
      return .failed(error)
    } catch {
      let error = DisplayConfigError(cgErrorCode: -1)
      lastOutcome = .failed(error)
      return .failed(error)
    }
    guard displayStillMatches(displayID, identity: displayIdentity) else {
      discard(displayID: displayID)
      lastOutcome = .stale
      return .stale
    }
    outstanding = nil
    countdown.disarm()
    lastOutcome = success
    return success
  }
}
