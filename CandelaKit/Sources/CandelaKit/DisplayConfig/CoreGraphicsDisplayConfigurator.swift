import CoreGraphics
import Foundation
import os

/// The real `DisplayConfiguring`. Thin on purpose.
public struct CoreGraphicsDisplayConfigurator: DisplayConfiguring {
  private let rejectedScanoutModes = RejectedScanoutModes()
  private let twins = PublishedModeTwins()
  private let scanout: ScanoutProbe

  public init() { scanout = .live }

  /// Enable only after the app has registered its display change callback.
  public func startObservingPublishedTwins() { twins.start() }

  /// Safe inside a display callback. No display calls or queued work.
  public func invalidatePublishedTwins() { twins.invalidate() }

  private func activeConnection(_ displayID: CGDirectDisplayID) -> String? {
    guard CGDisplayIsActive(displayID) == 1, CGDisplayIsInMirrorSet(displayID) == 0,
          CGDisplayIsInHWMirrorSet(displayID) == 0 else { return nil }
    return scanoutDisplayKey(displayID)
  }

  /// A test seam: the scan-out guard's reads and clock, so its real branching
  /// runs without a display.
  init(scanout: ScanoutProbe) { self.scanout = scanout }

  /// The hardware reads behind the post-apply scan-out check, and the clock its
  /// settle runs on.
  struct ScanoutProbe: Sendable {
    var location: @Sendable (CGDirectDisplayID) -> String?
    var read: @Sendable (CGDirectDisplayID, String) -> ScanoutTiming?
    var hardwareIdentity: @Sendable (CGDirectDisplayID) -> String
    var now: @Sendable () -> Date = Date.init
    var sleep: @Sendable (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }

    static let live = ScanoutProbe(
      location: { ScanoutTimingReader.displayLocation($0) },
      read: { ScanoutTimingReader.read(displayID: $0, expectedLocation: $1) },
      hardwareIdentity: {
        "\(CGDisplayVendorNumber($0)):\(CGDisplayModelNumber($0)):\(CGDisplaySerialNumber($0))"
      })
  }

  public func scanoutTiming(for displayID: CGDirectDisplayID) -> ScanoutTiming? {
    guard let location = scanout.location(displayID) else { return nil }
    return scanout.read(displayID, location)
  }

  private func scanoutDisplayKey(_ displayID: CGDirectDisplayID) -> String? {
    guard let location = scanout.location(displayID) else { return nil }
    return "\(scanout.hardwareIdentity(displayID)):\(location)"
  }

  private func allowedModes(_ modes: [DisplayMode], displayID: CGDirectDisplayID) -> [DisplayMode] {
    guard let key = scanoutDisplayKey(displayID) else { return modes }
    return modes.filter { !rejectedScanoutModes.contains($0, displayKey: key) }
  }

  /// ONLINE, not ACTIVE, and the difference is not academic: a display asleep
  /// on the idle timer is still online but is NOT active.
  ///
  /// `DisplayModeCoordinator` samples this list to decide whether a display has
  /// DEPARTED, and a departure is what makes the next appearance an arrival that
  /// reapply acts on. Under the active-only list every idle display sleep
  /// read as an unplug and every wake as a replug, so with "Remember this
  /// resolution" on, a resolution the user changed in System Settings mid-session
  /// was silently undone the next time their screen slept. Every other
  /// enumeration in this codebase uses the online list too (`DisplayDiscovery`,
  /// `BuiltInDisplay`, `KeyActionExecutor`), so do not "correct" this back.
  ///
  /// The price of "online" is that it includes MIRROR SLAVES, which no active
  /// list would show. Each entry therefore carries `mirrorsDisplay`, read here
  /// rather than by the caller: the mirror state has to describe the same instant
  /// as the list.
  public func displays() -> [ConfiguredDisplay] {
    // 32 to match `DisplayDiscovery`: virtual displays fill this buffer before
    // anything filters them out.
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var count: UInt32 = 0
    guard CGGetOnlineDisplayList(32, &ids, &count) == .success else { return [] }
    return ids.prefix(Int(count)).map { id in
      // `!= 0` is safe HERE only because `id` came out of the line above.
      // `CGDisplayIsBuiltin` returns **-1**, not 0, for an ID it does not know
      // (measured on the mirroring hardware pass §4.2), so this test calls any
      // unknown ID "the built-in": it once refused a probe because it believed
      // display 99999 was the laptop panel. Every `CGDisplayIsBuiltin` call in
      // this package reads an ID it just got from `CGGetOnlineDisplayList`; keep
      // it that way rather than hardening the test.
      let isBuiltIn = CGDisplayIsBuiltin(id) != 0
      return ConfiguredDisplay(
        id: id,
        identity: DisplayConfigIdentity(
          vendor: CGDisplayVendorNumber(id),
          model: CGDisplayModelNumber(id),
          serial: CGDisplaySerialNumber(id),
          isBuiltIn: isBuiltIn
        ),
        name: isBuiltIn ? "Built-in Display" : "Display \(id)",
        isBuiltIn: isBuiltIn,
        mirrorsDisplay: CGDisplayMirrorsDisplay(id),
        // Same loop iteration as the list: the mirror state has to describe the
        // same instant, and a caller asking later asks about a topology that may
        // have moved on.
        isInMirrorSet: CGDisplayIsInHWMirrorSet(id) != 0 || CGDisplayIsInMirrorSet(id) != 0,
        isAlwaysInMirrorSet: CGDisplayIsAlwaysInMirrorSet(id) != 0
      )
    }
  }

