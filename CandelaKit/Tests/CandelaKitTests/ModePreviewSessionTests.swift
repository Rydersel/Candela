import CoreGraphics
import Foundation
import Testing
@testable import CandelaKit

/// Records what was applied so the tests can assert on scope, which is the
/// difference between "previewed" and "committed".
///
/// `@unchecked Sendable` is justified by confinement: every stored property
/// lives behind `lock`, and the accessors below are the only way in. The tests
/// need that because the session is an actor — its calls into this fake run on
/// the actor's executor while the test body reads `applied` from its own task.
final class FakeConfigurator: DisplayConfiguring, @unchecked Sendable {
  struct Applied: Equatable {
    let modeID: Int32
    let scope: DisplayConfigScope
  }

  /// One `applyMirroring` call. A struct, not a tuple, so a test can `#expect`
  /// a whole batch against an expected list.
  struct AppliedMirroring: Equatable {
    let changes: [MirrorChange]
    let scope: DisplayConfigScope
  }

  private let lock = NSLock()
  private var _applied: [Applied] = []
  private var _refuseAfter: Int?
  var refuseAfter: Int? {
    get { lock.withLock { _refuseAfter } }
    set { lock.withLock { _refuseAfter = newValue } }
  }
  private var _appliedDisplayIDs: [CGDirectDisplayID] = []
  private var _current: DisplayMode?
  private var _restorationOverride: DisplayMode?
  var restorationOverride: DisplayMode? {
    get { lock.withLock { _restorationOverride } }
    set { lock.withLock { _restorationOverride = newValue } }
  }
  func modeForRestoration(for _: CGDirectDisplayID) -> DisplayMode? {
    restorationOverride ?? current
  }
  private var _failWith: DisplayConfigError?
  private var _failOnlyDisplay: CGDirectDisplayID?
  private var _divergeNextApplyTo: DisplayMode?
  private var _nextCommittedError: DisplayConfigError?
  private var _failAfterCommittedError: DisplayConfigError?
  private var _replacementAfterCommittedError: ConfiguredDisplay?
  private var _replacementAfterSuccessfulApply: ConfiguredDisplay?
  var replacementAfterSuccessfulApply: ConfiguredDisplay? {
    get { lock.withLock { _replacementAfterSuccessfulApply } }
    set { lock.withLock { _replacementAfterSuccessfulApply = newValue } }
  }
  var replacementAfterCommittedError: ConfiguredDisplay? {
    get { lock.withLock { _replacementAfterCommittedError } }
    set { lock.withLock { _replacementAfterCommittedError = newValue } }
  }
  var failAfterCommittedError: DisplayConfigError? {
    get { lock.withLock { _failAfterCommittedError } }
    set { lock.withLock { _failAfterCommittedError = newValue } }
  }
  var nextCommittedError: DisplayConfigError? {
    get { lock.withLock { _nextCommittedError } }
    set { lock.withLock { _nextCommittedError = newValue } }
  }
  private var _available: [DisplayMode] = []
  private var _appliedMirroring: [AppliedMirroring] = []
  private var _configuredDisplays: [ConfiguredDisplay] = []
  private var _failMirroringWith: DisplayConfigError?
  private var _divergeNextMirroringTo: [CGDirectDisplayID: CGDirectDisplayID]?
  private var _canRotate = true
  private var _revealsHiddenModes = false
  private var _rotations: [CGDirectDisplayID: DisplayRotation] = [:]
  private var _appliedRotations: [(display: CGDirectDisplayID, rotation: DisplayRotation)] = []
  private var _swallowRotations = false
  private var _failRotationWith: DisplayConfigError?
  private var _throwsUntypedRotationError = false

  var applied: [Applied] { lock.withLock { _applied } }
  /// Kept alongside rather than inside `Applied` so the scope assertions stay
  /// as short as they are — only the multi-display test cares who got what.
  var appliedDisplayIDs: [CGDirectDisplayID] { lock.withLock { _appliedDisplayIDs } }
  var current: DisplayMode? {
    get { lock.withLock { _current } }
    set { lock.withLock { _current = newValue } }
  }

  var failWith: DisplayConfigError? {
    get { lock.withLock { _failWith } }
    set { lock.withLock { _failWith = newValue } }
  }

  /// Scopes `failWith` to one display. Without it a fake that fails at all
  /// masks the case where reverting display A fails while previewing display B
  /// would have succeeded.
  var failOnlyDisplay: CGDirectDisplayID? {
    get { lock.withLock { _failOnlyDisplay } }
    set { lock.withLock { _failOnlyDisplay = newValue } }
  }

  /// Accept the next apply, COMMIT it, and put the display on a different mode:
  /// the measured `CGCompleteDisplayConfiguration` behaviour. One-shot, like
  /// `divergeNextMirroringTo`, so the recovery can land. Distinct from
  /// `failWith`, which refuses before anything moves.
  var divergeNextApplyTo: DisplayMode? {
    get { lock.withLock { _divergeNextApplyTo } }
    set { lock.withLock { _divergeNextApplyTo = newValue } }
  }

  var available: [DisplayMode] {
    get { lock.withLock { _available } }
    set { lock.withLock { _available = newValue } }
  }

  var appliedMirroring: [AppliedMirroring] { lock.withLock { _appliedMirroring } }

  /// What `displays()` reports. Settable because the mirror session captures a
  /// topology from it before every preview.
  var configuredDisplays: [ConfiguredDisplay] {
    get { lock.withLock { _configuredDisplays } }
    set { lock.withLock { _configuredDisplays = newValue } }
  }

  /// Scoped separately from `failWith` on purpose: a fake that fails BOTH
  /// applies masks the case where a mode revert succeeds and a mirror commit
  /// does not, which is the ordering rule between the two sessions.
  var failMirroringWith: DisplayConfigError? {
    get { lock.withLock { _failMirroringWith } }
    set { lock.withLock { _failMirroringWith = newValue } }
  }

  /// Accept the next batch, commit it, and put the machine somewhere ELSE:
  /// the parent each listed display ends up with, overriding what was
  /// requested. Anything absent from the map follows the request.
  ///
  /// The measured platform behaviour: CoreGraphics returns `.success` from every
  /// stage and from the complete while achieving a different topology, for a
  /// cyclic change list. ONE-SHOT, consumed by the batch it diverts, because the
  /// second-call tests are about the RETRY landing, and a permanently diverting
  /// fake would prove a loop rather than a recovery.
  ///
  /// The other measured case needs no injection at all: a display named twice
  /// is diverted by the `first`-wins rule in `applyMirroring` below, which is
  /// what CoreGraphics itself was measured doing.
  var divergeNextMirroringTo: [CGDirectDisplayID: CGDirectDisplayID]? {
    get { lock.withLock { _divergeNextMirroringTo } }
    set { lock.withLock { _divergeNextMirroringTo = newValue } }
  }

  /// A fake with these displays online, each with its own identity: a mode
  /// preview refuses a display whose identity it cannot read.
  static func online(_ ids: CGDirectDisplayID...) -> FakeConfigurator {
    let fake = FakeConfigurator()
    fake.configuredDisplays = ids.map {
      ConfiguredDisplay(id: $0, identity: DisplayConfigIdentity(
        vendor: 1, model: 2, serial: $0, isBuiltIn: false), name: "Panel \($0)", isBuiltIn: false)
    }
    return fake
  }

  func displays() -> [ConfiguredDisplay] { configuredDisplays }
  func modes(for _: CGDirectDisplayID) -> [DisplayMode] { available }
  func currentMode(for _: CGDirectDisplayID) -> DisplayMode? { current }
  func nativePixels(for _: CGDirectDisplayID) -> (width: Int, height: Int)? { nil }

