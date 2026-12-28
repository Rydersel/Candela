import CoreGraphics
import Foundation

/// How long an applied configuration should last.
public enum DisplayConfigScope: Sendable, Equatable {
  /// `kCGConfigureForAppOnly` — reverts when this process exits, including on
  /// a crash. The safe way to show someone a mode before committing to it.
  case preview
  /// `kCGConfigureForSession` — outlives the process, and is dropped at logout.
  case session
  /// `kCGConfigurePermanently`: written to the user's stored configuration, so
  /// it survives logout.
  ///
  /// Arrangement commits with this (drag-canvas §6.1): macOS persists the layout
  /// per display-set, and a session-scoped commit would be lost at logout and
  /// read as the feature not working.
  ///
  /// **A permanent change the macOS UI cannot represent silently degrades to
  /// session scope** (`CGDisplayConfiguration.h`), with no error: one more reason
  /// every apply re-reads what it achieved instead of trusting its return code.
  case permanent
}

extension DisplayConfigScope {
  /// An exhaustive switch, and deliberately the ONLY place this mapping is
  /// written. A `scope == .preview ? .forAppOnly : .forSession` ternary at each
  /// `CGCompleteDisplayConfiguration` call site silently maps `.permanent` to
  /// `.forSession`, losing the layout at logout while reporting success. The
  /// switch makes the compiler demand a row for every future case.
  var configureOption: CGConfigureOption {
    switch self {
    case .preview: .forAppOnly
    case .session: .forSession
    case .permanent: .permanently
    }
  }
}

/// A display that can be reconfigured. Unlike `ExternalDisplay` this includes
/// the built-in panel and any virtual displays, because mode switching applies
/// to all of them.
public struct ConfiguredDisplay: Sendable, Equatable, Identifiable {
  public let id: CGDirectDisplayID
  public let identity: DisplayConfigIdentity
  public let name: String
  public let isBuiltIn: Bool
  /// The display whose content this one is SHOWING, or `kCGNullDirectDisplay`
  /// when it shows its own. `CGDisplayMirrorsDisplay`, sampled at the same
  /// instant as the list so a caller cannot ask about a topology that has moved
  /// on.
  ///
  /// Carried because `displays()` enumerates ONLINE displays, and "online" means
  /// active, asleep, **or mirrored**: a hardware-mirrored secondary appears here
  /// while appearing in no active list at all. Reapply reads absence from this
  /// list as a departure, so it sees mirror slaves as arrivals too and something
  /// has to tell them apart.
  ///
  /// The MASTER of a mirror set reports null here and is an ordinary display: it
  /// owns the framebuffer the set is showing, and its resolution is the set's.
  public let mirrorsDisplay: CGDirectDisplayID

  /// This display belongs to a mirror set, as MASTER or as slave. Sampled in the
  /// same `displays()` loop as the rest, so it describes the same instant.
  ///
  /// The DISJUNCTION of `CGDisplayIsInHWMirrorSet` and `CGDisplayIsInMirrorSet`.
  /// The header says the general call is the superset, so the hardware call is
  /// redundant on a conforming driver. Kept deliberately: it costs one branch and
  /// survives a driver that reports one and not the other.
  public let isInMirrorSet: Bool

  /// This display is in a mirror set it CANNOT be removed from
  /// (`CGDisplayIsAlwaysInMirrorSet`). Sidecar and AirPlay receivers are the
  /// suspects; which displays actually report it on macOS 26 is UNVERIFIED,
  /// which is why it is a field and a policy row rather than a special case.
  ///
  /// The defect it closes: an earlier mirror path saw such a display as "in a
  /// mirror set", took the break branch, staged a change that could not succeed,
  /// discarded the return, and reported success forever.
  public let isAlwaysInMirrorSet: Bool

  /// True for the SLAVE of a mirror set only. Its pixels come from the master,
  /// so an unattended pass should not be reconfiguring it.
  public var isMirrorSlave: Bool { mirrorsDisplay != kCGNullDirectDisplay }