  /// ONE enumeration, always with `kCGDisplayShowDuplicateLowResolutionModes`.
  ///
  /// Do not add a second, plain call back. Despite its name, the option is what
  /// makes HiDPI modes appear at all: measured on three panels, plain gave
  /// 60/155/66 modes with ZERO HiDPI and was a strict subset of the revealed
  /// 132/332/120, the difference being exactly the HiDPI entries. Diffing the
  /// two computed nothing but `!isHiDPI`, which `DisplayMode` already derives.
  /// Neither list corresponds to what Displays settings shows.
  public func modes(for displayID: CGDirectDisplayID) -> [DisplayMode] {
    allowedModes(Self.merged(enumerate(displayID)), displayID: displayID)
  }

  public func modesWithheldByWireTimingGuard(for displayID: CGDirectDisplayID) -> Int {
    Self.withheld(enumerate(displayID))
  }

  /// The mode list one enumeration answers with. One expression for every
  /// reader, `modeSnapshot` included, so merge and collapse cannot diverge.
  ///
  /// Collapse AFTER the merge, not inside `copyModes`. Revelation dedupes
  /// against the published IDs, so a twin removed before it ran would free its
  /// ID and come back wearing the revealed badge. Its own gates would reject it
  /// today, but that is a fact about this hardware, not about the ordering.
  private static func merged(_ pass: EnumerationPass) -> [DisplayMode] {
    DisplayModeList.deduplicated(pass.published + (pass.revealed?.modes ?? []))
  }

  /// How many revealed modes that pass's guard withheld. One expression, for
  /// `merged`'s reason.
  private static func withheld(_ pass: EnumerationPass) -> Int {
    pass.revealed?.dropped.noNativeParentTiming ?? 0
  }

  /// What `enumerate` hands back: the CoreGraphics list and the revelation pass
  /// over it.
  typealias EnumerationPass = (
    published: [DisplayMode], revealed: CGSModeRevelation.RevelationResult?
  )

  /// The CoreGraphics list, and the revelation pass over it when one ran.
  ///
  /// Split out from `modes(for:)` so the drop counts survive the call: they are
  /// the only account of what the wire-timing guard withheld.
  // Internal rather than private because `PlatformConformance` needs the
  // published list and the revelation result SEPARATELY. The subset cross-check
  // is only meaningful against modes CoreGraphics computed on its own; a
  // revealed mode agreeing with the CGS entry it was built from proves nothing.
  func enumerate(_ displayID: CGDirectDisplayID) -> EnumerationPass {
    let published = copyModes(displayID).map { ioID, mode in
      Self.displayMode(ioModeID: ioID, mode: mode)
    }
    guard revealsHiddenModes else { return (published, nil) }

    // The native mode MUST be found in the CoreGraphics list alone.
    //
    // `nativePixels(for:)` is a lookup into `modes(for:)`, so deriving the aspect
    // reference from the MERGED list would call back here and recurse without
    // bound. CoreGraphics always publishes the panel's own timing (the mode
    // carrying kDisplayModeNativeFlag), so `published` is correct, terminating,
    // and what makes the wire-timing guard's evidence non-empty.
    guard let native = published.first(where: \.isNative) else { return (published, nil) }

    let revealed = CGSModeRevelation.reveal(
      cgs: Self.cgsDescriptors(for: displayID),
      existing: published,
      nativePixelWidth: native.pixelWidth,
      nativePixelHeight: native.pixelHeight,
      guardsWireTiming: guardsWireTiming
    )
    return (published, revealed)
  }

  /// Read live rather than captured at construction, so the documented
  /// `defaults write` takes effect on the next enumeration instead of needing a
  /// relaunch, which is also what makes it testable by hand on hardware.
  public var guardsWireTiming: Bool {
    DisplayPrefs(persistenceKey: "app").wireTimingGuard
  }

  /// Resolved by LOOKUP into `modes(for:)` rather than constructed fresh from
  /// `CGDisplayCopyDisplayMode`, so the value is an element of the list: `==` to
  /// its own entry, and findable by `apply`. A separately-constructed value would
  /// merely happen to match, and a picker marking the current row by comparison
  /// would break on any field the two paths ever disagreed about.
  ///
  /// Sound because `IODisplayModeID` stays unique even under
  /// `kCGDisplayShowDuplicateLowResolutionModes`, measured on hardware at
  /// 132/132, 332/332 and 120/120 across three panels.
  public func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode? {
    currentMode(for: displayID, reusing: nil)
  }

  public func currentMode(for displayID: CGDirectDisplayID, reusing cached: DisplayMode?) -> DisplayMode? {
    // Quarantine limits new choices, not evidence of what is still running.
    Self.resolveCurrent(read: { achievedMode(for: displayID) }, reusing: cached,
                        in: Self.merged(enumerate(displayID)))
  }

  public func modeForRestoration(for displayID: CGDirectDisplayID) -> DisplayMode? {
    guard let live = achievedMode(for: displayID) else { return nil }
    let pass = enumerate(displayID)
    // The raw read alone cannot distinguish a revealed mode from a published
    // one. Only return it directly when the desktop-usable list confirms it.
    if pass.published.contains(live) { return live }
    return DisplayModeList.resolve(live, in: Self.merged(pass))
  }

  /// Resolved rather than looked up: the display can be running a duplicate the
  /// enumeration collapsed, and `CGDisplayCopyDisplayMode` answers with the live
  /// id either way. See `DisplayModeList.resolve`.
  ///
  /// Delay the caller's list until the live read succeeds. An unreadable current
  /// mode must not trigger enumeration, and resolution must use that captured
  /// reading even if the display changes during enumeration. The snapshot hands
  /// back its existing list, so it still pays for only one enumeration.
  /// The read is injected at the hardware boundary for tests without displays.
  static func resolveCurrent(
    read: () -> DisplayMode?, reusing cached: DisplayMode? = nil, in modes: @autoclosure () -> [DisplayMode]
  ) -> DisplayMode? {
    guard let mode = read() else { return nil }
    // IDs can be reassigned and a revealed row can become published. Reuse
    // only an exact published match, including ID, native flag and refresh.
    if mode.provenance == .coreGraphics, mode == cached { return mode }
    return DisplayModeList.resolve(mode, in: modes())
  }