  func apply(_ mode: DisplayMode, to displayID: CGDirectDisplayID, scope: DisplayConfigScope) throws {
    try lock.withLock {
      if let _failWith, _failOnlyDisplay == nil || _failOnlyDisplay == displayID {
        throw _failWith
      }
      if _refuseAfter == _applied.count {
        _refuseAfter = nil
        throw DisplayConfigError(cgErrorCode: CGError.cannotComplete.rawValue)
      }
      _applied.append(Applied(modeID: mode.ioModeID, scope: scope))
      _appliedDisplayIDs.append(displayID)
      // Recorded and moved BEFORE the throw, the way production does it: this
      // transaction committed, and only then did the readback disagree.
      if let diverted = _divergeNextApplyTo {
        _divergeNextApplyTo = nil
        _current = diverted
        throw DisplayConfigError(
          unhonouredCommit: .init(requested: mode, achieved: diverted))
      }
      _current = mode
      if let error = _nextCommittedError {
        _nextCommittedError = nil
        _failWith = _failAfterCommittedError
        if let replacement = _replacementAfterCommittedError {
          _configuredDisplays = [replacement]
          _replacementAfterCommittedError = nil
        }
        throw error
      }
      if let replacement = _replacementAfterSuccessfulApply {
        _configuredDisplays = [replacement]
        _replacementAfterSuccessfulApply = nil
      }
    }
  }

  func applyMirroring(_ changes: [MirrorChange], scope: DisplayConfigScope) throws {
    try lock.withLock {
      // ORDER IS LOAD-BEARING: the empty-batch guard runs BEFORE the injection
      // point, because `CoreGraphicsDisplayConfigurator.applyMirroring` returns on
      // its own empty guard before it can reach anything that fails. A fake that
      // checked `failMirroringWith` first would throw for an empty batch, a failure
      // production cannot produce. Not hypothetical: `changes(from:to:)` returns
      // `[]` whenever the live topology already matches the capture, the common
      // case on a revert.
      guard !changes.isEmpty else { return }
      if let _failMirroringWith { throw _failMirroringWith }
      _appliedMirroring.append(AppliedMirroring(changes: changes, scope: scope))
      // The fake's topology follows the change, so a session that re-reads
      // `displays()` after applying sees what it asked for. That is what makes the
      // revert-path tests real rather than tautological.
      //
      // MASTER membership is RECOMPUTED over the whole post-state rather than read
      // off the batch. A master is usually not named in `changes` at all, so
      // deriving its membership from the batch leaves it `isInMirrorSet == false`,
      // and `MirrorTopology.masters` then comes back EMPTY from a topology that
      // plainly has a master. CoreGraphics reports the master as a set member; so
      // does this.
      //
      // SLAVE membership is NOT computed here. The expression below asks only
      // "does anyone mirror me", and a slave reads `isInMirrorSet == true` solely
      // because `ConfiguredDisplay.init` ORs in
      // `mirrorsDisplay != kCGNullDirectDisplay`.
      // `theFakeReportsSlaveMembershipAndSetMembersLikeCoreGraphicsDoes` asserts
      // that dependency: deleting the OR would otherwise leave the fake lying
      // about every slave with this suite still green.

      // What CoreGraphics ACHIEVES for this batch, which is not always what it was
      // asked for. `first` rather than `last` is the measured accept-and-ignore
      // rule for a display named twice: `[166→167, 166→168]` applied the FIRST
      // change and silently discarded the second. The fake diverges from the
      // request exactly where the platform does, without being told to.
      let diverted = _divergeNextMirroringTo
      _divergeNextMirroringTo = nil
      func achieved(
        _ id: CGDirectDisplayID, currently: CGDirectDisplayID
      ) -> CGDirectDisplayID {
        if let forced = diverted?[id] { return forced }
        return changes.first { $0.display == id }?.master ?? currently
      }

      let post = _configuredDisplays.map { display in
        (display, achieved(display.id, currently: display.mirrorsDisplay))
      }
      _configuredDisplays = post.map { display, mirrors in
        ConfiguredDisplay(
          id: display.id,
          identity: display.identity,
          name: display.name,
          isBuiltIn: display.isBuiltIn,
          mirrorsDisplay: mirrors,
          // A master's membership ends with its last slave: recomputing from the
          // post-state is what makes a break leave NOBODY in a set, rather than
          // a masterless set with one stale member.
          isInMirrorSet: post.contains { $0.1 == display.id && $0.1 != kCGNullDirectDisplay },
          isAlwaysInMirrorSet: display.isAlwaysInMirrorSet
        )
      }

      // THE SAME post-commit check production runs, and deliberately LAST:
      // CoreGraphics committed, so the batch is recorded and the topology has moved
      // before this throws. A fake that unwound here would let a session test
      // "prove" that a divergent apply changed nothing, which is the one thing the
      // measurement established it does not.
      //
      // A display named in `changes` but absent from `_configuredDisplays` has no
      // modelled parentage, so it reads back as whatever the batch asked for. That
      // keeps the fixtures that set no display list honest rather than divergent by
      // accident.
      if MirrorVerification.unhonoured(in: changes, achievedParent: { id in
        achieved(id, currently: kCGNullDirectDisplay)
      }) != nil {
        throw DisplayConfigError(cgErrorCode: CGError.failure.rawValue)
      }
    }
  }

  // MARK: - Revelation

  var revealsHiddenModes: Bool {
    get { lock.withLock { _revealsHiddenModes } }
    set { lock.withLock { _revealsHiddenModes = newValue } }
  }

  /// This fake serves modes from a canned list rather than running revelation, so
  /// no gate ever runs here. Guarded-and-nothing-withheld is the honest answer,
  /// not a stub.
  var guardsWireTiming: Bool { true }

  func modesWithheldByWireTimingGuard(for displayID: CGDirectDisplayID) -> Int { 0 }

  // MARK: - Rotation

  var canRotate: Bool {
    get { lock.withLock { _canRotate } }
    set { lock.withLock { _canRotate = newValue } }
  }

  /// What each display currently reports. A display absent from this map reads
  /// as `nil` — the "reports something that is not a right angle" case.
  var rotations: [CGDirectDisplayID: DisplayRotation] {
    get { lock.withLock { _rotations } }
    set { lock.withLock { _rotations = newValue } }
  }

  /// Accept the call, return success, and change nothing.
  ///
  /// This is an earlier experiment's result, reproduced: `SLSSetDisplayRotation(display, -90)` and `(display,
  /// 360)` both return `CGError` 0 and leave the display where it was. A fake
  /// that could only fail loudly would let the readback verification be deleted with
  /// this suite still green.
  var swallowRotations: Bool {
    get { lock.withLock { _swallowRotations } }
    set { lock.withLock { _swallowRotations = newValue } }
  }

  var appliedRotations: [(display: CGDirectDisplayID, rotation: DisplayRotation)] {
    lock.withLock { _appliedRotations }
  }

  func rotation(of displayID: CGDirectDisplayID) -> DisplayRotation? {
    lock.withLock { _rotations[displayID] }
  }

  func applyRotation(_ rotation: DisplayRotation, to displayID: CGDirectDisplayID) throws {
    try lock.withLock {
      if _throwsUntypedRotationError { throw UntypedSeamError() }
      if let _failRotationWith { throw _failRotationWith }
      _appliedRotations.append((displayID, rotation))
      guard !_swallowRotations else { return }
      _rotations[displayID] = rotation
    }
  }

  var failRotationWith: DisplayConfigError? {
    get { lock.withLock { _failRotationWith } }
    set { lock.withLock { _failRotationWith = newValue } }
  }

  /// Throws something that is NOT a `DisplayConfigError`, which is the only way
  /// to reach a session's untyped-catch arm and read back the sentinel it
  /// invents. Separate from `failRotationWith` because that knob can only ever
  /// exercise the typed arm.
  var throwsUntypedRotationError: Bool {
    get { lock.withLock { _throwsUntypedRotationError } }
    set { lock.withLock { _throwsUntypedRotationError = newValue } }
  }
}

/// Stands in for anything the configurator seam could throw that the session
/// does not have a case for.
struct UntypedSeamError: Error {}

// `Result<Void, _>` is not `Equatable`, so `begin`'s failures are compared
// through their error. The extension that does it lives beside `MirrorFixtures`,
// because the other preview-session suites need the same helper and `private` at
// file scope would force a second copy.

@Suite("Mode preview session")
struct ModePreviewSessionTests {
  private func mode(_ id: Int32) -> DisplayMode {
    DisplayMode(ioModeID: id, logicalWidth: 2560, logicalHeight: 1440,
                pixelWidth: 5120, pixelHeight: 2880, refreshHz: 60,
                isNative: false)
  }