  /// The display that OWNS the framebuffer a mirror set is showing.
  ///
  /// Requires BOTH halves: `CGDisplayMirrorsDisplay` returns null for a master
  /// and for a standalone display alike, so it is no membership test on its own.
  public var isMirrorMaster: Bool {
    isInMirrorSet && mirrorsDisplay == kCGNullDirectDisplay
  }

  public init(
    id: CGDirectDisplayID,
    identity: DisplayConfigIdentity,
    name: String,
    isBuiltIn: Bool,
    mirrorsDisplay: CGDirectDisplayID = kCGNullDirectDisplay,
    isInMirrorSet: Bool = false,
    isAlwaysInMirrorSet: Bool = false
  ) {
    self.id = id
    self.identity = identity
    self.name = name
    self.isBuiltIn = isBuiltIn
    self.mirrorsDisplay = mirrorsDisplay
    // DERIVED rather than trusted from the caller: the defaulted parameters make
    // a slave that claims not to be in a mirror set constructible by accident in
    // any fixture that sets only `mirrorsDisplay`.
    self.isInMirrorSet = isInMirrorSet || mirrorsDisplay != kCGNullDirectDisplay
    self.isAlwaysInMirrorSet = isAlwaysInMirrorSet
  }
}

/// A published mode within one transaction. Only the refresh kind carries
/// over to Keep. The mode number is local to this enumeration.
public struct PublishedModeSelection: Sendable, Equatable {
  public let id: Int32
  public let count: Int
  public let variable: Bool?

  public init(id: Int32, count: Int, variable: Bool?) {
    self.id = id
    self.count = count
    self.variable = variable
  }
}

public struct DisplayConfigError: Error, Sendable, Equatable {
  /// What a COMMITTED transaction was asked for and what it left behind. Every
  /// other `DisplayConfigError` means the display did not move; this one means it
  /// did, so a caller holding a fallback must use it rather than report a refusal.
  public struct UnhonouredCommit: Sendable, Equatable {
    public let requested: DisplayMode
    /// Nil when the display could not say what it is running, which is not
    /// evidence the mode landed.
    public let achieved: DisplayMode?
    /// A controller reading that disagreed even if CoreGraphics reported success.
    public let scanoutTiming: ScanoutTiming?
    /// The captured fallback was applied and verified after a timing mismatch.
    public let fallbackRestored: Bool
    /// A readable controller before the commit must verify a late landing,
    /// even when its record disappears during the mode change.
    public let hadScanout: Bool
    public let selection: PublishedModeSelection?

    public init(requested: DisplayMode, achieved: DisplayMode?,
                scanoutTiming: ScanoutTiming? = nil, fallbackRestored: Bool = false,
                hadScanout: Bool = false, selection: PublishedModeSelection? = nil) {
      self.requested = requested
      self.achieved = achieved
      self.scanoutTiming = scanoutTiming
      self.fallbackRestored = fallbackRestored
      self.hadScanout = hadScanout
      self.selection = selection
    }
  }

  /// Not a CoreGraphics code, and negative so it never reads as one. Not
  /// `CGError.failure` either, which a transaction that never opened also throws.
  public static let unhonouredCommitCode: Int32 = -1000

  public let cgErrorCode: Int32
  public let unhonouredCommit: UnhonouredCommit?

  public init(cgErrorCode: Int32) {
    self.cgErrorCode = cgErrorCode
    unhonouredCommit = nil
  }

  public init(unhonouredCommit: UnhonouredCommit) {
    cgErrorCode = Self.unhonouredCommitCode
    self.unhonouredCommit = unhonouredCommit
  }

  /// Whether the display MOVED despite the throw. The one question that decides
  /// whether a caller may say "nothing changed".
  public var didCommit: Bool { unhonouredCommit != nil }
}

/// Opens a display-configuration transaction, or throws.
///
/// A nil token after a `.success` begin would otherwise be reported as error
/// code 0, an error that reads as "no error".
func beginDisplayConfiguration() throws -> CGDisplayConfigRef {
  var config: CGDisplayConfigRef?
  let begin = CGBeginDisplayConfiguration(&config)
  guard begin == .success, let config else {
    throw DisplayConfigError(
      cgErrorCode: begin == .success ? CGError.failure.rawValue : begin.rawValue
    )
  }
  return config
}