  /// From the CoreGraphics list alone: the native-flagged mode is always
  /// published there (see `enumerate`), and every native-flagged mode carries
  /// the panel's pixels, so the CGS descriptor walk and revelation pass would
  /// buy nothing here.
  public func nativePixels(for displayID: CGDirectDisplayID) -> (width: Int, height: Int)? {
    DisplayModeSnapshot.nativePixels(in: copyModes(displayID).map { ioID, mode in
      Self.displayMode(ioModeID: ioID, mode: mode)
    })
  }

  /// One `enumerate` for all four answers where the default costs four.
  /// Measured 2026-09-09: one mode apply and its revert produced 16 catalog
  /// refreshes and 64 full enumerations of the same displays.
  ///
  /// The current mode is a live `CGDisplayCopyDisplayMode` read resolved into
  /// THIS list, not a call to `currentMode(for:)`, which would enumerate again.
  public func modeSnapshot(for displayID: CGDirectDisplayID) -> DisplayModeSnapshot {
    let generation = twins.generation
    let pass = enumerate(displayID)
    let merged = Self.merged(pass)
    let modes = allowedModes(merged, displayID: displayID)
    let live = achievedMode(for: displayID)
    let snapshot = Self.makeModeSnapshot(allModes: merged, selectableModes: modes,
                                         withheld: Self.withheld(pass), readCurrent: { live })
    twins.observe(displayID: displayID, generation: generation, active: live, row: snapshot.current,
                  published: pass.published, connection: { activeConnection(displayID) })
    return snapshot
  }

  static func makeModeSnapshot(
    allModes: [DisplayMode], selectableModes modes: [DisplayMode], withheld: Int, readCurrent: () -> DisplayMode?
  ) -> DisplayModeSnapshot {
    DisplayModeSnapshot(
      modes: modes,
      current: Self.resolveCurrent(read: readCurrent, in: allModes),
      // Quarantine changes selectable rows, never the panel geometry that
      // subsequent scan-out checks and scaled-size policy depend on.
      nativePixels: DisplayModeSnapshot.nativePixels(in: allModes),
      withheldByWireTimingGuard: withheld
    )
  }

  public func apply(
    _ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope
  ) throws {
    _ = try apply(mode, to: displayID, scope: scope, matchingVariableRefresh: nil)
  }

  public func apply(
    _ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope,
    matchingVariableRefresh: Bool?
  ) throws -> PublishedModeSelection? {
    try apply(mode, to: displayID, scope: scope, enforcesScanout: true,
              matchingVariableRefresh: matchingVariableRefresh)
  }

  public func restore(
    _ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope
  ) throws {
    _ = try apply(mode, to: displayID, scope: scope, enforcesScanout: false, matchingVariableRefresh: nil)
  }

  /// `enforcesScanout` false is the way back: it neither refuses a withheld
  /// mode nor withholds one. A mismatch reading on the mode a person was
  /// running before must not close the only route back to it, which is what
  /// leaves a preview outstanding and its gate claim held for the session.
  private func apply(
    _ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope,
    enforcesScanout: Bool, matchingVariableRefresh: Bool?
  ) throws -> PublishedModeSelection? {
    var selection: PublishedModeSelection?
    try guardedApply(
      mode, to: displayID, enforcesScanout: enforcesScanout,
      nativePixels: { mode.isNative ? (mode.pixelWidth, mode.pixelHeight) : nativePixels(for: displayID) },
      achieved: { achievedMode(for: displayID) }
    ) {
      switch mode.provenance {
      case .coreGraphics:
        selection = try applyPublishedMode(mode, to: displayID, scope: scope, restoring: !enforcesScanout,
                                           matchingVariableRefresh: matchingVariableRefresh)
      case .coreGraphicsServices:
        try applyRevealedMode(mode, to: displayID, scope: scope)
      case .synthesized:
        // Refused, not routed. A synthesized size is engaged by
        // `ModeSynthesisEngine` (a virtual display plus a mirror) and its sentinel
        // `ioModeID` denotes nothing in either mode-ID space, so there is no
        // transaction to stage. Reaching here means a caller bypassed the engine.
        //
        // `invalidOperation` rather than the `illegalArgument` the published path
        // throws for an unresolvable ID: sharing that code would make "you
        // bypassed the engine" indistinguishable from "that mode is not on this
        // display".
        throw DisplayConfigError(cgErrorCode: CGError.invalidOperation.rawValue)
      }
    }
    return selection
  }