  /// The answer a UI gives about a preview it rendered. `confirm`/`revert` take
  /// one so an answer can only ever resolve the preview it was given for.
  private func answer(_ id: Int32, on displayID: CGDirectDisplayID = 7) -> PreviewedMode {
    PreviewedMode(displayID: displayID, mode: mode(id))
  }

  /// A preview on a display that has since gone is dropped, and the request
  /// for a different display carries on rather than costing a second pick.
  @Test func aStalePreviewOnAnotherDisplayDoesNotFailTheNextRequest() async throws {
    let fake = FakeConfigurator.online(7, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    guard case .success = await session.begin(mode: mode(2), on: 7) else {
      Issue.record("the first preview must begin")
      return
    }
    fake.configuredDisplays = fake.configuredDisplays.filter { $0.id != 7 }
    fake.current = mode(1)

    guard case .success = await session.begin(mode: mode(3), on: 42) else {
      Issue.record("a stale preview on another display must not fail this request")
      return
    }
    let preview = try #require(await session.previewedMode)
    #expect(preview.displayID == 42)
    #expect(preview.mode == mode(3))
    #expect(fake.appliedDisplayIDs == [7, 42], "nothing was applied to the departed display")
    #expect(await session.revert(preview) == .reverted)
    #expect(fake.current == mode(1))
  }

  /// Control: the same display's stale preview still fails, since the request
  /// was composed for hardware that is no longer there.
  @Test func aStalePreviewOnTheSameDisplayStillFailsTheRequest() async {
    let fake = FakeConfigurator.online(7)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    fake.configuredDisplays = [ConfiguredDisplay(id: 7, identity: DisplayConfigIdentity(
      vendor: 1, model: 2, serial: 99, isBuiltIn: false), name: "Replacement", isBuiltIn: false)]
    guard case .failure = await session.begin(mode: mode(3), on: 7) else {
      Issue.record("a replaced display must not inherit the request")
      return
    }
    #expect(await !session.hasOutstandingPreview)
  }

  @Test func aDisplayWhoseIdentityCannotBeReadIsNotPreviewed() async {
    let fake = FakeConfigurator()
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    guard case .failure = await session.begin(mode: mode(2), on: 7) else {
      Issue.record("With no identity, nothing could stop the fallback reaching other hardware")
      return
    }
    #expect(fake.applied.isEmpty)
    #expect(await !session.hasOutstandingPreview)
  }

  @Test func beginningAPreviewAppliesWithPreviewScopeNotSession() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    #expect(fake.applied == [.init(modeID: 2, scope: .preview)])
  }