/// One staged mirror change. `master == kCGNullDirectDisplay` REMOVES `display`
/// from any mirror set it is in, the only removal path there is: the API has no
/// dissolve-the-set call.
///
/// A struct rather than a tuple so the fake conformance can record what it was
/// asked for and a test can `#expect` it; a tuple array is not `Equatable`.
public struct MirrorChange: Sendable, Equatable {
  public let display: CGDirectDisplayID
  public let master: CGDirectDisplayID

  public init(display: CGDirectDisplayID, master: CGDirectDisplayID) {
    self.display = display
    self.master = master
  }
}

/// The post-commit check `applyMirroring` owes its callers, factored out so the
/// real configurator and its test double are held to the same rule.
///
/// **`CGCompleteDisplayConfiguration` returning `.success` is not evidence the
/// request was honoured.** Measured on the mirroring hardware pass (2026-08-04),
/// with every stage AND the complete returning `.success` in both cases:
///
/// - a cyclic list `[166→167, 167→166]` achieved `166→167, 167→0`;
/// - a list naming one display twice, `[166→167, 166→168]`, applied the FIRST
///   change and silently discarded the second.
///
/// The same lesson `CoreGraphicsDisplayConfigurator.apply` carries for a display
/// MODE, where the resolved geometry is re-derived because `ioModeID` is
/// positional.
enum MirrorVerification {
  /// The first requested change the achieved topology does not show, or nil
  /// when every one of them stands.
  ///
  /// `achievedParent` is `CGDisplayMirrorsDisplay` in production: the parent
  /// each named display ACTUALLY has, read after the commit.
  ///
  /// **Named displays only, deliberately.** CoreGraphics also re-parents
  /// displays a change list never mentions: building `167→166` and then asking
  /// the master `166` to mirror `168` silently moved `167` from `166` to `168`
  /// (§6.3). That collapse is CoreGraphics enforcing the one-master-N-slaves
  /// shape `MirrorTopology` already assumes, not a request being ignored.
  /// Catching it needs a whole-topology comparison and a ruling on what
  /// "achieved" means for a set.
  static func unhonoured(
    in changes: [MirrorChange],
    achievedParent: (CGDirectDisplayID) -> CGDirectDisplayID
  ) -> MirrorChange? {
    changes.first { achievedParent($0.display) != $0.master }
  }
}

/// Everything one enumeration of a display can answer, taken at one instant.
///
/// Asked separately, each answer re-runs `CGDisplayCopyAllDisplayModes` plus
/// the CGS revelation pass on the real configurator, and the four need not
/// describe the same instant.
public struct DisplayModeSnapshot: Sendable {
  public let modes: [DisplayMode]
  public let current: DisplayMode?
  public let nativePixels: (width: Int, height: Int)?
  public let withheldByWireTimingGuard: Int

  public init(
    modes: [DisplayMode],
    current: DisplayMode?,
    nativePixels: (width: Int, height: Int)?,
    withheldByWireTimingGuard: Int
  ) {
    self.modes = modes
    self.current = current
    self.nativePixels = nativePixels
    self.withheldByWireTimingGuard = withheldByWireTimingGuard
  }

  /// The panel's own pixel count, from the FIRST native-flagged mode in
  /// ENUMERATION order.
  ///
  /// Order is load-bearing. A Retina panel flags two modes (measured: the
  /// built-in flags both 1512x982@2x and 3024x1964@1x, since the flag means
  /// framebuffer == panel pixels) and `DisplayModeCatalog.full` sorts the other
  /// one first. Both report the same pixel count on the panels measured, so a
  /// read off the sorted list would look right here and diverge on the first
  /// panel where they differ.
  public static func nativePixels(in modes: [DisplayMode]) -> (width: Int, height: Int)? {
    modes.first(where: \.isNative).map { (width: $0.pixelWidth, height: $0.pixelHeight) }
  }
}