  /// The quarantine and the scan-out check around one commit. Internal so a
  /// test drives this exact branching with a scripted reader and commit.
  func guardedApply(
    _ mode: DisplayMode, to displayID: CGDirectDisplayID, enforcesScanout: Bool,
    nativePixels: () -> (width: Int, height: Int)?, achieved: () -> DisplayMode?,
    commit: () throws -> Void
  ) throws {
    let key = scanoutDisplayKey(displayID)
    if enforcesScanout, let key, rejectedScanoutModes.contains(mode, displayKey: key) {
      throw DisplayConfigError(cgErrorCode: CGError.illegalArgument.rawValue)
    }
    let location = scanout.location(displayID)
    // Before the apply, so a record still describing the outgoing timing after
    // CoreGraphics already reports the new mode reads as stale, not as wrong.
    let before = location.flatMap { scanout.read(displayID, $0) }
    // Captured before a reconfiguration can change the enumerated framebuffer,
    // and only when there is a record to judge: the lookup is an enumeration.
    let native = before == nil ? nil : nativePixels()
    do {
      try commit()
    } catch let error as DisplayConfigError {
      guard before != nil, let failure = error.unhonouredCommit, failure.scanoutTiming == nil else { throw error }
      // A framebuffer failure exits before the timing check. Preserve what
      // we already know about this controller for the recovery recheck.
      throw DisplayConfigError(unhonouredCommit: .init(
        requested: failure.requested, achieved: failure.achieved, hadScanout: true, selection: failure.selection))
    }
    // No record before means none after: a location the reader cannot match
    // (behind a hub, for one) would otherwise cost every apply the full
    // settle, each poll a recursive registry walk, on the calling thread.
    guard let location, before != nil else { return }
    guard enforcesScanout else {
      // The way back is never withheld, so its verdict is for the log alone
      // and is not worth a poll on the calling thread.
      let timing = scanout.read(displayID, location)
      let verdict = ScanoutVerification.verdict(
        requested: mode, nativePixels: native, before: before, after: timing)
      if verdict != .verified { logScanout(verdict, mode: mode, displayID: displayID, timing: timing) }
      return
    }
    let (timing, verdict) = settledScanout(
      requested: mode, nativePixels: native, before: before
    ) { scanout.read(displayID, location) }
    guard verdict == .mismatch, let timing else {
      if verdict != .verified { logScanout(verdict, mode: mode, displayID: displayID, timing: timing) }
      return
    }
    logScanout(verdict, mode: mode, displayID: displayID, timing: timing)
    if let key, scanoutDisplayKey(displayID) == key {
      rejectedScanoutModes.record(mode, displayKey: key)
    }
    throw DisplayConfigError(unhonouredCommit: .init(
      requested: mode, achieved: achieved(), scanoutTiming: timing))
  }

  /// The settle and its verdict together.
  ///
  /// A withholdable mode polls until it verifies or the window closes. The
  /// record can lag past the window: pick a mode within about a second of the
  /// previous apply and that apply's late timing can land here. Stopping at the
  /// first moved reading once withheld a good mode for the session, and two
  /// agreeing polls do not rule it out either, so a steady mismatch waits
  /// `scanoutMismatchSettle`, reads again, and withholds only if nothing moved.
  func settledScanout(
    requested: DisplayMode, nativePixels: (width: Int, height: Int)?,
    before: ScanoutTiming?, read: () -> ScanoutTiming?
  ) -> (timing: ScanoutTiming?, verdict: ScanoutVerification.Verdict) {
    guard ScanoutVerification.isEnforced(requested) else {
      let timing = settled(now: scanout.now, sleep: scanout.sleep, read: read) {
        Self.scanoutSettled($0, before: before, requested: requested, nativePixels: nativePixels)
      }
      return (timing, ScanoutVerification.verdict(
        requested: requested, nativePixels: nativePixels, before: before, after: timing))
    }
    var earlier: ScanoutTiming?
    var timing = read()
    let deadline = scanout.now().addingTimeInterval(Self.modeSettleWindow)
    while ScanoutVerification.verdict(
      requested: requested, nativePixels: nativePixels, timing: timing) != .verified,
      scanout.now() < deadline {
      scanout.sleep(Self.modeSettlePoll)
      earlier = timing
      timing = read()
    }
    let verdict = ScanoutVerification.verdict(
      requested: requested, nativePixels: nativePixels, before: before, after: timing)
    guard verdict == .mismatch else { return (timing, verdict) }
    guard timing != nil, earlier == timing else { return (timing, .notVerifiable) }
    scanout.sleep(Self.scanoutMismatchSettle)
    let later = read()
    guard later == timing else {
      let moved = ScanoutVerification.verdict(
        requested: requested, nativePixels: nativePixels, before: before, after: later)
      return (later, moved == .verified ? .verified : .notVerifiable)
    }
    return (timing, verdict)
  }

  /// Stop polling once there is no record (nothing more will come of it), the
  /// record has moved off the pre-apply timing, or it already verifies. Only for
  /// modes that cannot be withheld, whose verdict is never acted on.
  static func scanoutSettled(
    _ reading: ScanoutTiming?, before: ScanoutTiming?, requested: DisplayMode,
    nativePixels: (width: Int, height: Int)?
  ) -> Bool {
    guard let reading else { return true }
    return reading != before
      || ScanoutVerification.verdict(requested: requested, nativePixels: nativePixels, timing: reading) == .verified
  }

  private func logScanout(
    _ verdict: ScanoutVerification.Verdict, mode: DisplayMode,
    displayID: CGDirectDisplayID, timing: ScanoutTiming?
  ) {
    // An unconfirmed reading on a mode that can be withheld is the guard's
    // blind spot (an unchanged record hides the measured crop), so it is kept
    // where a default `log show` finds it.
    let level: OSLogType = verdict == .mismatch
      || (verdict == .notVerifiable && ScanoutVerification.isEnforced(mode)) ? .error : .info
    Logger(subsystem: "com.rydersel.Candela", category: "topology").log(
      level: level,
      """
      scan-out \(String(describing: verdict), privacy: .public) on display \(displayID, privacy: .public) \
      for \(Self.geometry(of: mode), privacy: .public): \
      \(timing?.diagnosticDescription ?? "no fresh reading", privacy: .public)
      """
    )
  }