  @Test func confirmingReappliesWithSessionScope() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    let outcome = await session.confirm(answer(2))
    #expect(outcome == .committed)
    #expect(fake.applied.last == .init(modeID: 2, scope: .session))
  }

  /// The safety property. Timing out must restore the ORIGINAL mode — if this
  /// inverts, a mode that makes the screen unreadable becomes permanent and
  /// the user cannot undo it from inside the app.
  @Test func theCountdownDefaultsToRevertingNotKeeping() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 2)
    _ = await session.begin(mode: mode(2), on: 7)

    #expect(await session.tick() == nil) // 1 left
    let outcome = await session.tick() // expires
    #expect(outcome == .reverted)
    #expect(fake.applied.last == .init(modeID: 1, scope: .session))
  }

  @Test func revertRestoresTheRunningRefreshVariantEvenWhenThePickerCollapsedIt() async {
    let fake = FakeConfigurator.online(7)
    fake.current = mode(94)
    fake.restorationOverride = mode(95)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    #expect(await session.revert(answer(2)) == .reverted)
    #expect(fake.applied.last == .init(modeID: 95, scope: .session))
  }

  @Test func revertingRestoresTheExactPrePreviewMode() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(42)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    let outcome = await session.revert(answer(2))
    #expect(outcome == .reverted)
    #expect(fake.applied.last == .init(modeID: 42, scope: .session))
  }

  @Test func aFailedApplyReportsTheErrorAndAppliesNothing() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    fake.failWith = DisplayConfigError(cgErrorCode: 1001)
    let session = ModePreviewSession(configurator: fake)
    let result = await session.begin(mode: mode(2), on: 7)
    #expect(result.failureError == DisplayConfigError(cgErrorCode: 1001))
    #expect(fake.applied.isEmpty)
  }

  /// The readback can fail on a commit that WENT THROUGH. Refusing the preview
  /// there would leave a mode nobody picked on the glass with no countdown.
  @Test func aCommittedButUnhonouredApplyArmsTheRevertRatherThanRefusing() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    fake.divergeNextApplyTo = mode(9)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)

    let result = await session.begin(mode: mode(2), on: 7)
    #expect(result.failureError == nil)
    #expect(await session.hasOutstandingPreview)
    #expect(await session.isCountingDown)
    // Back to the mode captured BEFORE the apply, never the one CoreGraphics
    // substituted for it.
    #expect(await session.tick() == .reverted)
    #expect(fake.applied.last == .init(modeID: 1, scope: .session))
  }

  /// What the commit ACHIEVED travels out with the preview. Without it the
  /// surfaces asking "keep this resolution?" can name only the resolution that
  /// was asked for, on a screen showing something else, and the person
  /// answering has no way to see the difference.
  @Test func anUnhonouredCommitTravelsOutWithThePreview() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    fake.divergeNextApplyTo = mode(9)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)

    let previewed = await session.previewedMode
    // The requested mode identifies the preview while recovery names the result.
    #expect(previewed?.mode == mode(2))
    #expect(previewed?.unhonouredCommit?.requested == mode(2))
    #expect(previewed?.unhonouredCommit?.achieved == mode(9))
  }

  /// The control: an honoured commit carries nothing, so no surface can draw
  /// that caption over an ordinary preview.
  @Test func anHonouredCommitCarriesNoAchievedGeometry() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)

    #expect(await session.previewedMode?.unhonouredCommit == nil)
  }

  /// A second pick on the same display replaces it: the divergence belonged to
  /// the apply that is now history, and a stale caption would name a resolution
  /// nothing is showing.
  @Test func aFreshPreviewDoesNotInheritTheLastOnesDivergence() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    fake.divergeNextApplyTo = mode(9)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    #expect(await session.previewedMode?.unhonouredCommit != nil)

    _ = await session.begin(mode: mode(3), on: 7)
    #expect(await session.previewedMode?.unhonouredCommit == nil)
  }

  /// An ANSWER is matched on the display and the mode alone, so a surface that
  /// rendered the preview before the divergence was known still resolves it.
  @Test func anAnswerCarryingNoAchievedGeometryStillResolvesThePreview() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    fake.divergeNextApplyTo = mode(9)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)

    #expect(await session.revert(answer(2)) == .reverted)
  }

  /// A mode that never appeared cannot be approved by answering its recovery UI.
  @Test func keepingAfterAnUnhonouredCommitAppliesNothing() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    fake.divergeNextApplyTo = mode(9)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)

    let before = fake.applied
    #expect(await session.confirm(answer(2)) != .committed)
    #expect(fake.applied == before)
    #expect(await session.hasOutstandingPreview)
    #expect(await session.isCountingDown)
    #expect(await session.revert(answer(2)) == .reverted)
    #expect(fake.current == mode(1))
  }

  @Test func tickingAfterResolutionDoesNothing() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    _ = await session.begin(mode: mode(2), on: 7)
    #expect(await session.confirm(answer(2)) == .committed)
    let countAfterConfirm = fake.applied.count
    #expect(await session.tick() == nil)
    #expect(fake.applied.count == countAfterConfirm)
  }

  /// Commit what the USER approved, not whatever the display happens to be showing
  /// when they answer. A replug or a sleep/wake drops the app-only preview config,
  /// so `currentMode` at confirm time can be the old mode again: committing that
  /// reports success while silently discarding the user's choice.
  @Test func confirmingCommitsTheApprovedModeNotWhateverIsCurrentNow() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)

    fake.current = mode(1) // display reconfigured out from under the preview
    #expect(await session.confirm(answer(2)) == .committed)
    #expect(fake.applied.last == .init(modeID: 2, scope: .session))
  }

  /// Never start a preview that cannot be undone. With no readable current
  /// mode there is nothing to restore, so the countdown would expire into a
  /// no-op and leave the display in a mode nobody approved.
  @Test func aPreviewIsRefusedWhenThePreviousModeCannotBeRead() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = nil
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    let result = await session.begin(mode: mode(2), on: 7)
    #expect(result.failureError == DisplayConfigError(cgErrorCode: CGError.failure.rawValue))
    #expect(fake.applied.isEmpty)
    #expect(await session.tick() == nil)
  }

  /// Previewing a second mode without answering the first must not adopt the
  /// first preview as the thing to fall back to.
  @Test func aSecondPreviewStillRevertsToTheOriginalMode() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    _ = await session.begin(mode: mode(3), on: 7)
    #expect(await session.revert(answer(3)) == .reverted)
    #expect(fake.applied.last == .init(modeID: 1, scope: .session))
  }

  /// A double-click on "Keep" must not report a reversion that never happened, or
  /// the UI tells the user the opposite of what the display is doing.
  @Test func answeringTwiceRepeatsTheOutcomeItAlreadyProduced() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    #expect(await session.confirm(answer(2)) == .committed)
    let countAfterConfirm = fake.applied.count
    #expect(await session.confirm(answer(2)) == .committed)
    #expect(await session.revert(answer(2)) == .committed)
    #expect(fake.applied.count == countAfterConfirm)
  }

  /// Retargeting the session at another display must end the first preview,
  /// not carry display 7's fallback mode over to display 8.
  @Test func previewingAnotherDisplayEndsTheFirstPreviewInsteadOfMixingThemUp() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    _ = await session.begin(mode: mode(3), on: 8)
    #expect(await session.revert(answer(3, on: 8)) == .reverted)
    #expect(fake.applied == [
      .init(modeID: 2, scope: .preview),
      .init(modeID: 1, scope: .session),
      .init(modeID: 3, scope: .preview),
      .init(modeID: 1, scope: .session),
    ])
    #expect(fake.appliedDisplayIDs == [7, 7, 8, 8])
  }

  // MARK: - Failed resolutions
  //
  // An apply that throws moves nothing, so the preview is still on screen and
  // the pre-preview mode is still the truth about where to go back to. These
  // pin that a failed resolution is recoverable rather than terminal.

  @Test func aFailedExpiryRevertStaysRevertibleAndRecovers() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    _ = await session.begin(mode: mode(2), on: 7)
    fake.failWith = DisplayConfigError(cgErrorCode: 1001)

    #expect(await session.tick() == .failed(DisplayConfigError(cgErrorCode: 1001)))
    #expect(await session.hasOutstandingPreview)
    #expect(await session.tick() == nil) // the countdown fires once, not forever

    fake.failWith = nil // CoreGraphics recovers
    #expect(await session.revert(answer(2)) == .reverted)
    #expect(fake.applied.last == .init(modeID: 1, scope: .session))
    #expect(await session.hasOutstandingPreview == false)
  }

  /// After the expiry revert throws, a fresh preview must still fall back to the
  /// mode the user started on, not to the unapproved preview on screen.
  @Test func aFailedResolutionDoesNotLoseTheOriginalMode() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    _ = await session.begin(mode: mode(2), on: 7)
    fake.failWith = DisplayConfigError(cgErrorCode: 1001)
    #expect(await session.tick() == .failed(DisplayConfigError(cgErrorCode: 1001)))

    fake.failWith = nil
    _ = await session.begin(mode: mode(3), on: 7) // user tries a different mode
    #expect(await session.revert(answer(3)) == .reverted)
    #expect(fake.applied.last == .init(modeID: 1, scope: .session))
  }

  @Test func aFailedCommitLeavesThePreviewRevertible() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    fake.failWith = DisplayConfigError(cgErrorCode: 1001)

    #expect(await session.confirm(answer(2)) == .failed(DisplayConfigError(cgErrorCode: 1001)))
    #expect(await session.hasOutstandingPreview)

    fake.failWith = nil
    #expect(await session.revert(answer(2)) == .reverted)
    #expect(fake.applied.last == .init(modeID: 1, scope: .session))
  }

  /// A commit that could not be made permanent leaves the display on a mode
  /// held only by process scope, so the countdown stays armed and still falls
  /// back to something the user can definitely see.
  @Test func aFailedCommitLeavesTheCountdownRunningSoItStillFallsBack() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 2)
    _ = await session.begin(mode: mode(2), on: 7)
    fake.failWith = DisplayConfigError(cgErrorCode: 1001)
    #expect(await session.confirm(answer(2)) == .failed(DisplayConfigError(cgErrorCode: 1001)))

    fake.failWith = nil
    #expect(await session.tick() == nil)
    #expect(await session.tick() == .reverted)
    #expect(fake.applied.last == .init(modeID: 1, scope: .session))
  }

  /// Refuse rather than report success: previewing display 8 while display 7
  /// cannot be restored would strand 7 on an unapproved mode silently.
  @Test func previewingAnotherDisplayIsRefusedWhenTheFirstCannotBeReverted() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    fake.failWith = DisplayConfigError(cgErrorCode: 1001)
    fake.failOnlyDisplay = 7

    let result = await session.begin(mode: mode(3), on: 8)
    #expect(result.failureError == DisplayConfigError(cgErrorCode: 1001))
    #expect(fake.applied == [.init(modeID: 2, scope: .preview)]) // 8 never previewed

    fake.failWith = nil
    #expect(await session.revert(answer(2)) == .reverted) // 7 is still the outstanding one
    #expect(fake.applied.last == .init(modeID: 1, scope: .session))
    #expect(fake.appliedDisplayIDs.last == 7)
  }

  /// A `begin()` that fails establishes nothing, so it must not erase what the
  /// session already reported: a commit followed by a failed begin would leave the
  /// session claiming a reversion, the opposite of what happened to the screen.
  /// Both of `begin()`'s failure exits are exercised.
  @Test func aFailedBeginDoesNotEraseTheOutcomeAlreadyReported() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    #expect(await session.confirm(answer(2)) == .committed)

    fake.current = nil // no readable fallback: begin refuses before applying
    var result = await session.begin(mode: mode(3), on: 7)
    #expect(result.failureError == DisplayConfigError(cgErrorCode: CGError.failure.rawValue))
    #expect(await session.confirm(answer(3)) == .committed)
    #expect(await session.revert(answer(3)) == .committed)

    fake.current = mode(2)
    fake.failWith = DisplayConfigError(cgErrorCode: 1001) // the apply itself throws
    result = await session.begin(mode: mode(3), on: 7)
    #expect(result.failureError == DisplayConfigError(cgErrorCode: 1001))
    #expect(await session.confirm(answer(3)) == .committed)
  }

  /// The shipped countdown, pinned: every other test passes an explicit
  /// `countdownSeconds`. Thirty seconds is a product decision, matching
  /// `MirrorPreviewSession`.
  @Test func theDefaultCountdownIsThirtySeconds() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    #expect(await session.secondsRemaining == 30)
  }

  @Test func theCountdownStopsBeingReportedOnceResolved() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 15)
    _ = await session.begin(mode: mode(2), on: 7)
    #expect(await session.secondsRemaining == 15)
    #expect(await session.tick() == nil)
    #expect(await session.secondsRemaining == 14)
    _ = await session.confirm(answer(2))
    #expect(await session.secondsRemaining == 0)
  }

  // MARK: - State a UI rebuilds itself from

  @Test func theSessionReportsWhatIsPreviewedSoAUINeverHasToRemember() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 15)
    #expect(await session.previewedMode == nil)
    #expect(await session.isCountingDown == false)

    _ = await session.begin(mode: mode(2), on: 7)
    #expect(await session.previewedMode == PreviewedMode(displayID: 7, mode: mode(2)))
    #expect(await session.isCountingDown)

    _ = await session.confirm(answer(2))
    #expect(await session.previewedMode == nil)
    #expect(await session.isCountingDown == false)
  }

  /// A failed expiry disarms the countdown; a failed commit does not. A UI that
  /// inferred either one would show a countdown that never fires, or hide one
  /// that will.
  @Test func aFailedExpiryStopsCountingDownWhileAFailedCommitKeepsCounting() async {
    let expiry = FakeConfigurator.online(7, 8, 42)
    expiry.current = mode(1)
    let expirySession = ModePreviewSession(configurator: expiry, countdownSeconds: 1)
    _ = await expirySession.begin(mode: mode(2), on: 7)
    expiry.failWith = DisplayConfigError(cgErrorCode: 1001)
    #expect(await expirySession.tick() == .failed(DisplayConfigError(cgErrorCode: 1001)))
    #expect(await expirySession.hasOutstandingPreview)
    #expect(await expirySession.isCountingDown == false)

    let commit = FakeConfigurator.online(7, 8, 42)
    commit.current = mode(1)
    let commitSession = ModePreviewSession(configurator: commit, countdownSeconds: 15)
    _ = await commitSession.begin(mode: mode(2), on: 7)
    commit.failWith = DisplayConfigError(cgErrorCode: 1001)
    #expect(await commitSession.confirm(answer(2)) == .failed(DisplayConfigError(cgErrorCode: 1001)))
    #expect(await commitSession.isCountingDown)
  }

  /// A departed display cannot be reverted onto. Without `discard`, `begin()`
  /// on any OTHER display reverts the outstanding preview first, fails, and
  /// refuses — so one unplug would wedge mode switching for the whole session.
  @Test func discardingADepartedDisplayAppliesNothingAndUnblocksOtherDisplays() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 15)
    _ = await session.begin(mode: mode(2), on: 7)
    let appliedBefore = fake.applied

    #expect(await session.discard(displayID: 9) == false) // not that display
    #expect(await session.discard(displayID: 7))
    #expect(fake.applied == appliedBefore) // nothing was applied to a dead display
    #expect(await session.hasOutstandingPreview == false)
    #expect(await session.isCountingDown == false)
    #expect(await session.tick() == nil)

    fake.current = mode(5)
    #expect(await session.begin(mode: mode(6), on: 8).failureError == nil)
    #expect(await session.previewedMode == PreviewedMode(displayID: 8, mode: mode(6)))
  }

  // MARK: - An answer only resolves the preview it was given for

  /// The worst failure this type can produce: the user clicks Keep on a banner
  /// naming one mode, a second selection lands in between, and the mode they never
  /// saw becomes permanent at session scope while the UI reports success. Ordering
  /// cannot prevent it, since the click runs one turn before the call, so the
  /// answer carries what it was about and the session refuses it.
  @Test func anAnswerForASupersededPreviewCommitsNothing() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    _ = await session.begin(mode: mode(3), on: 7) // a second selection lands

    #expect(await session.confirm(answer(2)) == .stale)
    #expect(fake.applied.allSatisfy { $0.scope == .preview }) // nothing committed
    // Untouched and still resolvable: the preview that IS outstanding keeps its
    // countdown and its fallback.
    #expect(await session.previewedMode == PreviewedMode(displayID: 7, mode: mode(3)))
    #expect(await session.isCountingDown)
    #expect(await session.confirm(answer(3)) == .committed)
    #expect(fake.applied.last == .init(modeID: 3, scope: .session))
  }

  /// Same rule for the other answer, across displays: a revert aimed at the
  /// display the banner named must not restore a different display.
  @Test func aRevertForAnotherDisplaysPreviewRestoresNothing() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 15)
    _ = await session.begin(mode: mode(2), on: 7)
    _ = await session.begin(mode: mode(3), on: 8) // 7 is reverted and released
    let appliedBefore = fake.applied

    #expect(await session.revert(answer(2, on: 7)) == .stale)
    #expect(fake.applied == appliedBefore)
    #expect(await session.previewedMode == PreviewedMode(displayID: 8, mode: mode(3)))
    #expect(await session.isCountingDown)
    #expect(await session.revert(answer(3, on: 8)) == .reverted)
    #expect(fake.appliedDisplayIDs.last == 8)
  }

  /// A stale answer must not be mistaken for the retry path either: after a
  /// failed commit the banner is still showing the SAME preview, so its answer
  /// still matches and recovery keeps working.
  @Test func theRetryPathStillMatchesAfterAFailedResolution() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    fake.failWith = DisplayConfigError(cgErrorCode: 1001)
    #expect(await session.confirm(answer(2)) == .failed(DisplayConfigError(cgErrorCode: 1001)))

    fake.failWith = nil
    #expect(await session.confirm(answer(2)) == .committed)
  }
}

