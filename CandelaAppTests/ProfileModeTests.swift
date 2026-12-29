import CandelaKit
import Foundation
import Testing

@MainActor @Suite("Display modes in profiles")
struct ProfileModeTests {
  private static func mode(_ hz: Double, id: Int32, scale: Int = 2,
                           provenance: ModeProvenance = .coreGraphics) -> DisplayMode {
    DisplayMode(ioModeID: id, logicalWidth: 1440, logicalHeight: 900,
                pixelWidth: 1440 * scale, pixelHeight: 900 * scale, refreshHz: hz,
                isNative: true, provenance: provenance)
  }

  @Test func matchesRateAndBothSizesWithoutDependingOnModeIDs() {
    let target = Self.mode(60, id: 25).descriptor
    let replacement = Self.mode(59.999, id: 91)
    let alternatives = [Self.mode(59.94, id: 25), Self.mode(60, id: 3, scale: 1),
                        Self.mode(60, id: -1001, provenance: .synthesized)]
    #expect(ProfileMode.resolve(target, in: alternatives) == nil)
    #expect(ProfileMode.resolve(target, in: alternatives + [replacement]) == replacement)
    #expect(ProfileMode.resolve(target, in: [replacement, Self.mode(60, id: 92)]) == nil)
    #expect(ProfileMode.detail(target) != ProfileMode.detail(alternatives[1].descriptor))
  }