  /// The revealed path.
  ///
  /// No `CGDisplayMode` object exists to cross-check before staging, so the
  /// pre-commit descriptor guard `applyPublishedMode` uses has no analogue here.
  /// The post-commit readback below is this path's guard instead: a deliberate
  /// asymmetry, not an omission. Sound because CoreGraphics and CGS share
  /// one mode-ID space.
  private func applyRevealedMode(
    _ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope
  ) throws {
    guard let configureMode = SkyLight.configureDisplayMode else {
      throw DisplayConfigError(cgErrorCode: CGError.cannotComplete.rawValue)
    }

    let config = try beginDisplayConfiguration()
    let staged = configureMode(
      unsafeBitCast(config, to: UnsafeMutableRawPointer.self), displayID, mode.ioModeID)
    guard staged == CGError.success.rawValue else {
      CGCancelDisplayConfiguration(config)
      throw DisplayConfigError(cgErrorCode: staged)
    }
    let result = CGCompleteDisplayConfiguration(config, scope.configureOption)
    guard result == .success else {
      throw DisplayConfigError(cgErrorCode: result.rawValue)
    }

    // THE RETURN CODE IS NOT THE EVIDENCE: the achieved mode is. Same bounded
    // settle as the published path, for the same reason: the window server lands
    // a mode change asynchronously, so one immediate read can still describe the
    // outgoing mode and would report an honoured apply as unhonoured.
    let achieved = settledRevealedModeID(requested: mode) {
      CGDisplayCopyDisplayMode(displayID)?.ioDisplayModeID
    }
    guard achieved == mode.ioModeID else {
      Logger(subsystem: "com.rydersel.Candela", category: "topology").error(
        """
        CoreGraphics reported success for a revealed mode it did not apply: \
        display \(displayID, privacy: .public) asked for mode \
        \(mode.ioModeID, privacy: .public), reports \(achieved ?? -1, privacy: .public)
        """
      )
      // This commit went through, so the same error as the published path:
      // callers must revert, not report "nothing changed". The id compare is
      // sound here because CoreGraphics and CGS share one mode-ID space.
      throw DisplayConfigError(
        unhonouredCommit: .init(requested: mode, achieved: achievedMode(for: displayID)))
    }
  }

  /// The public path: resolve the `CGDisplayMode`, cross-check the geometry it
  /// actually denotes, stage, commit, then read back what the display is
  /// actually running.
  private func applyPublishedMode(
    _ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope, restoring: Bool,
    matchingVariableRefresh: Bool?
  ) throws -> PublishedModeSelection {
    let published = copyModes(displayID)
    guard var cgMode = published.first(where: { $0.0 == mode.ioModeID })?.1 else {
      throw DisplayConfigError(cgErrorCode: CGError.illegalArgument.rawValue)
    }
    // `ioModeID` is a POSITIONAL handle, not a stable identity: it is reassigned
    // whenever the display is reconfigured. Between the caller enumerating modes
    // and this call, a replug or a sleep/wake can leave the same ID denoting a
    // different mode, which the lookup above would find, apply, and return
    // normally. The caller would be told its mode was applied while the display
    // sits at some other resolution, the one failure neither `ModePreviewSession`
    // nor the reapply path can detect afterwards.
    //
    // The comparison rule (tolerant refresh, no `isNative`, never `ioModeID`) is
    // `matchesGeometry`, which states why. The CHECK stays here: this is the only
    // place that can catch a reassigned ID before the caller is told its mode was
    // applied.
    let resolved = Self.displayMode(ioModeID: mode.ioModeID, mode: cgMode)
    guard resolved.matchesGeometry(of: mode) else {
      throw DisplayConfigError(cgErrorCode: CGError.illegalArgument.rawValue)
    }

    let matches = published.compactMap { id, candidate -> DisplayMode? in
      guard candidate.width == cgMode.width, candidate.height == cgMode.height,
            candidate.pixelWidth == cgMode.pixelWidth, candidate.pixelHeight == cgMode.pixelHeight,
            candidate.refreshRate == cgMode.refreshRate else { return nil }
      return Self.displayMode(ioModeID: id, mode: candidate)
    }
    var variable: Bool?
    if !restoring, mode == resolved, matches.count > 1 {
      lazy var reader = DisplayRefreshReader(displayID: displayID)
      let active = achievedMode(for: displayID)
      var kinds: [Int32: Bool] = [:]
      var choice = PublishedModeTwins.refreshChoice(
        requested: mode, published: matches, active: active, scope: scope,
        matchingVariableRefresh: matchingVariableRefresh, isVariable: { candidate in
          let value = reader?.isVariable(candidate)
          kinds[candidate.ioModeID] = value
          return value
        }
      )
      if let choice {
        variable = kinds[choice.ioModeID]
      } else if matchingVariableRefresh == nil {
        choice = twins.preferred(
          displayID: displayID, requested: mode, resolved: resolved, scope: scope,
          connection: { activeConnection(displayID) },
          lookup: { id in matches.first { $0.ioModeID == id } },
          current: { active }
        )
      }
      if let choice, let selected = published.first(where: { $0.0 == choice.ioModeID }) {
        cgMode = selected.1
      }
    }

    let selection = PublishedModeSelection(id: cgMode.ioDisplayModeID, count: matches.count, variable: variable)
    // A changed or unreadable pair cannot silently replace an approved
    // refresh kind. Refuse before opening a transaction and retain Revert.
    if let matchingVariableRefresh, selection.variable != matchingVariableRefresh {
      throw DisplayConfigError(cgErrorCode: CGError.cannotComplete.rawValue)
    }
    let config = try beginDisplayConfiguration()
    // Staging is checked, not discarded: if this fails,
    // `CGCompleteDisplayConfiguration` commits the empty configuration and
    // returns `.success`, so `apply` would return normally having changed
    // nothing. The caller reverts on a throw and has no other way to learn the
    // mode did not take.
    let staged = CGConfigureDisplayWithDisplayMode(config, displayID, cgMode, nil)
    guard staged == .success else {
      CGCancelDisplayConfiguration(config)
      throw DisplayConfigError(cgErrorCode: staged.rawValue)
    }
    let result = CGCompleteDisplayConfiguration(config, scope.configureOption)
    guard result == .success else {
      throw DisplayConfigError(cgErrorCode: result.rawValue)
    }

    // THE RETURN CODE IS NOT THE EVIDENCE; the achieved mode is. Bounded settle
    // rather than one read, as `applyRotation` does.
    let achieved = settled(read: { achievedMode(for: displayID) }) {
      ModeApplyVerification.verdict(requested: mode, achieved: $0, selection: selection) == .honoured
    }
    guard ModeApplyVerification.verdict(requested: mode, achieved: achieved, selection: selection) == .honoured else {
      // Both geometries, here and in the error: a code alone says nothing about
      // which mode is on the glass.
      Logger(subsystem: "com.rydersel.Candela", category: "topology").error(
        """
        CoreGraphics returned success for a mode it did not apply: display \
        \(displayID, privacy: .public) asked for \
        \(Self.geometry(of: mode), privacy: .public), reports \
        \(achieved.map(Self.geometry) ?? "nothing", privacy: .public)
        """
      )
      // Its own error, not a platform code: THIS one committed, so a caller
      // holding a fallback must use it.
      throw DisplayConfigError(
        unhonouredCommit: .init(
          requested: mode, achieved: achieved,
          selection: selection))
    }
    return selection
  }