extension ModePreviewSessionTests {
  private func distinctMode(
    _ id: Int32, width: Int, height: Int,
    provenance: ModeProvenance = .coreGraphics
  ) -> DisplayMode {
    DisplayMode(
      ioModeID: id, logicalWidth: width, logicalHeight: height,
      pixelWidth: width * 2, pixelHeight: height * 2,
      refreshHz: 60, isNative: false, provenance: provenance)
  }

  @Test(arguments: [false, true], [1, 3])
  func readbackSettlesAfterTheLastNotification(reverse: Bool, settledAt: Int) async throws {
    let small = distinctMode(131, width: 1920, height: 1080)
    let large = DisplayMode(ioModeID: 181, logicalWidth: 3008, logicalHeight: 1692,
      pixelWidth: 6016, pixelHeight: 3384, refreshHz: 240, isNative: false)
    let (original, target) = reverse ? (large, small) : (small, large)
    let fake = FakeConfigurator.online(7)
    fake.current = original
    fake.divergeNextApplyTo = original
    let session = ModePreviewSession(configurator: fake)
    try await session.begin(mode: target, on: 7).get()
    let recovery = try #require(await session.previewedMode)
    for _ in 0..<5 { #expect(await session.recheckRecovery(on: 7) == false) }

    for _ in 1..<settledAt { #expect(await session.tick() == nil) }
    #expect(await session.previewedMode?.unhonouredCommit != nil)
    fake.current = target
    #expect(await session.tick() == nil)
    let preview = try #require(await session.previewedMode)
    #expect(preview.unhonouredCommit == nil)
    #expect(await session.secondsRemaining == 30)
    #expect(await session.latestRecoveryCheck?.verified == true)
    #expect(await session.confirm(recovery) == .stale)
    #expect(fake.applied == [.init(modeID: target.ioModeID, scope: .preview)])
    #expect(await session.revert(preview) == .reverted)
    #expect(fake.current == original)
  }

  @Test(arguments: [true, false])
  func aRecoveredPreviewMustStillBeVisibleAtKeep(readable: Bool) async throws {
    let original = distinctMode(1, width: 1920, height: 1080)
    let target = distinctMode(2, width: 3008, height: 1692)
    let fake = FakeConfigurator.online(7)
    fake.current = original
    fake.divergeNextApplyTo = original
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 4)
    try await session.begin(mode: target, on: 7).get()
    fake.current = target
    #expect(await session.tick() == nil)
    let recovered = try #require(await session.previewedMode)
    #expect(recovered.unhonouredCommit == nil)

    fake.current = readable ? original : nil
    guard case let .failed(error) = await session.confirm(recovered) else {
      Issue.record("Keep reapplied a mode that was only briefly visible on recheck")
      return
    }
    #expect(error.unhonouredCommit?.achieved == fake.current)
    #expect(await session.previewedMode?.unhonouredCommit != nil)
    #expect(await session.isCountingDown)
    fake.current = target
    #expect(await session.recheckRecovery(on: 7) == false)
    #expect(fake.applied == [.init(modeID: 2, scope: .preview)])
    #expect(await session.revert(recovered) == .reverted)
    #expect(fake.current == original)
  }

  @Test func stuckPreviewHasBoundedRechecksAndKeepsItsOriginalDeadline() async throws {
    let fake = FakeConfigurator.online(7)
    fake.current = distinctMode(1, width: 1920, height: 1080)
    fake.divergeNextApplyTo = fake.current
    let session = ModePreviewSession(configurator: fake)
    try await session.begin(mode: distinctMode(2, width: 3008, height: 1692), on: 7).get()
    for _ in 1..<30 { #expect(await session.tick() == nil) }
    #expect(await session.latestRecoveryCheck?.number == 2)
    #expect(await session.secondsRemaining == 1)
    #expect(fake.applied == [.init(modeID: 2, scope: .preview)])
    #expect(await session.tick() == .reverted)
    #expect(await session.latestRecoveryCheck?.number == 3)
    #expect(fake.applied.last == .init(modeID: 1, scope: .session))
  }

  @Test func lateLandingAtExpiryRearmsOnlyOnceAndStillRevertsWhenUnanswered() async throws {
    let original = distinctMode(1, width: 1920, height: 1080)
    let target = distinctMode(2, width: 3008, height: 1692)
    let fake = FakeConfigurator.online(7)
    fake.current = original
    fake.divergeNextApplyTo = original
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 2)
    _ = await session.begin(mode: target, on: 7)
    let recovery = try #require(await session.previewedMode)
    #expect(await session.tick() == nil)
    #expect(await session.secondsRemaining == 1)
    #expect(await session.latestRecoveryCheck?.verified == false)
    fake.current = target
    #expect(await session.tick() == nil)
    #expect(await session.secondsRemaining == 2)
    #expect(await session.previewedMode?.unhonouredCommit == nil)
    #expect(await session.confirm(recovery) == .stale)
    #expect(await session.tick() == nil)
    #expect(await session.tick() == .reverted)
    #expect(fake.current == original)
    #expect(await session.latestRecoveryCheck?.verified == true)
    #expect(await session.latestRecoveryCheck?.number == 2)
    _ = await session.begin(mode: target, on: 7)
    #expect(await session.latestRecoveryCheck == nil)
  }

  @Test func lateRevealedModeRequiresThePreviewedHandle() async {
    let original = distinctMode(1, width: 1920, height: 1080)
    let requested = distinctMode(2, width: 3008, height: 1692, provenance: .coreGraphicsServices)
    let fake = FakeConfigurator.online(7)
    fake.current = original
    fake.divergeNextApplyTo = original
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 2)
    _ = await session.begin(mode: requested, on: 7)
    fake.current = distinctMode(3, width: 3008, height: 1692)
    #expect(await session.recheckRecovery(on: 7) == false)
    #expect(await session.previewedMode?.unhonouredCommit != nil)
    // Raw readback reports the revealed ID as a CoreGraphics mode.
    fake.current = distinctMode(2, width: 3008, height: 1692)
    #expect(await session.recheckRecovery(on: 7) == true)
    #expect(await session.revert(PreviewedMode(displayID: 7, mode: requested)) == .reverted)
  }

