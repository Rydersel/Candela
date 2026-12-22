import CandelaKit
import CoreGraphics
import Foundation
import Testing

@MainActor @Suite("Profile settings")
struct ProfileControlTests {
  @Test func oldBrightnessProfilesMigrateOnlyOnAnExplicitEdit() throws {
    let defaults = InMemoryDefaults()
    let id = UUID()
    let data = Data("""
      {"version":1,"profiles":[{"id":"\(id.uuidString)","name":"Desk",
      "targets":[{"key":"a","name":"Display","level":50}]}]}
      """.utf8)
    defaults.set(data, forKey: ProfileLibrary.storageKey)
    let library = ProfileLibrary(defaults: defaults)
    #expect(library.profiles.first?.targets.first?.control == .brightness)
    #expect(defaults.data(forKey: ProfileLibrary.storageKey) == data)
    try library.rename(id: id, to: "Office")
    let copy = ProfileLibrary(defaults: defaults)
    #expect(copy.profiles == library.profiles)
    let revised = try #require(defaults.data(forKey: ProfileLibrary.storageKey))
    let json = try #require(JSONSerialization.jsonObject(with: revised) as? [String: Any])
    #expect(json["version"] as? Int == 2)
  }

  @Test(arguments: ["", ",\"control\":\"unknown\"", ",\"control\":\"hdr\""])
  func invalidSettingsCannotBecomeBrightness(_ field: String) {
    let defaults = InMemoryDefaults()
    let data = Data("""
      {"version":2,"profiles":[{"id":"\(UUID().uuidString)","name":"Desk",
      "targets":[{"key":"a","name":"Display","level":50\(field)}]}]}
      """.utf8)
    defaults.set(data, forKey: ProfileLibrary.storageKey)
    let library = ProfileLibrary(defaults: defaults)
    #expect(library.profiles.isEmpty)
    #expect(library.nameError("New") != nil)
    #expect(defaults.data(forKey: ProfileLibrary.storageKey) == data)
  }

  @Test func onlySelectedControlsParticipateInMatching() throws {
    let defaults = InMemoryDefaults()
    let library = ProfileLibrary(defaults: defaults)
    var a = ProfileSource(key: "a", name: "Desk", level: 60, visible: true, reason: nil,
                          values: [.contrast: .init(level: 0, reason: nil), .volume: .init(level: 30, reason: nil)])
    let b = ProfileSource(key: "b", name: "TV", level: 2, visible: false, reason: "Low brightness",
                          values: [.hdr: .init(level: 1, reason: nil)])
    let profile = try library.save(name: "Work", selections: ["a": [.volume, .contrast], "b": [.hdr]],
                                   sources: [a, b])
    #expect(profile.targets.map(\.control) == [.contrast, .volume, .hdr])
    #expect(profile.displayCount == 2)
    #expect(profile.summary.contains("HDR On"))
    let copy = ProfileLibrary(defaults: defaults)
    #expect(copy.match(sources: [a, b]) == profile)
    a.known = false
    #expect(copy.match(sources: [a, b]) == profile)
    a.values[.volume]?.known = false
    #expect(copy.match(sources: [a, b]) == nil)
    a.values[.volume] = ProfileValue(level: 31, reason: nil)
    #expect(copy.match(sources: [a, b]) == nil)
    #expect(copy.match(sources: [a]) == nil)
  }

  @Test func invalidSelectionsNeverPartiallySave() {
    let library = ProfileLibrary(defaults: InMemoryDefaults())
    let source = ProfileSource(key: "a", name: "Desk", level: 50, visible: true, reason: nil,
                               values: [.hdr: .init(level: 0, reason: nil), .volume: .init(level: 0, reason: nil)])
    for controls: Set<ProfileControl> in [[], [.brightness, .hdr], [.brightness, .volume], [.contrast]] {
      #expect(throws: AutomationError.self) {
        try library.save(name: "Test", selections: ["a": controls], sources: [source])
      }
    }
    #expect(library.profiles.isEmpty)
  }

  @Test func hdrUsesTheSharedClaimAndVerifiesUndo() async throws {
    let hdr = ProfileHDR()
    let key = "profile-hdr-\(UUID())"
    let discovery = ScriptedDiscovery([(id: 9907, key: key, name: "Test Display")])
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: hdr,
                         audioDevices: FakeAudio(), profiles: ProfileLibrary(defaults: InMemoryDefaults()),
                         discoverDisplays: { discovery.discover($0) })
    await model.refresh()
    let state = try #require(model.displays.first)
    await state.controller.noteHDRStateMayHaveChanged()
    let target = ProfileTarget(key: key, name: "Test Display", level: 1, control: .hdr)
    let profile = DisplayProfile(id: UUID(), name: "Film", targets: [target])
    #expect(model.profileApply.plan(profile, in: model).rows.first?.prior == 0)
    let applied = try await model.profileApply.apply(profile, in: model, automation: false) { _ in false }
    #expect(applied.success)
    #expect(!state.controller.hasPendingBrightnessWrite)
    #expect(await hdr.writes == [true])
    #expect(await model.reconfigurationGate.holder == nil)
    let undone = try await model.profileApply.undo(in: model)
    #expect(undone.success)
    #expect(!state.controller.hasPendingBrightnessWrite)
    #expect(undone.rows.first?.target.control == .hdr)
    #expect(await hdr.writes == [true, false])
    #expect(await model.reconfigurationGate.holder == nil)
  }
}

private actor ProfileHDR: HDRToggling {
  var writes: [Bool] = []
  func supportsHDR(displayID: CGDirectDisplayID) async -> Bool { true }
  func isHDREnabled(displayID: CGDirectDisplayID) async -> Bool { writes.last ?? false }
  func measuredHDREnabled(displayID: CGDirectDisplayID) async -> Bool { writes.last ?? false }
  func observedHDREnabled(displayID: CGDirectDisplayID) async -> Bool? { writes.last ?? false }
  func setHDR(displayID: CGDirectDisplayID, enabled: Bool) async -> Bool {
    writes.append(enabled)
    return true
  }
  func displaysReconfigured() async {}
}