/// The seam between display-configuration policy and CoreGraphics. Everything
/// decidable is tested against a fake conformance; the real one is a thin
/// adapter with no judgement in it.
public protocol DisplayConfiguring: DisplayRotationConfiguring {
  /// Every display that is ONLINE, whether or not it is currently drawing.
  /// Deliberately not "active": callers read absence from this list as a
  /// DEPARTURE, and a display asleep on the idle timer has not gone anywhere.
  /// See `CoreGraphicsDisplayConfigurator.displays()`.
  func displays() -> [ConfiguredDisplay]
  func modes(for displayID: CGDirectDisplayID) -> [DisplayMode]
  func currentMode(for displayID: CGDirectDisplayID) -> DisplayMode?
  /// A live read with an optional previously resolved row for this same panel
  /// and topology. Callers must discard the hint when the display changes.
  func currentMode(for displayID: CGDirectDisplayID, reusing cached: DisplayMode?) -> DisplayMode?
  /// A usable fallback for a preview. Preserve the actual live handle when
  /// the picker combines fixed and variable refresh into one row.
  func modeForRestoration(for displayID: CGDirectDisplayID) -> DisplayMode?
  /// What the display reports running, NOT resolved into `modes(for:)`.
  ///
  /// For achieved-state checks: `currentMode(for:)` answers nil for a mode the
  /// list does not carry, or a different entry sharing its id, so it cannot see a
  /// panel running a mode it does not publish. Compare geometry only; ids are
  /// positional. Defaults to `currentMode(for:)` for conformers with no raw read.
  func achievedMode(for displayID: CGDirectDisplayID) -> DisplayMode?
  /// Nil is not verifiable, including unsupported controllers and virtual displays.
  func scanoutTiming(for displayID: CGDirectDisplayID) -> ScanoutTiming?
  /// The panel's own pixel count, from the mode flagged native. Needed to tell
  /// scaled modes from native ones.
  func nativePixels(for displayID: CGDirectDisplayID) -> (width: Int, height: Int)?
  /// The four answers above from ONE enumeration. The default asks the four
  /// methods; the real configurator overrides it with a single pass.
  func modeSnapshot(for displayID: CGDirectDisplayID) -> DisplayModeSnapshot
  /// Stages one mode change, commits it, then reads back what the display runs.
  ///
  /// Throws `DisplayConfigError` if the mode cannot be resolved, staging or the
  /// commit fails, or the readback disagrees (`ModeApplyVerification`). **That
  /// last throw follows a committed transaction**: the display is wherever
  /// CoreGraphics put it, and only the caller's revert puts it back.
  func apply(_ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope) throws

  /// An interactive apply can disambiguate a fixed/variable pair. Keep
  /// requests that same kind even if the app-only preview has since dropped.
  func apply(
    _ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope,
    matchingVariableRefresh: Bool?
  ) throws -> PublishedModeSelection?

  /// `apply` for the way back: a preview's fallback, an unattended rollback, or
  /// a mirror slave re-timed onto its own mode. Never refuses a mode the
  /// scan-out check withheld and never withholds one, so a mismatch reading on
  /// the mode a display was already running cannot close the route back to it.
  /// The framebuffer readback still applies and still throws.
  func restore(_ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope) throws

  /// Stages one `CGConfigureDisplayMirrorOfDisplay` per change in a SINGLE
  /// transaction and commits it.
  ///
  /// A BATCH because there is no dissolve-the-set call: breaking a set means
  /// staging a null-master change for every slave and committing them together.
  /// A per-display method would make a half-broken set expressible.
  ///
  /// Throws `DisplayConfigError` if the transaction cannot be begun, if any
  /// change fails to STAGE, if the completion fails, or if the committed
  /// topology does not show what was asked for (`MirrorVerification`). An empty
  /// `changes` array does nothing and opens no transaction.
  ///
  /// **That last throw follows a committed change**, as `apply`'s readback does,
  /// so neither one means "nothing moved".
  /// CoreGraphics accepted the batch and did something else; the machine is in
  /// whatever topology it chose, and nothing here puts it back. Reporting the
  /// divergence still beats the alternative that shipped, where a caller recorded
  /// the REQUESTED changes as applied and committed them at session scope, so a
  /// topology CoreGraphics is known to ignore outlived the process wearing a
  /// success. Recovery is a retry, and every caller's retry recomputes its change
  /// list from a LIVE sample, so no retry reports success forever.
  func applyMirroring(_ changes: [MirrorChange], scope: DisplayConfigScope) throws