  @Test func timingThatDisappearsDuringApplyCannotVerifyALateLanding() async {
    let original = distinctMode(1, width: 1920, height: 1080)
    let target = distinctMode(2, width: 3008, height: 1692)
    let fake = FakeConfigurator.online(7)
    fake.current = original
    fake.nextCommittedError = DisplayConfigError(unhonouredCommit: .init(
      requested: target, achieved: original, hadScanout: true))
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    _ = await session.begin(mode: target, on: 7)
    fake.current = target
    #expect(await session.recheckRecovery(on: 7) == false)
    #expect(await session.tick() == .reverted)
    #expect(fake.current == original)
    #expect(await session.latestRecoveryCheck?.number == 2)
    #expect(await session.latestRecoveryCheck?.verified == false)
    #expect(await session.latestRecoveryCheck?.achieved == target)
  }

  @Test func refusedRevertNeverReopensARecoveryForKeep() async throws {
    let original = distinctMode(1, width: 1920, height: 1080)
    let target = distinctMode(2, width: 3008, height: 1692)
    let fake = FakeConfigurator.online(7)
    fake.current = original
    fake.divergeNextApplyTo = original
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    _ = await session.begin(mode: target, on: 7)
    let recovery = try #require(await session.previewedMode)
    let refusal = DisplayConfigError(cgErrorCode: -1)
    fake.failWith = refusal
    #expect(await session.revert(recovery) == .failed(refusal))
    fake.failWith = nil
    fake.current = target
    #expect(await session.recheckRecovery(on: 7) == false)
    #expect(await session.previewedMode?.unhonouredCommit != nil)
    #expect(await session.tick() == .reverted)
    #expect(fake.current == original)
  }

  @Test func aScanoutFailureCannotBePromotedByFramebufferReadback() async {
    let original = distinctMode(1, width: 1920, height: 1080)
    let target = distinctMode(2, width: 3008, height: 1692)
    let fake = FakeConfigurator.online(7)
    fake.current = target
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    let commit = DisplayConfigError.UnhonouredCommit(requested: target, achieved: target,
      scanoutTiming: .init(width: 1280, height: 720, refreshHz: 60))
    let identity = fake.displays()[0].identity
    #expect(await session.retainRecovery(after: commit, previousMode: original, on: 7, identity: identity))
    #expect(await session.recheckRecovery(on: 7) == false)
    #expect(await session.tick() == .reverted)
    #expect(fake.current == original)
  }

  @Test func keepCannotCommitARevealedModeThatWasNeverPreviewed() async {
    let original = distinctMode(1, width: 1720, height: 720)
    let requested = distinctMode(
      2, width: 2048, height: 858, provenance: .coreGraphicsServices)
    let actuallyPreviewed = distinctMode(9, width: 1920, height: 804)
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = original
    fake.divergeNextApplyTo = actuallyPreviewed
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 30)
    let started = await session.begin(mode: requested, on: 7)
    #expect(started.failureError == nil)
    #expect(fake.current == actuallyPreviewed)
    #expect(fake.applied == [.init(modeID: requested.ioModeID, scope: .preview)])
    #expect(await session.previewedMode?.unhonouredCommit?.achieved == actuallyPreviewed)

    let answer = PreviewedMode(displayID: 7, mode: requested)
    let outcome = await session.confirm(answer)

    // This answer was given while another mode was visible. Only a fresh
    // preview can make the requested mode eligible for a session commit.
    #expect(outcome != .committed)
    #expect(!fake.applied.contains(.init(modeID: requested.ioModeID, scope: .session)))
    #expect(await session.hasOutstandingPreview)
    #expect(await session.isCountingDown)

    // A rejected Keep preserves the original rollback.
    #expect(await session.revert(answer) == .reverted)
    #expect(fake.current == original)
  }

  @Test func achievedEvidenceFollowsRepeatedCommittedFailures() async {
    let original = distinctMode(1, width: 1720, height: 720)
    let requested = distinctMode(2, width: 2048, height: 858)
    let firstAchieved = distinctMode(9, width: 1920, height: 804)
    let secondAchieved = distinctMode(8, width: 1280, height: 536)
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = original
    fake.divergeNextApplyTo = firstAchieved
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 30)
    let started = await session.begin(mode: requested, on: 7)
    #expect(started.failureError == nil)
    #expect(await session.previewedMode?.unhonouredCommit?.achieved == firstAchieved)

    fake.divergeNextApplyTo = secondAchieved
    let answer = PreviewedMode(displayID: 7, mode: requested)
    let outcome = await session.revert(answer)
    let secondFailure = DisplayConfigError(
      unhonouredCommit: .init(requested: original, achieved: secondAchieved))
    #expect(outcome == .failed(secondFailure))
    #expect(fake.current == secondAchieved)
    #expect(await session.hasOutstandingPreview)

    // All three confirmation surfaces use this field for the present-tense
    // sentence identifying the resolution the display is showing.
    #expect(await session.previewedMode?.unhonouredCommit?.achieved == secondAchieved)

    // A later refusal moves nothing and must not erase the latest observation.
    fake.failWith = DisplayConfigError(cgErrorCode: CGError.cannotComplete.rawValue)
    _ = await session.revert(answer)
    #expect(fake.current == secondAchieved)
    #expect(await session.previewedMode?.unhonouredCommit?.achieved == secondAchieved)
  }
}

extension ModePreviewSessionTests {
  @Test func theOppositeRefreshVariantCannotPromoteARejectedPreview() async throws {
    let fake = FakeConfigurator.online(7)
    let prior = distinctMode(1, width: 1920, height: 1080)
    fake.current = prior
    fake.nextCommittedError = .init(unhonouredCommit: .init(
      requested: mode(2), achieved: prior, selection: .init(id: 4, count: 2, variable: false)))
    let session = ModePreviewSession(configurator: fake)
    try await session.begin(mode: mode(2), on: 7).get()
    fake.current = mode(2) // Same size and rate, but the variable twin.
    #expect(await session.recheckRecovery(on: 7) == false)
    #expect(await session.previewedMode?.unhonouredCommit != nil)
    fake.current = mode(4)
    #expect(await session.recheckRecovery(on: 7))
    #expect(await session.revert(answer(2)) == .reverted)
    #expect(fake.current == prior)
  }

