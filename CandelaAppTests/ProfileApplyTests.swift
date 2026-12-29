import CandelaKit
import Foundation
import Testing

@Suite("Profile application") @MainActor
struct ProfileApplyTests {
  @MainActor
  private final class Rig {
    let model: AppModel
    var panels: [AppModel.DisplayState] = []
    var reads: [String] = []
    var writes: [Int] = []
    var failure: String?
    var unverified: String?
    var unknown: String?
    var afterRead: (() -> Void)?
    var afterWrite: (() -> Void)?
    var match: Bool?
    var known = true

    init(safeMode: Bool = false) {
      let policy = AutomationPolicy(defaults: InMemoryDefaults())
      policy.enabled = true
      policy.readDisplays = true
      policy.brightness = true
      model = AppModel(
        shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(), audioDevices: FakeAudio(),
        safeMode: safeMode, automation: policy, profiles: ProfileLibrary(defaults: InMemoryDefaults()))
      panels = [panel(7, "a"), panel(8, "b"), panel(9, "c")]
    }

    func panel(_ id: UInt32, _ key: String) -> AppModel.DisplayState {
      TestFixtures.displayState(id: id, name: "Display \(id)", persistenceKey: key)
    }

    func profile(_ keys: [String] = ["a", "b"]) -> DisplayProfile {
      let targets = keys.enumerated().map {
        ProfileTarget(key: $1, name: "Saved \($0)", level: 50 + $0)
      }
      return DisplayProfile(id: UUID(), name: "Evening", targets: targets)
    }

    lazy var operation = ProfileApply(
      states: { [unowned self] _ in panels },
      sources: { [unowned self] _ in
        panels.map {
          ProfileSource(key: $0.display.persistenceKey, name: $0.display.name,
                        level: Int(($0.controller.brightness * 100).rounded()), visible: true, reason: nil,
                        known: known)
        }
      },
      inspect: { [unowned self] state, target, _ in
        let key = state.display.persistenceKey
        reads.append(key)
        let before = Int((state.controller.brightness * 100).rounded())
        afterRead?()
        return ProfileReading(prior: key == unknown ? nil : before, matches: match ?? (before == target),
                              warning: key == unknown ? "Cannot undo." : nil)
      },
      write: { [unowned self] level, state, _, allowed in
        #expect(allowed())
        writes.append(level)
        if state.display.persistenceKey == failure {
          throw AutomationError("readback_mismatch", "Brightness did not match.")
        }
        state.controller.setBrightness(Double(level) / 100)
        await state.controller.waitForPendingWrites()
        afterWrite?()
        return state.display.persistenceKey == unverified ? "unverified" : "applied"
      })

    func apply(_ keys: [String] = ["a", "b"], automation: Bool = false) async throws -> ProfileResult {
      try await operation.apply(profile(keys), in: model, automation: automation) { _ in
        Issue.record("Unexpected review")
        return false
      }
    }
  }

  @Test func dryRunAndUnchangedIssueNoWrites() async throws {
    let rig = Rig()
    let plan = rig.operation.plan(rig.profile(), in: rig.model)
    #expect(plan.blocker == nil)
    #expect(plan.rows.map(\.prior) == [100, 100])
    #expect(rig.reads.isEmpty)
    rig.match = true
    let result = try await rig.apply()
    #expect(result.rows.map(\.state) == ["unchanged", "unchanged"])
    #expect(rig.reads == ["a", "b"])
    #expect(rig.writes.isEmpty)
    #expect(!rig.operation.canUndo)
  }

  @Test func ambiguityBlocksEvenTheOtherPanel() async {
    let rig = Rig()
    rig.panels.append(rig.panel(12, "b"))
    #expect(rig.operation.plan(rig.profile(), in: rig.model).blocker != nil)
    await #expect(throws: AutomationError.self) { try await rig.apply() }
    #expect(rig.reads.isEmpty)
    #expect(rig.writes.isEmpty)
  }

  @Test func dryRunDistinguishesACachedPreferenceFromAKnownReading() {
    let rig = Rig()
    rig.known = false
    let plan = rig.operation.plan(rig.profile(), in: rig.model)
    #expect(plan.rows.allSatisfy { $0.prior == nil && $0.warning != nil })
    #expect(rig.writes.isEmpty)
    #expect(rig.reads.isEmpty)
  }

  @Test func partialRequiresLocalReviewOutsideTheGate() async throws {
    let rig = Rig()
    rig.panels.remove(at: 1)
    await #expect(throws: AutomationError.self) { try await rig.apply(automation: true) }
    let result = try await rig.operation.apply(rig.profile(), in: rig.model, automation: false) { plan in
      #expect(await rig.model.reconfigurationGate.holder == nil)
      #expect(plan.rows.last?.reason != nil)
      #expect(rig.operation.busy)
      await #expect(throws: AutomationError.self) { try await rig.apply() }
      return true
    }
    #expect(result.rows.map(\.state) == ["applied", "skipped"])
    #expect(!result.success)
    #expect(rig.writes == [50])
    #expect(rig.operation.canUndo)
  }

  @Test func unsafePriorRequiresPermissionAndNeverGetsRestored() async throws {
    let rig = Rig()
    rig.unknown = "a"
    await #expect(throws: AutomationError.self) { try await rig.apply(automation: true) }
    let result = try await rig.operation.apply(rig.profile(), in: rig.model, automation: false) { plan in
      #expect(plan.rows.first?.warning != nil)
      return true
    }
    #expect(result.success)
    _ = try await rig.operation.undo(in: rig.model)
    #expect(rig.writes == [50, 51, 100])
  }

