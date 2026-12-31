import Foundation
import CoreGraphics
import Testing
@testable import CandelaKit

struct GuardedModePreviewTests {
  let low = DisplayMode(ioModeID: 131, logicalWidth: 1920, logicalHeight: 1080, pixelWidth: 3840,
                        pixelHeight: 2160, refreshHz: 60, isNative: true)
  let high = DisplayMode(ioModeID: 181, logicalWidth: 3008, logicalHeight: 1692, pixelWidth: 6016,
                         pixelHeight: 3384, refreshHz: 240, isNative: false)
  let middle = DisplayMode(ioModeID: 187, logicalWidth: 3008, logicalHeight: 1692, pixelWidth: 6016,
                           pixelHeight: 3384, refreshHz: 60, isNative: false)

  func panel(_ mode: DisplayMode) -> FakeConfigurator {
    let fake = FakeConfigurator.online(3)
    fake.current = mode
    fake.available = [low, high, middle]
    return fake
  }

  func session(_ fake: FakeConfigurator) -> ModePreviewSession {
    ModePreviewSession(configurator: fake, countdownSeconds: 3, protection: .init(arm: { _ in GuardProcess() }))
  }

  @Test func guardedSwitchSurvivesSessionReloadWithoutReapplyingOnKeep() async throws {
    for (start, end) in [(low,high),(high,low)] {
      let fake = panel(start)
      let session = session(fake)
      try await session.begin(mode: end, on: 3).get()
      // Reproduce WindowServer validating the saved configuration.
      if fake.applied.last?.scope != .session { fake.current = start }
      #expect(fake.current == end)
      let preview = try #require(await session.previewedMode)
      #expect(await session.confirm(preview) == .committed)
      #expect(fake.applied == [.init(modeID: end.ioModeID, scope: .session)])
    }
  }

  @Test func keepNeverResendsAfterExternalReversal() async throws {
    let fake = panel(low)
    let session = session(fake)
    try await session.begin(mode: high, on: 3).get()
    let preview = try #require(await session.previewedMode)
    fake.current = low
    #expect(await session.confirm(preview) != .committed)
    #expect(fake.current == low)
    #expect(fake.applied.count == 1)
  }

  @Test func unchangedDirectSwitchGetsOneVerifiedPathViaTheLarger60HzMode() async throws {
    for (from, to) in [(low,high),(high,low)] {
      let fake = panel(from)
      fake.divergeNextApplyTo = from
      let session = session(fake)
      try await session.begin(mode: to, on: 3).get()
      let p = try #require(await session.previewedMode)
      #expect(p.unhonouredCommit == nil)
      #expect(fake.applied.map(\.modeID) == [to.ioModeID,187,to.ioModeID])
      #expect(fake.current == to)
      #expect(await session.revert(p) == .reverted)
      #expect(fake.current == from)
    }
  }

  @Test func refusedSecondLegRestoresWithoutOfferingIntermediate() async throws {
    let fake = panel(low)
    fake.divergeNextApplyTo = low
    fake.refuseAfter = 2
    let session = session(fake)
    let result = await session.begin(mode: high, on: 3)
    if case .success = result { Issue.record("A failed second leg must end the attempt") }
    #expect(fake.applied.map(\.modeID) == [181,187,131])
    #expect(fake.current == low)
    #expect(await session.previewedMode == nil)
  }

  @Test func noSecondPathForUnknownResultOrDuplicateBridge() async throws {
    for original in [true,false] {
      let fake = panel(low)
      fake.divergeNextApplyTo = original ? low : middle
      if original { fake.available.append(middle) }
      let session = session(fake)
      try await session.begin(mode: high, on: 3).get()
      #expect(fake.applied.count == 1)
      #expect(await session.previewedMode?.unhonouredCommit != nil)
    }
  }

  @Test func reversalAfterInitialSuccessRemovesKeep() async throws {
    let fake = panel(low)
    let session = session(fake)
    try await session.begin(mode: high, on: 3).get()
    fake.current = low
    _ = await session.tick()
    #expect(await session.previewedMode?.unhonouredCommit != nil)
    #expect(fake.applied.count == 1)
  }

  @Test func sixtyHertzEndpointIsNeverReplayedAsItsOwnIntermediate() async throws {
    let smallFast = DisplayMode(ioModeID: 500, logicalWidth: 1920, logicalHeight: 1080,
      pixelWidth: 3840, pixelHeight: 2160, refreshHz: 240, isNative: true)
    for (from,to) in [(middle,smallFast),(smallFast,middle)] {
      let fake = panel(from)
      fake.available.append(smallFast)
      fake.divergeNextApplyTo = from
      let session = session(fake)
      try await session.begin(mode: to, on: 3).get()
      #expect(fake.applied.map(\.modeID) == [to.ioModeID])
      #expect(await session.previewedMode?.unhonouredCommit != nil)
    }
  }

  @Test func standDownRestoresBeforeReplacingTheSessionPreview() async throws {
    let fake = panel(low)
    let session = session(fake)
    try await session.begin(mode: high, on: 3).get()
    let stale = try #require(await session.previewedMode)
    try await session.begin(mode: middle, on: 3).get()
    #expect(fake.applied.map(\.modeID) == [181,131,187])
    #expect(await session.confirm(stale) == .stale)
    let p = try #require(await session.previewedMode)
    #expect(await session.revert(p) == .reverted)
    #expect(fake.current == low)
  }