  @Test func aDelayedRecoveryAnswerCannotKeepAFreshPreviewOfTheSameMode() async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    fake.divergeNextApplyTo = mode(9)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    let recoveryAnswer = try #require(await session.previewedMode)
    _ = await session.begin(mode: mode(2), on: 7)
    let before = fake.applied
    #expect(await session.confirm(recoveryAnswer) == .stale)
    #expect(fake.applied == before)
    #expect(await session.isCountingDown)
    #expect(await session.confirm(answer(2)) == .committed)
  }

  @Test func aFailedKeepUpdatesEvidenceAndRefusesADelayedSecondKeep() async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 7)
    let renderedBeforeFailure = try #require(await session.previewedMode)
    fake.divergeNextApplyTo = mode(9)
    let failure = PreviewOutcome.failed(
      DisplayConfigError(unhonouredCommit: .init(requested: mode(2), achieved: mode(9))))
    #expect(await session.confirm(renderedBeforeFailure) == failure)
    #expect(await session.previewedMode?.unhonouredCommit?.achieved == mode(9))
    let before = fake.applied
    #expect(await session.confirm(renderedBeforeFailure) == failure)
    #expect(fake.applied == before)
    #expect(await session.isCountingDown)
    #expect(await session.revert(renderedBeforeFailure) == .reverted)
    #expect(fake.current == mode(1))
  }

  @Test func aRefusedFreshPreviewPreservesRecoveryEvidenceAndTheFallback() async {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    fake.divergeNextApplyTo = mode(9)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    _ = await session.begin(mode: mode(2), on: 7)
    fake.failWith = DisplayConfigError(cgErrorCode: 1001)
    #expect(await session.begin(mode: mode(3), on: 7).failureError != nil)
    #expect(await session.previewedMode?.unhonouredCommit?.achieved == mode(9))
    #expect(await session.confirm(answer(3)) == .stale)
    fake.failWith = nil
    #expect(await session.tick() == .reverted)
    #expect(fake.current == mode(1))
  }
}

@Suite("Scan-out preview recovery")
struct ScanoutPreviewRecoveryTests {
  private func mode(_ id: Int32) -> DisplayMode {
    DisplayMode(ioModeID: id, logicalWidth: 3440, logicalHeight: 1440,
      pixelWidth: id == 1 ? 3440 : 6880, pixelHeight: id == 1 ? 1440 : 2880,
      refreshHz: id == 1 ? 144 : 120, isNative: id == 1,
      provenance: id == 1 ? .coreGraphics : .coreGraphicsServices)
  }

  @Test(arguments: [false, true])
  func immediateTimingRollbackNeverTargetsAReplacement(duringKeep: Bool) async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    let original = DisplayConfigIdentity(vendor: 1, model: 2, serial: 3, isBuiltIn: false)
    let replacement = DisplayConfigIdentity(vendor: 1, model: 2, serial: 4, isBuiltIn: false)
    fake.configuredDisplays = [ConfiguredDisplay(id: 42, identity: original, name: "Panel", isBuiltIn: false)]
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    if duringKeep { _ = await session.begin(mode: mode(2), on: 42) }
    fake.nextCommittedError = DisplayConfigError(unhonouredCommit: .init(
      requested: mode(2), achieved: mode(2),
      scanoutTiming: ScanoutTiming(width: 1280, height: 1024, refreshHz: 120)))
    fake.replacementAfterCommittedError = ConfiguredDisplay(
      id: 42, identity: replacement, name: "Replacement", isBuiltIn: false)
    let error: DisplayConfigError
    if duringKeep {
      let preview = try #require(await session.previewedMode)
      guard case let .failed(failure) = await session.confirm(preview) else {
        Issue.record("The departed panel's failed commit must remain a failure")
        return
      }
      error = failure
    } else {
      guard case let .failure(failure) = await session.begin(mode: mode(2), on: 42) else {
        Issue.record("The departed panel must not leave recovery on its replacement")
        return
      }
      error = failure
    }
    #expect(error.unhonouredCommit?.fallbackRestored == false)
    #expect(!fake.applied.contains { $0.modeID == 1 })
    #expect(await !session.hasOutstandingPreview)
  }

  @Test func aSecondSelectionPreservesTheOriginalDisplayIdentity() async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    let original = DisplayConfigIdentity(vendor: 1, model: 2, serial: 3, isBuiltIn: false)
    let replacement = DisplayConfigIdentity(vendor: 1, model: 2, serial: 4, isBuiltIn: false)
    fake.configuredDisplays = [ConfiguredDisplay(id: 42, identity: original, name: "Panel", isBuiltIn: false)]
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    _ = await session.begin(mode: mode(2), on: 42)
    _ = await session.begin(mode: mode(3), on: 42)
    fake.configuredDisplays = [ConfiguredDisplay(id: 42, identity: replacement, name: "Replacement", isBuiltIn: false)]
    _ = await session.tick()
    #expect(fake.applied.map(\.modeID) == [2, 3])
    #expect(await !session.hasOutstandingPreview)
  }

  @Test(arguments: [false, true])
  func aReplacementCannotReceiveACommittedOutcome(duringApply: Bool) async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    let original = DisplayConfigIdentity(vendor: 1, model: 2, serial: 3, isBuiltIn: false)
    let replacement = ConfiguredDisplay(id: 42,
      identity: DisplayConfigIdentity(vendor: 1, model: 2, serial: 4, isBuiltIn: false),
      name: "Replacement", isBuiltIn: false)
    fake.configuredDisplays = [ConfiguredDisplay(id: 42, identity: original, name: "Panel", isBuiltIn: false)]
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 42)
    let preview = try #require(await session.previewedMode)
    if duringApply { fake.replacementAfterSuccessfulApply = replacement }
    else { fake.configuredDisplays = [replacement] }

    #expect(await session.confirm(preview) == .stale)
    #expect(await !session.hasOutstandingPreview)
    #expect(await session.confirm(preview) == .stale)
  }

  @Test func failedImmediateRestoreKeepsRecoveryCountdownAndOriginalFallback() async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    fake.nextCommittedError = DisplayConfigError(unhonouredCommit: .init(
      requested: mode(2), achieved: mode(2),
      scanoutTiming: ScanoutTiming(width: 2560, height: 1440, refreshHz: 120)))
    fake.failAfterCommittedError = DisplayConfigError(cgErrorCode: 1001)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    guard case .success = await session.begin(mode: mode(2), on: 42) else {
      Issue.record("A failed fallback must retain a recovery preview")
      return
    }
    let preview = try #require(await session.previewedMode)
    #expect(preview.unhonouredCommit?.scanoutTiming?.width == 2560)
    #expect(await session.isCountingDown)
    #expect(await session.confirm(preview) != .committed)
    fake.failWith = nil
    #expect(await session.tick() == .reverted)
    #expect(fake.current == mode(1))
  }

  @Test func timingMismatchDuringKeepRestoresTheOriginalMode() async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 42)
    let preview = try #require(await session.previewedMode)
    fake.nextCommittedError = DisplayConfigError(unhonouredCommit: .init(
      requested: mode(2), achieved: mode(2),
      scanoutTiming: ScanoutTiming(width: 2560, height: 1440, refreshHz: 120)))
    guard case let .failed(error) = await session.confirm(preview) else {
      Issue.record("A mismatched keep must report the timing failure")
      return
    }
    #expect(error.unhonouredCommit?.fallbackRestored == true)
    #expect(fake.current == mode(1))
    #expect(await !session.hasOutstandingPreview)
  }

  @Test func wrongWireTimingRestoresCapturedModeImmediately() async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    fake.nextCommittedError = DisplayConfigError(unhonouredCommit: .init(
      requested: mode(2), achieved: mode(2),
      scanoutTiming: ScanoutTiming(width: 2560, height: 1440, refreshHz: 120)))
    let session = ModePreviewSession(configurator: fake)
    let result = await session.begin(mode: mode(2), on: 42)
    guard case let .failure(error) = result else {
      Issue.record("A cropped timing must revert and report a failed selection immediately")
      return
    }
    #expect(error.unhonouredCommit?.fallbackRestored == true)
    #expect(error.unhonouredCommit?.scanoutTiming?.width == 2560)
    #expect(fake.current == mode(1))
    #expect(fake.applied.map(\.modeID) == [2, 1])
    #expect(await !session.hasOutstandingPreview)
  }

  @Test func unattendedRecoveryExpiresOntoItsOriginalFallback() async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    let identity = DisplayConfigIdentity(vendor: 1, model: 2, serial: 3, isBuiltIn: false)
    fake.configuredDisplays = [ConfiguredDisplay(id: 42, identity: identity, name: "Panel", isBuiltIn: false)]
    fake.current = mode(2)
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    let commit = DisplayConfigError.UnhonouredCommit(requested: mode(2), achieved: mode(2),
      scanoutTiming: ScanoutTiming(width: 1280, height: 1024, refreshHz: 60))
    #expect(await session.retainRecovery(after: commit, previousMode: mode(1), on: 42, identity: identity))
    let recovery = try #require(await session.previewedMode)
    #expect(await session.confirm(recovery) != .committed)
    #expect(fake.applied.isEmpty)
    #expect(await session.tick() == .reverted)
    #expect(fake.current == mode(1))
    #expect(await !session.hasOutstandingPreview)
  }

  @Test func unattendedRecoveryCannotOverwriteAnExistingPreview() async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    fake.current = mode(1)
    let identity = DisplayConfigIdentity(vendor: 1, model: 2, serial: 3, isBuiltIn: false)
    fake.configuredDisplays = [ConfiguredDisplay(id: 42, identity: identity, name: "Panel", isBuiltIn: false)]
    let session = ModePreviewSession(configurator: fake)
    _ = await session.begin(mode: mode(2), on: 42)
    let preview = try #require(await session.previewedMode)
    let commit = DisplayConfigError.UnhonouredCommit(requested: mode(3), achieved: mode(3))
    #expect(await !session.retainRecovery(after: commit, previousMode: mode(3), on: 42, identity: identity))
    #expect(await session.previewedMode == preview)
    #expect(await session.revert(preview) == .reverted)
    #expect(fake.current == mode(1))
  }

  @Test func unattendedRecoveryNeverAppliesToAReplacementDisplay() async throws {
    let fake = FakeConfigurator.online(7, 8, 42)
    let original = DisplayConfigIdentity(vendor: 1, model: 2, serial: 3, isBuiltIn: false)
    let replacement = DisplayConfigIdentity(vendor: 1, model: 2, serial: 4, isBuiltIn: false)
    fake.configuredDisplays = [ConfiguredDisplay(id: 42, identity: original, name: "Panel", isBuiltIn: false)]
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    let commit = DisplayConfigError.UnhonouredCommit(requested: mode(2), achieved: mode(2))
    #expect(await session.retainRecovery(after: commit, previousMode: mode(1), on: 42, identity: original))
    fake.configuredDisplays = [ConfiguredDisplay(id: 42, identity: replacement, name: "Replacement", isBuiltIn: false)]
    #expect(await session.tick() == .stale)
    #expect(fake.applied.isEmpty)
    #expect(await !session.hasOutstandingPreview)
  }

  @Test func aMismatchReadingOnThePreviousModeCannotStrandThePreview() async {
    let fake = WithholdingConfigurator(current: mode(1), mismatched: [1, 2])
    let gate = DisplayReconfigurationGate()
    let session = ModePreviewSession(configurator: fake, countdownSeconds: 1)
    #expect(await gate.claim(.displayModes) == .granted)
    // The coordinator's funnel: the claim goes back once nothing is outstanding.
    let releaseIfIdle = {
      if await session.previewedMode == nil { await gate.release(.displayModes) }
    }

    _ = await session.begin(mode: mode(2), on: 42)
    await releaseIfIdle()
    if await session.previewedMode != nil {
      _ = await session.tick()
      await releaseIfIdle()
    }

    #expect(await session.previewedMode == nil)
    #expect(await gate.holder == nil)
    #expect(fake.current == mode(1))
    #expect(fake.withheld == [mode(2).descriptor])
  }
}