  /// Whether the private CGS mode list is reachable on this OS.
  ///
  /// False degrades to exactly the behaviour that shipped before
  /// revelation existed. The public mode list, no error, no alert.
  var revealsHiddenModes: Bool { get }

  /// Whether the wire-timing guard is active. Off only by the documented
  /// `defaults write` escape hatch, and worth surfacing because a disabled guard
  /// is the state in which the picker can offer a mode that scans out cropped.
  var guardsWireTiming: Bool { get }

  /// How many revealed modes the guard withheld for this display.
  ///
  /// Zero is ambiguous alone (nothing to withhold reads the same as a guard that
  /// is off), so a caller reporting this must report `guardsWireTiming` with it.
  func modesWithheldByWireTimingGuard(for displayID: CGDirectDisplayID) -> Int

}

/// The rotation operations shared by interactive previews and saved-layout restore.
public protocol DisplayRotationConfiguring: Sendable {

  /// Whether this build can rotate displays at all.
  ///
  /// A missing private symbol is a capability answer, not a crash. When
  /// this is false every rotation control is absent.
  var canRotate: Bool { get }

  /// The display's current orientation, or nil if it reports something that is
  /// not a right angle.
  func rotation(of displayID: CGDirectDisplayID) -> DisplayRotation?

  /// Rotates ONE display and proves it happened.
  ///
  /// **One display, never a batch.** There is no
  /// `SLSConfigureDisplayRotation`, so rotation cannot be staged into a
  /// `CGBeginDisplayConfiguration` transaction the way a mirror change can. N
  /// displays would be N independent calls, each able to fail alone, so the
  /// calls cannot form an atomic batch. Callers restoring several displays
  /// must handle partial success.
  ///
  /// **Verifies the readback.** A `CGError` of 0 is not evidence: `-90`
  /// and `360` both return success and change nothing. Throws
  /// `DisplayConfigError` if the call fails OR if the achieved rotation is not
  /// the requested one.
  ///
  /// **Blocks.** Measured at 0.4 to 1.1s: the call does not return until
  /// the rotation has taken effect. Never call it on the main actor.
  func applyRotation(_ rotation: DisplayRotation, to displayID: CGDirectDisplayID) throws
}

extension DisplayConfiguring {
  public func currentMode(for displayID: CGDirectDisplayID, reusing cached: DisplayMode?) -> DisplayMode? {
    currentMode(for: displayID)
  }

  public func modeForRestoration(for displayID: CGDirectDisplayID) -> DisplayMode? {
    currentMode(for: displayID)
  }

  public func achievedMode(for displayID: CGDirectDisplayID) -> DisplayMode? {
    currentMode(for: displayID)
  }

  public func scanoutTiming(for displayID: CGDirectDisplayID) -> ScanoutTiming? { nil }
  /// A conformer that withholds nothing has nothing to skip.
  public func apply(
    _ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope,
    matchingVariableRefresh: Bool?
  ) throws -> PublishedModeSelection? {
    try apply(mode, to: displayID, scope: scope)
    return nil
  }

  public func restore(
    _ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope
  ) throws {
    try apply(mode, to: displayID, scope: scope)
  }
  /// Correct for any conformance and cheap for a fake; the real configurator
  /// overrides it.
  public func modeSnapshot(for displayID: CGDirectDisplayID) -> DisplayModeSnapshot {
    DisplayModeSnapshot(
      modes: modes(for: displayID),
      current: currentMode(for: displayID),
      nativePixels: nativePixels(for: displayID),
      withheldByWireTimingGuard: modesWithheldByWireTimingGuard(for: displayID)
    )
  }
}