  @Test func modesPersistAlongsideSlidersAndOnlyMatchWhenBothAgree() throws {
    let defaults = InMemoryDefaults()
    let library = ProfileLibrary(defaults: defaults)
    let original = Self.mode(120, id: 7)
    var source = ProfileSource(key: "desk", name: "Desktop", level: 60, visible: true, reason: nil,
                               values: [.mode: .init(level: nil, reason: nil, mode: original.descriptor)])
    let profile = try library.save(name: "Work", selections: ["desk": [.brightness, .mode]], sources: [source])
    let copy = ProfileLibrary(defaults: defaults)
    #expect(copy.profiles == [profile])
    #expect(copy.includesMode(for: "desk"))
    #expect(!copy.includesMode(for: "other"))
    #expect(copy.match(sources: [source]) == profile)
    #expect(profile.displayCount == 1)
    let data = try #require(defaults.data(forKey: ProfileLibrary.storageKey))
    #expect(!String(decoding: data, as: UTF8.self).contains("ioModeID"))
    source.values[.mode]?.mode = Self.mode(60, id: 7).descriptor
    #expect(copy.match(sources: [source]) == nil)
    source.values[.mode]?.mode = original.descriptor
    source.values[.hdr] = .init(level: 0, reason: nil)
    #expect(throws: AutomationError.self) {
      try library.save(name: "Conflict", selections: ["desk": [.hdr, .mode]], sources: [source])
    }
  }

  @Test func invalidDescriptorsNeverBecomeSliderValues() {
    let invalid = Self.mode(.infinity, id: 1).descriptor
    for item in [
      ProfileTarget(key: "a", name: "A", level: 0, control: .mode),
      ProfileTarget(key: "a", name: "A", level: 0, control: .mode, mode: invalid),
      ProfileTarget(key: "a", name: "A", level: 50, control: .brightness, mode: Self.mode(60, id: 1).descriptor),
    ] {
      #expect(!ProfileTarget.valid([item]))
    }
  }

  @MainActor private final class Rig {
    let model = TestFixtures.appModel()
    let panel = TestFixtures.displayState(id: 7801, persistenceKey: "desk")
    let side = TestFixtures.displayState(id: 7802, persistenceKey: "side")
    let a = ProfileModeTests.mode(60, id: 10)
    let b = ProfileModeTests.mode(120, id: 20)
    var fast = false
    var sideFast = false
    var includeSide = false
    var afterSidePreview: (() -> Void)?
    var deskIssue: String?
    var reject = false
    var events: [String] = []
    var level = 75

    var profile: DisplayProfile {
      var targets = [
        ProfileTarget(key: "desk", name: "Desk", level: 55),
        ProfileTarget(key: "desk", name: "Desk", level: 0, control: .mode, mode: b.descriptor),
      ]
      if includeSide {
        targets.append(ProfileTarget(key: "side", name: "Side", level: 0, control: .mode, mode: b.descriptor))
      }
      return DisplayProfile(id: UUID(), name: "Work", targets: targets)
    }

    lazy var apply = ProfileApply(
      states: { [unowned self] _ in [panel, side] },
      sources: { [unowned self] _ in
        [ProfileSource(key: "desk", name: "Desk", level: level, visible: true, reason: nil,
                       values: [.mode: .init(level: nil, reason: deskIssue, mode: (fast ? b : a).descriptor,
                                             offered: [a, b])]),
         ProfileSource(key: "side", name: "Side", level: 70, visible: true, reason: nil,
                       values: [.mode: .init(level: nil, reason: nil, mode: (sideFast ? b : a).descriptor,
                                             offered: [a, b])])]
      },
      inspect: { [unowned self] _, value, _ in
        ProfileReading(prior: level, matches: value == level, warning: nil)
      },
      write: { [unowned self] value, _, _, allowed in
        #expect(allowed())
        events.append("brightness \(value)")
        level = value
        return "applied"
      },
      preview: { [unowned self] mode, state, model, allowed in
        #expect(await model.reconfigurationGate.holder == nil)
        #expect(allowed())
        events.append("preview \(mode.ioModeID)")
        if reject { throw AutomationError("preview_not_kept", "Reverted.") }
        if state.id == side.id {
          sideFast = mode == b
          afterSidePreview?()
        } else {
          fast = mode == b
        }
      })

    func run() async throws -> ProfileResult {
      try await apply.apply(profile, in: model, automation: false) { _ in false }
    }
  }

  @Test func aMonitorChangeDuringReviewStopsBeforeTheFirstModePreview() async {
    let rig = Rig()
    await #expect(throws: AutomationError.self) {
      try await rig.apply.apply(rig.profile, in: rig.model, automation: false, reviewRequested: true) { _ in
        rig.level = 35
        return true
      }
    }
    #expect(rig.events.isEmpty)
    #expect(!rig.fast)
    #expect(!rig.apply.canUndo)
  }

  @Test func modeIsConfirmedBeforeBrightnessAndUndoAlsoPreviews() async throws {
    let rig = Rig()
    #expect(try await rig.run().success)
    #expect(rig.events == ["preview 20", "brightness 55"])
    #expect(rig.apply.canUndo)
    let undo = try await rig.apply.undo(in: rig.model)
    #expect(undo.success)
    #expect(rig.events == ["preview 20", "brightness 55", "preview 10", "brightness 75"])
    #expect(!rig.apply.canUndo)
  }

  @Test func declinedModePreventsAllSliderWrites() async throws {
    let rig = Rig()
    rig.reject = true
    let result = try await rig.run()
    #expect(result.rows.map(\.state) == ["failed", "skipped"])
    #expect(result.rows.first?.target.control == .mode)
    #expect(rig.events == ["preview 20"])
    #expect(!rig.apply.canUndo)
  }

  @Test func unchangedModesDoNotPrompt() async throws {
    let rig = Rig()
    rig.fast = true
    let result = try await rig.run()
    #expect(result.rows.map(\.state) == ["unchanged", "applied"])
    #expect(rig.events == ["brightness 55"])
  }

  @Test(arguments: [false, true])
  func secondPreviewLosingAnEarlierModeStopsBeforeBrightness(initiallyMatched: Bool) async throws {
    let rig = Rig()
    rig.includeSide = true
    rig.fast = initiallyMatched
    rig.afterSidePreview = { [unowned rig] in rig.fast = false }
    let result = try await rig.run()
    #expect(result.rows.map(\.state) == ["failed", "applied", "skipped"])
    #expect(result.rows.first?.target.key == "desk")
    #expect(rig.level == 75)
    #expect(rig.apply.canUndo)
  }

  @Test func secondPreviewMakingAnEarlierModeUnavailableStopsUndo() async throws {
    let rig = Rig()
    rig.includeSide = true
    #expect(try await rig.run().success)
    rig.afterSidePreview = { [unowned rig] in rig.deskIssue = "Mode unavailable." }
    let result = try await rig.apply.undo(in: rig.model)
    #expect(result.rows.map(\.state) == ["failed", "applied", "skipped"])
    #expect(rig.level == 55)
  }

  @Test func manualModeChangeSkipsJustItsRestore() async throws {
    let rig = Rig()
    _ = try await rig.run()
    rig.fast = false
    let result = try await rig.apply.undo(in: rig.model)
    #expect(result.rows.map(\.state) == ["skipped", "applied"])
    #expect(rig.events == ["preview 20", "brightness 55", "brightness 75"])
  }
}