/// The real configurator's quarantine without hardware: its own guard decides
/// what is withheld and refused, reading a timing that follows the committed
/// mode, so this fake reimplements none of that branching.
///
/// `@unchecked Sendable`: every stored var is behind `lock`.
final class WithholdingConfigurator: DisplayConfiguring, @unchecked Sendable {
  private let lock = NSLock()
  private var _current: DisplayMode
  private var _withheld: Set<DisplayModeDescriptor> = []
  private let mismatched: Set<Int32>
  private var real: CoreGraphicsDisplayConfigurator!
  private var clock: TimeInterval = 0
  private let display = ConfiguredDisplay(
    id: 42, identity: DisplayConfigIdentity(vendor: 1, model: 2, serial: 3, isBuiltIn: false),
    name: "Panel", isBuiltIn: false)

  init(current: DisplayMode, mismatched: Set<Int32>) {
    _current = current
    self.mismatched = mismatched
    real = CoreGraphicsDisplayConfigurator(scanout: .init(
      location: { _ in "IOService:/port1/AppleCLCD2" },
      read: { [unowned self] _, _ in timing(of: self.current) },
      hardwareIdentity: { _ in "1:2:3" },
      now: { [unowned self] in Date(timeIntervalSince1970: lock.withLock { clock }) },
      sleep: { [unowned self] interval in lock.withLock { clock += interval } }))
  }

  /// A mismatched mode drives a foreign timing at its own rate, so the reading
  /// moves with the mode and a stale record never stands in for a fresh one.
  private func timing(of mode: DisplayMode) -> ScanoutTiming {
    mismatched.contains(mode.ioModeID)
      ? ScanoutTiming(width: 2560, height: 1440, refreshHz: mode.refreshHz)
      : ScanoutTiming(width: 3440, height: 1440, refreshHz: mode.refreshHz)
  }

  var current: DisplayMode { lock.withLock { _current } }
  var withheld: Set<DisplayModeDescriptor> { lock.withLock { _withheld } }

  func displays() -> [ConfiguredDisplay] { [display] }
  func modes(for _: CGDirectDisplayID) -> [DisplayMode] { [] }
  func currentMode(for _: CGDirectDisplayID) -> DisplayMode? { current }
  func nativePixels(for _: CGDirectDisplayID) -> (width: Int, height: Int)? { (3440, 1440) }

  func apply(_ mode: DisplayMode, to displayID: CGDirectDisplayID, scope _: DisplayConfigScope) throws {
    try perform(mode, on: displayID, enforcesScanout: true)
  }

  func restore(_ mode: DisplayMode, to displayID: CGDirectDisplayID, scope _: DisplayConfigScope) throws {
    try perform(mode, on: displayID, enforcesScanout: false)
  }

  private func perform(_ mode: DisplayMode, on displayID: CGDirectDisplayID, enforcesScanout: Bool) throws {
    do {
      try real.guardedApply(mode, to: displayID, enforcesScanout: enforcesScanout,
        nativePixels: { (3440, 1440) }, achieved: { self.current }) {
        lock.withLock { _current = mode }
      }
    } catch let error as DisplayConfigError where error.unhonouredCommit?.scanoutTiming != nil {
      lock.withLock { _ = _withheld.insert(mode.descriptor) }
      throw error
    }
  }

  func applyMirroring(_: [MirrorChange], scope _: DisplayConfigScope) throws {}
  var revealsHiddenModes: Bool { true }
  var guardsWireTiming: Bool { true }
  func modesWithheldByWireTimingGuard(for _: CGDirectDisplayID) -> Int { withheld.count }
  var canRotate: Bool { false }
  func rotation(of _: CGDirectDisplayID) -> DisplayRotation? { .standard }
  func applyRotation(_: DisplayRotation, to _: CGDirectDisplayID) throws {}
}