  /// Limit synchronous waiting to half a second. An interactive preview
  /// can still verify a delayed change on its existing countdown.
  static let modeSettleWindow: TimeInterval = 0.5
  static let modeSettlePoll: TimeInterval = 0.05
  /// The further wait before a steady mismatch may withhold a mode. Paid only
  /// on that path: a record still landing the previous apply's timing can hold
  /// steady across two polls and still be about to move.
  static let scanoutMismatchSettle: TimeInterval = 0.75

  /// Re-reads the achieved state until it matches or the window closes, and
  /// hands back the LAST reading either way, so the caller reports what the
  /// display actually said rather than a stale first look.
  ///
  /// The window server lands a mode change asynchronously, so one immediate read
  /// can still describe the outgoing mode. The read is taken before any sleep,
  /// so an honoured apply pays nothing.
  ///
  /// Blocks the calling thread: the main actor for an interactive apply, a
  /// cooperative thread for the preview session and checkup runners. The
  /// alternative was reporting an unverified apply.
  /// The revealed path's settle and its verdict together, split from the
  /// CoreGraphics call so the pair tests without a display. The compare is
  /// id-based and stays like with like across the loop: both sides are
  /// `ioModeID`s in the one space CoreGraphics and CGS share, and the requested
  /// id is fixed while only the read side moves. Geometry cannot stand in here,
  /// because a revealed mode's CGS descriptor and the `CGDisplayMode` it lands as
  /// do not have to spell the same size.
  ///
  /// Returns the LAST id read, so a caller that did not get what it asked for
  /// can say what the display reports instead.
  func settledRevealedModeID(
    requested: DisplayMode,
    window: TimeInterval = modeSettleWindow,
    poll: TimeInterval = modeSettlePoll,
    now: () -> Date = Date.init,
    sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
    read: () -> Int32?
  ) -> Int32? {
    settled(window: window, poll: poll, now: now, sleep: sleep, read: read) {
      $0 == requested.ioModeID
    }
  }

  /// The clock and the sleep are injected so a test spends no real time here;
  /// nothing in the app passes anything but the defaults. Real time and not an
  /// iteration count, because the read itself costs some of the window.
  func settled<Reading>(
    window: TimeInterval = modeSettleWindow,
    poll: TimeInterval = modeSettlePoll,
    now: () -> Date = Date.init,
    sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
    read: () -> Reading,
    until landed: (Reading) -> Bool
  ) -> Reading {
    var observed = read()
    let deadline = now().addingTimeInterval(window)
    while !landed(observed), now() < deadline {
      sleep(poll)
      observed = read()
    }
    return observed
  }

  /// Not `currentMode(for:)`: that resolves against the deduplicated list and
  /// answers nil for anything missing from it, which the settle loop would read
  /// as a mode that never landed. It also re-enumerates every CGS descriptor.
  public func achievedMode(for displayID: CGDirectDisplayID) -> DisplayMode? {
    CGDisplayCopyDisplayMode(displayID).map {
      Self.displayMode(ioModeID: $0.ioDisplayModeID, mode: $0)
    }
  }

  private static func geometry(of mode: DisplayMode) -> String {
    """
    \(mode.logicalWidth)x\(mode.logicalHeight) \
    px\(mode.pixelWidth)x\(mode.pixelHeight) @\(mode.refreshHz)Hz
    """
  }

