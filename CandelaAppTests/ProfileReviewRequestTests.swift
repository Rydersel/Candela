import AppKit
import CandelaKit
import SwiftUI
import Testing

@MainActor @Suite("Explicit profile reviews")
struct ProfileReviewRequestTests {
  @MainActor private final class Rig {
    let model = TestFixtures.appModel()
    let panel = TestFixtures.displayState(persistenceKey: "desk")
    let mode = DisplayMode(ioModeID: 7, logicalWidth: 1440, logicalHeight: 900,
                           pixelWidth: 2880, pixelHeight: 1800, refreshHz: 60,
                           isNative: true, provenance: .coreGraphics)
    var connected = true
    var level = 75
    var events: [String] = []

    func profile(withMode: Bool = false) -> DisplayProfile {
      var targets = [ProfileTarget(key: "desk", name: "Desk", level: 50)]
      if withMode {
        targets.append(ProfileTarget(key: "desk", name: "Desk", level: 0, control: .mode, mode: mode.descriptor))
      }
      return DisplayProfile(id: UUID(), name: "Reading", targets: targets)
    }

    lazy var operation = ProfileApply(
      states: { [unowned self] _ in connected ? [panel] : [] },
      sources: { [unowned self] _ in
        guard connected else { return [] }
        return [ProfileSource(key: "desk", name: "Desk", level: level, visible: true, reason: nil,
                              values: [.mode: .init(level: nil, reason: nil, mode: mode.descriptor, offered: [mode])])]
      },
      inspect: { [unowned self] _, target, _ in
        events.append("read")
        return ProfileReading(prior: level, matches: target == level, warning: nil)
      },
      write: { [unowned self] _, _, _, _ in
        events.append("write")
        return "applied"
      },
      preview: { [unowned self] _, _, _, _ in events.append("preview") })
  }

  @Test func cancellingAfterReconnectDoesNotApplyAnOtherwiseReadyProfile() async {
    let rig = Rig()
    let profile = rig.profile()
    rig.connected = false
    #expect(rig.operation.plan(profile, in: rig.model).rows.first?.reason != nil)
    rig.connected = true
    await #expect(throws: CancellationError.self) {
      try await rig.operation.apply(profile, in: rig.model, automation: false, reviewRequested: true) { plan in
        #expect(await rig.model.reconfigurationGate.holder == nil)
        #expect(plan.rows.first?.prior == 75)
        #expect(plan.rows.first?.reason == nil)
        #expect(plan.rows.first?.warning == nil)
        rig.events.append("review")
        return false
      }
    }
    #expect(rig.events == ["read", "review"])
    #expect(!rig.operation.busy)
  }

  @Test(arguments: [false, true])
  func confirmationRechecksEvenWhenNoModePreviewIsNeeded(withMode: Bool) async throws {
    let rig = Rig()
    let result = try await rig.operation.apply(
      rig.profile(withMode: withMode), in: rig.model, automation: false, reviewRequested: true
    ) { _ in
      rig.events.append("review")
      return true
    }
    #expect(result.success)
    #expect(rig.events == ["read", "review", "read", "write"])
  }

  @Test func monitorButtonDuringMixedProfileReviewPreventsAWrite() async throws {
    let rig = Rig()
    let result = try await rig.operation.apply(
      rig.profile(withMode: true), in: rig.model, automation: false, reviewRequested: true
    ) { _ in
      rig.level = 65
      return true
    }
    #expect(!result.success)
    #expect(rig.events == ["read", "read"])
  }

  @Test func matchingProfileOnlyOffersToCloseTheReview() throws {
    let target = ProfileTarget(key: "desk", name: "Desk", level: 50)
    let row = ProfilePlanRow(target: target, prior: 50, reason: nil, warning: nil, unchanged: true)
    var closed = false
    let review = ProfileReview(name: "Reading", plan: ProfilePlan(rows: [row], blocker: nil),
                               cancel: { closed = true }, apply: { Issue.record("Unexpected apply") })
    EnhancedAccessibility.enable()
    defer { EnhancedAccessibility.disable() }
    let host = NSHostingView(rootView: review.frame(width: 420))
    host.setFrameSize(host.fittingSize)
    host.layoutSubtreeIfNeeded()
    func buttons(_ node: AnyObject) -> [AnyObject] {
      if (node.accessibilityRole?() ?? nil) == .button { return [node] }
      return (node.accessibilityChildren?() ?? []).flatMap { buttons($0 as AnyObject) }
    }
    let actions = buttons(host)
    #expect(actions.count == 1)
    let done = try #require(actions.first { ($0.accessibilityLabel?() ?? nil) == "Done" })
    #expect(done.accessibilityPerformPress?() == true)
    #expect(closed)
  }

  @Test func panelDisclosesModePreviewsInMixedProfiles() {
    let rig = Rig()
    let mixed = rig.profile(withMode: true)
    #expect(ProfileList.summary(mixed, current: false) == "2 settings · 1 display · Mode preview")
    #expect(ProfileList.summary(mixed, current: true) == "Matches current settings")
    #expect(ProfileList.summary(rig.profile(), current: false) == "Brightness · 1 display")
  }
}