  @Test(arguments: [false, true])
  func secondPickCannotFollowAReusedDisplayID(duringRestore: Bool) async throws {
    let fake = panel(low)
    let session = session(fake)
    try await session.begin(mode: high, on: 3).get()
    let replacement = ConfiguredDisplay(id: 3, identity: .init(vendor: 5, model: 6, serial: 7,
      isBuiltIn: false), name: "Replacement", isBuiltIn: false)
    if duringRestore {
      fake.replacementAfterSuccessfulApply = replacement
    } else {
      fake.configuredDisplays = [replacement]
    }

    if case .success = await session.begin(mode: middle, on: 3) {
      Issue.record("The replacement inherited a selection for the old display")
    }
    #expect(fake.applied.map(\.modeID) == (duringRestore ? [high.ioModeID, low.ioModeID] : [high.ioModeID]))
    #expect(await session.hasOutstandingPreview == false)
  }

  @Test func nonInteractiveRequestsAndAmbiguousIdentitiesStayAppOnly() async throws {
    for allowed in [false,true] {
      let fake = panel(low)
      if allowed {
        fake.configuredDisplays.append(.init(id: 4, identity: fake.displays()[0].identity,
                                             name: "Twin", isBuiltIn: false))
      }
      let session = session(fake)
      try await session.begin(mode: high, on: 3, allowProtection: allowed).get()
      #expect(fake.applied.map(\.scope) == [.preview])
    }
  }

  @Test func unexpectedFailureAfterEnteringIntermediateNeverCommitsIt() async throws {
    let fake = panel(low)
    fake.divergeNextApplyTo = low
    fake.nextCommittedError = .init(unhonouredCommit: .init(requested: middle, achieved: nil))
    fake.failAfterCommittedError = .init(cgErrorCode: -1)
    let session = session(fake)
    try await session.begin(mode: high, on: 3).get()
    let p = try #require(await session.previewedMode)
    #expect(p.unhonouredCommit != nil)
    #expect(await session.confirm(p) != .committed)
    fake.failWith = nil
    #expect(await session.revert(p) == .reverted)
    #expect(fake.current == low)
  }

  @Test func expiryAndManualRevertRestoreCapturedMode() async throws {
    for manual in [true,false] {
      let fake = panel(high)
      let session = session(fake)
      try await session.begin(mode: low, on: 3).get()
      let p = try #require(await session.previewedMode)
      if manual {
        #expect(await session.revert(p) == .reverted)
      } else {
        #expect(await session.tick() == nil)
        #expect(await session.tick() == nil)
        #expect(await session.tick() == .reverted)
      }
      #expect(fake.current == high)
      #expect(fake.applied.map(\.scope) == [.session, .session])
      #expect(await session.hasOutstandingPreview == false)
    }
  }

  @Test func unrelatedChangeAndReplacementAreLeftAlone() async throws {
    for replaced in [false,true] {
      let fake = panel(low)
      let session = session(fake)
      try await session.begin(mode: high, on: 3).get()
      let p = try #require(await session.previewedMode)
      if replaced {
        fake.configuredDisplays = [.init(id: 3, identity: .init(vendor: 5, model: 6, serial: 7,
          isBuiltIn: false), name: "New", isBuiltIn: false)]
      } else { fake.current = middle }
      #expect(await session.revert(p) == .stale)
      #expect(fake.applied.count == 1)
      #expect(await session.hasOutstandingPreview == false)
    }
  }

  @Test func helperMissingAndNormalRefreshNeverWriteSessionOnBegin() async throws {
    for target in [middle, high] {
      let fake = panel(low)
      let session = ModePreviewSession(configurator: fake, protection: .init(arm: { _ in nil }))
      try await session.begin(mode: target, on: 3).get()
      #expect(fake.applied.map(\.scope) == [.preview])
    }
    let fake = panel(low)
    let session = session(fake)
    try await session.begin(mode: middle, on: 3).get()
    #expect(fake.applied.map(\.scope) == [.preview])
  }

  @Test func ambiguousModesAndMirrorsUseNormalPreview() async throws {
    for mirror in [true,false] {
      let fake = panel(low)
      if mirror {
        fake.configuredDisplays = [.init(id: 3, identity: fake.displays()[0].identity,
          name: "Mirrored", isBuiltIn: false, isInMirrorSet: true)]
      } else { fake.available.append(high) }
      let session = session(fake)
      try await session.begin(mode: high, on: 3).get()
      #expect(fake.applied.map(\.scope) == [.preview])
    }
  }

  @Test func helperLossCausesEarlyRestore() async throws {
    let fake = panel(low)
    let guardProcess = GuardProcess()
    let session = ModePreviewSession(configurator: fake, protection: .init(arm: { _ in guardProcess }))
    try await session.begin(mode: high, on: 3).get()
    guardProcess.stop()
    #expect(await session.tick() == .reverted)
    #expect(fake.current == low)
  }

  @Test func failedRestoreRetainsRecoveryAndCannotBeKept() async throws {
    let fake = panel(low)
    let session = session(fake)
    try await session.begin(mode: high, on: 3).get()
    let p = try #require(await session.previewedMode)
    fake.failWith = .init(cgErrorCode: -1)
    #expect(await session.revert(p) == .failed(.init(cgErrorCode: -1)))
    #expect(await session.hasOutstandingPreview)
    fake.failWith = nil
    #expect(await session.confirm(p) != .committed)
    #expect(await session.revert(p) == .reverted)
    #expect(fake.current == low)
  }
}

private final class GuardProcess: ModeWatch, @unchecked Sendable {
  private let lock = NSLock()
  private var alive = true
  var isRunning: Bool { lock.withLock { alive } }
  func stage(_ enabled: Bool) -> Bool { isRunning }
  func stop() { lock.withLock { alive = false } }
  func keep() -> Bool { lock.withLock { defer { alive = false }; return alive } }
}