  /// The same transaction discipline as `apply`, with the mirror call
  /// substituted for the mode call. Every invariant below exists because an
  /// earlier implementation violated it: it staged its changes, discarded all
  /// four return values, and returned `true` regardless.
  public func applyMirroring(_ changes: [MirrorChange], scope: DisplayConfigScope) throws {
    // An empty transaction commits `.success` having changed nothing, which is
    // indistinguishable from having worked. Open nothing.
    guard !changes.isEmpty else { return }

    let config = try beginDisplayConfiguration()
    for change in changes {
      // Staging is CHECKED, not discarded. If it fails,
      // `CGCompleteDisplayConfiguration` commits the empty configuration and
      // returns `.success`, so this function would return normally having
      // changed nothing, and the caller's only other way to learn is the user
      // telling them. Every early exit cancels, so the config ref never leaks.
      let staged = CGConfigureDisplayMirrorOfDisplay(config, change.display, change.master)
      guard staged == .success else {
        CGCancelDisplayConfiguration(config)
        throw DisplayConfigError(cgErrorCode: staged.rawValue)
      }
    }
    // The header notes a complete can fail for reasons that have nothing to do
    // with mirroring — an unsupported mode, or another app running full-screen.
    let result = CGCompleteDisplayConfiguration(config, scope.configureOption)
    guard result == .success else {
      throw DisplayConfigError(cgErrorCode: result.rawValue)
    }
    // THE RETURN CODE IS NOT THE EVIDENCE, the achieved topology is. Measured:
    // a cyclic list and a list naming one display twice both had every stage AND
    // the complete return `.success`, and CoreGraphics did something else
    // (`MirrorVerification`).
    //
    // Read immediately with no settle loop, and that is measured rather than
    // assumed: the rig re-read `CGDisplayMirrorsDisplay` directly after the
    // complete in every run, the honoured ones and both divergences, and got the
    // truth each time. `applyRotation` needs its bounded wait because
    // `SLSSetDisplayRotation`'s readback was seen trailing its own return; a
    // mirror commit was not.
    if let unhonoured = MirrorVerification.unhonoured(
      in: changes, achievedParent: CGDisplayMirrorsDisplay
    ) {
      // The thrown code below is generic, so without this line a real occurrence
      // is a bare "CoreGraphics error 1000" in the UI, naming no change.
      Logger(subsystem: "com.rydersel.Candela", category: "topology").error(
        """
        CoreGraphics reported success for a mirror change it did not make: \
        display \(unhonoured.display, privacy: .public) should mirror \
        \(unhonoured.master, privacy: .public) but mirrors \
        \(CGDisplayMirrorsDisplay(unhonoured.display), privacy: .public)
        """
      )
      // Deliberately not a platform error code: the platform did not report
      // one, which is the entire point of this check.
      throw DisplayConfigError(cgErrorCode: CGError.failure.rawValue)
    }
  }

  // MARK: - Private

  /// Check for ambiguous modes before the picker combines refresh twins.
  func publishedForProtection(_ displayID: CGDirectDisplayID) -> [DisplayMode] {
    copyModes(displayID).map { Self.displayMode(ioModeID: $0.0, mode: $0.1) }
  }

  /// The option is not optional in practice: without it CoreGraphics returns
  /// only 1x modes, so every HiDPI mode is missing from the list entirely,
  /// including the one most displays are currently running.
  private func copyModes(_ displayID: CGDirectDisplayID) -> [(Int32, CGDisplayMode)] {
    let options = [
      kCGDisplayShowDuplicateLowResolutionModes as String: kCFBooleanTrue as Any,
    ] as CFDictionary
    guard let raw = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode] else {
      return []
    }
    // macOS itself says these cannot drive the desktop GUI, and this list only
    // ever offers a person something to switch to. Measured 2026-08-17: 95 such
    // modes on the Dell, 47 on the MAG, 0 on the built-in, and they were the
    // WHOLE of the MAG's duplicate rows, each an unusable twin of a usable one.
    //
    // Safe ahead of the native lookup below, which would strand the revelation
    // pass if this removed the panel's own timing: no mode carrying
    // `kDisplayModeNativeFlag` is unusable on any of the three panels, and the
    // CGS side rejects the same modes independently (its gate 2 reads the
    // descriptor's own unusable flag).
    return raw.filter { $0.isUsableForDesktopGUI() }.map { ($0.ioDisplayModeID, $0) }
  }

  private static func displayMode(ioModeID: Int32, mode: CGDisplayMode) -> DisplayMode {
    // kDisplayModeNativeFlag is not exposed in the Swift overlay.
    let nativeFlag: UInt32 = 0x0200_0000
    return DisplayMode(
      ioModeID: ioModeID,
      logicalWidth: mode.width,
      logicalHeight: mode.height,
      pixelWidth: mode.pixelWidth,
      pixelHeight: mode.pixelHeight,
      // Quantized at the boundary: see DisplayMode.quantizedRefresh.
      refreshHz: DisplayMode.quantizedRefresh(mode.refreshRate),
      isNative: (mode.ioFlags & nativeFlag) != 0
    )
  }

  // MARK: - Hidden-mode revelation

  public var revealsHiddenModes: Bool {
    SkyLight.getDisplayModeCount != nil
      && SkyLight.getDisplayModeDescription != nil
      && SkyLight.configureDisplayMode != nil
  }

  /// Reads the raw CGS list. Makes NO decisions — every gate lives in
  /// `CGSModeRevelation`, which is Foundation-only and fixture-tested.
  static func cgsDescriptors(for displayID: CGDirectDisplayID) -> [CGSModeDescriptor] {
    guard let getCount = SkyLight.getDisplayModeCount,
      let getDescription = SkyLight.getDisplayModeDescription
    else { return [] }

    var count: Int32 = 0
    guard getCount(displayID, &count) == 0, count > 0 else { return [] }

    // Over-allocated on purpose: the DECLARED length is what bounds the write
    // (verified — the callee touches nothing past 212 on any panel tested), and
    // a larger buffer means a future layout growth corrupts nothing of ours.
    let byteCount = 1024
    let buffer = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 16)
    defer { buffer.deallocate() }

    var descriptors: [CGSModeDescriptor] = []
    descriptors.reserveCapacity(Int(count))
    for index in 0 ..< Int(count) {
      memset(buffer, 0, byteCount)
      guard getDescription(displayID, Int32(index), buffer, SkyLight.descriptorLength) == 0
      else { continue }
      descriptors.append(
        CGSModeDescriptor(
          modeNumber: Int32(bitPattern: buffer.loadUnaligned(fromByteOffset: 0, as: UInt32.self)),
          flags: buffer.loadUnaligned(fromByteOffset: 4, as: UInt32.self),
          logicalWidth: Int(buffer.loadUnaligned(fromByteOffset: 8, as: UInt32.self)),
          logicalHeight: Int(buffer.loadUnaligned(fromByteOffset: 12, as: UInt32.self)),
          pixelWidth: Int(buffer.loadUnaligned(fromByteOffset: 200, as: UInt32.self)),
          pixelHeight: Int(buffer.loadUnaligned(fromByteOffset: 204, as: UInt32.self)),
          refreshHz: Int(buffer.loadUnaligned(fromByteOffset: 190, as: UInt16.self)),
          density: Double(buffer.loadUnaligned(fromByteOffset: 208, as: Float.self))
        ))
    }
    return descriptors
  }

  // MARK: - Rotation

  public var canRotate: Bool { SkyLight.setDisplayRotation != nil }

  public func rotation(of displayID: CGDirectDisplayID) -> DisplayRotation? {
    DisplayRotation(degrees: CGDisplayRotation(displayID))
  }

  public func applyRotation(_ rotation: DisplayRotation, to displayID: CGDirectDisplayID) throws {
    guard let setRotation = SkyLight.setDisplayRotation else {
      throw DisplayConfigError(cgErrorCode: CGError.cannotComplete.rawValue)
    }
    let error = setRotation(displayID, rotation.degrees)
    guard error == CGError.success.rawValue else {
      throw DisplayConfigError(cgErrorCode: error)
    }
    // The call already blocks until the rotation has taken effect (measured
    // 0.4 to 1.1s), but the readback was measured still trailing its return by
    // ~26ms, so a single immediate check reports a false failure on the slow
    // path. Bounded, not unbounded: if it has not landed half a second after a
    // call that already waited a second, it is not landing.
    let deadline = Date().addingTimeInterval(0.5)
    while self.rotation(of: displayID) != rotation, Date() < deadline {
      Thread.sleep(forTimeInterval: 0.01)
    }
    guard self.rotation(of: displayID) == rotation else {
      // Deliberately not the platform's error code: the platform did not report
      // one. That is the entire point of this check.
      throw DisplayConfigError(cgErrorCode: CGError.failure.rawValue)
    }
  }
}