  @Test func replacingTheControllerDuringReviewInvalidatesTheWholePlan() async {
    let rig = Rig()
    rig.unknown = "b"
    await #expect(throws: AutomationError.self) {
      try await rig.operation.apply(rig.profile(), in: rig.model, automation: false) { _ in
        rig.panels[1] = rig.panel(8, "b")
        return true
      }
    }
    #expect(rig.writes.isEmpty)
    #expect(!rig.operation.busy)
  }

  @Test func liveBrightnessChangeDuringReviewRequiresAnotherReview() async {
    let rig = Rig()
    rig.panels.remove(at: 1)
    await #expect(throws: AutomationError.self) {
      try await rig.operation.apply(rig.profile(), in: rig.model, automation: false) { _ in
        rig.match = true
        return true
      }
    }
    #expect(rig.reads == ["a", "a"])
    #expect(rig.writes.isEmpty)
  }

  @Test func reconnectBeforeApplyUsesTheNewIDButUndoCannotFollowAReplug() async throws {
    let rig = Rig()
    let profile = rig.profile(["a"])
    rig.panels[0] = rig.panel(24, "a")
    let result = try await rig.operation.apply(profile, in: rig.model, automation: false) { _ in false }
    #expect(result.success)
    #expect(rig.panels[0].controller.brightness == 0.5)
    rig.panels[0] = rig.panel(25, "a")
    let undone = try await rig.operation.undo(in: rig.model)
    #expect(undone.rows.first?.state == "skipped")
    #expect(rig.writes == [50])
  }

  @Test func resetWhileReviewingInvalidatesApproval() async {
    let rig = Rig()
    rig.unknown = "b"
    await #expect(throws: CancellationError.self) {
      try await rig.operation.apply(rig.profile(), in: rig.model, automation: false) { _ in
        rig.operation.reset()
        return true
      }
    }
    #expect(!rig.operation.canUndo)
    #expect(!rig.operation.busy)
    #expect(rig.operation.message == nil)
    #expect(rig.writes.isEmpty)
  }

  @Test func busySafeModeAndRevokedPermissionPreventWrites() async {
    let safe = Rig(safeMode: true)
    await #expect(throws: AutomationError.self) { try await safe.apply() }
    #expect(safe.reads.isEmpty)
    let rig = Rig()
    _ = await rig.model.reconfigurationGate.claim(.rotation)
    await #expect(throws: AutomationError.self) { try await rig.apply() }
    #expect(await rig.model.reconfigurationGate.holder == .rotation)
    await rig.model.reconfigurationGate.release(.rotation)
    rig.afterRead = { [unowned rig] in rig.model.automation.brightness = false }
    await #expect(throws: AutomationError.self) { try await rig.apply(automation: true) }
    #expect(rig.reads == ["a"])
    #expect(rig.writes.isEmpty)
    #expect(await rig.model.reconfigurationGate.holder == nil)
  }

  @Test func stopsOnFirstMismatchAndOnlyUndoesSuccessfulWrites() async throws {
    let rig = Rig()
    rig.failure = "b"
    let result = try await rig.apply(["a", "b", "c"])
    #expect(result.rows.map(\.state) == ["applied", "failed", "skipped"])
    #expect(!result.success)
    #expect(rig.writes == [50, 51])
    _ = try await rig.operation.undo(in: rig.model)
    #expect(rig.writes == [50, 51, 100])
    #expect(!rig.operation.canUndo)
  }

  @Test func undoRequiresBothMatchingReadbackAndUnchangedRevision() async throws {
    let rig = Rig()
    _ = try await rig.apply(["a", "b", "c"])
    let controller = rig.panels[0].controller
    controller.setBrightness(0.8)
    controller.setBrightness(0.5)
    await controller.waitForPendingWrites()
    rig.match = false
    let result = try await rig.operation.undo(in: rig.model)
    #expect(result.rows.allSatisfy { $0.state == "skipped" && $0.detail != nil })
    #expect(rig.reads == ["a", "b", "c", "b", "c"])
    #expect(rig.writes == [50, 51, 52])
  }

  @Test func undoSkipsOnlyTheManuallyEditedPanel() async throws {
    let rig = Rig()
    _ = try await rig.apply()
    let first = rig.panels[0].controller
    first.setBrightness(0.8)
    await first.waitForPendingWrites()
    let result = try await rig.operation.undo(in: rig.model)
    #expect(result.rows.map(\.state) == ["skipped", "applied"])
    #expect(rig.writes == [50, 51, 100])
    #expect(first.brightness == 0.8)
  }

  @Test func automationRevocationDuringFirstWriteStopsSubsequentDisplays() async throws {
    let rig = Rig()
    rig.afterWrite = { [unowned rig] in rig.model.automation.readDisplays = false }
    let result = try await rig.apply(automation: true)
    #expect(!result.success)
    #expect(result.rows.last?.state == "skipped")
    #expect(rig.writes == [50])
    #expect(!rig.operation.canUndo)
  }

  @Test func unverifiedAndResetCannotLeaveAnUndo() async throws {
    let rig = Rig()
    rig.unverified = "a"
    let result = try await rig.apply(["a"])
    #expect(!result.success)
    #expect(!rig.operation.canUndo)
    rig.unverified = nil
    _ = try await rig.apply(["b"])
    #expect(rig.operation.canUndo)
    rig.operation.reset()
    #expect(!rig.operation.canUndo)
    #expect(rig.operation.message == nil)
  }

  @Test func stopOnEpochChangeDuringWrite() async throws {
    let rig = Rig()
    rig.afterWrite = { [unowned rig] in rig.model.displayManager.noteSleep() }
    let result = try await rig.apply()
    #expect(!result.success)
    #expect(result.rows.last?.state == "skipped")
    #expect(rig.writes == [50])
    #expect(await rig.model.reconfigurationGate.holder == nil)
  }
}