/// The one private-API seam this feature has.
///
/// **There is no fallback and none should be written.** The Intel-era
/// `IOServiceRequestProbe` + `kIOFBSetTransform` route has **zero**
/// `IOFramebuffer` services to attach to on Apple Silicon.
// Internal rather than private because `PlatformConformance` reads the resolved
// symbols individually, so a post-macOS-update run can name WHICH one went
// missing where `revealsHiddenModes` can only say that one did.
enum SkyLight {
  /// Two arguments, the second a 32-bit integer of degrees. Read out of the
  /// shipping binary's prologue rather than guessed: it saves `x0` and
  /// `x1`, never touches `x2`, and stores argument 1 through `stp w22, w20`. A
  /// guessed `float` signature would have passed the angle in `s0`.
  typealias SetDisplayRotation = @convention(c) (CGDirectDisplayID, Int32) -> Int32

  static let setDisplayRotation: SetDisplayRotation? = {
    guard let handle = dlopen(
      "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY
    ), let symbol = dlsym(handle, "SLSSetDisplayRotation") else { return nil }
    return unsafeBitCast(symbol, to: SetDisplayRotation.self)
  }()

  // MARK: - CGS mode list
  //
  // Enumeration and application of the modes CoreGraphics computes but never
  // publishes. Layout and behaviour verified byte-for-byte on macOS 26.6.1
  // (25G76) across three panels, 2026-08-06.
  //
  // RE-VERIFY THAT LAYOUT AFTER EVERY MACOS MINOR RELEASE. The 212-byte
  // descriptor is the fragile part; `CGSModeRevelation.isPlausible` turns a
  // shifted layout into "nothing revealed" rather than garbage modes.

  typealias GetDisplayModeCount =
    @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Int32>) -> Int32
  typealias GetDisplayModeDescription =
    @convention(c) (CGDirectDisplayID, Int32, UnsafeMutableRawPointer, Int32) -> Int32
  /// Argument 1 is the `CGDisplayConfigRef` from `CGBeginDisplayConfiguration`,
  /// **not** a connection id: the call must sit inside a real transaction.
  typealias ConfigureDisplayMode =
    @convention(c) (UnsafeMutableRawPointer?, CGDirectDisplayID, Int32) -> Int32

  /// The declared descriptor length. Verified: the callee writes nothing past
  /// this on any panel tested.
  static let descriptorLength: Int32 = 212

  static let getDisplayModeCount: GetDisplayModeCount? =
    symbol("CGSGetNumberOfDisplayModes").map {
      unsafeBitCast($0, to: GetDisplayModeCount.self)
    }
  static let getDisplayModeDescription: GetDisplayModeDescription? =
    symbol("CGSGetDisplayModeDescriptionOfLength").map {
      unsafeBitCast($0, to: GetDisplayModeDescription.self)
    }
  static let configureDisplayMode: ConfigureDisplayMode? =
    symbol("CGSConfigureDisplayMode").map {
      unsafeBitCast($0, to: ConfigureDisplayMode.self)
    }

  private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
    guard let handle = dlopen(
      "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY
    ) else { return nil }
    guard let symbol = dlsym(handle, name) else {
      Logger(subsystem: "com.rydersel.Candela", category: "topology").error(
        """
        SkyLight symbol \(name, privacy: .public) missing; hidden-mode \
        revelation disabled, mode list degrades to CoreGraphics only
        """
      )
      return nil
    }
    return symbol
  }
}
