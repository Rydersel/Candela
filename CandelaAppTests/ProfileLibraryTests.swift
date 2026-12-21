import CandelaKit
import Foundation
import Testing

@MainActor
struct ProfileLibraryTests {
  private func source(_ key: String = "a", level: Int = 45, reason: String? = nil) -> ProfileSource {
    ProfileSource(key: key, name: "Monitor", level: level, visible: true, reason: reason)
  }

  @Test func identicalDisplayNamesKeepTheirPickerNumbersAfterSaving() throws {
    let sources = [source("a"), source("b", level: 65)]
    let defaults = InMemoryDefaults()
    let draft = ProfileDraft(sources)
    try ProfileLibrary(defaults: defaults).save(name: "Work", selections: draft.selections, sources: sources)
    let restored = try #require(ProfileLibrary(defaults: defaults).profiles.first)
    #expect(restored.targets.map(\.name) == ["Monitor (1)", "Monitor (2)"])
    #expect(restored.targets.allSatisfy { draft.names[$0.key] == $0.name })
    #expect(Set(restored.targets.map(\.label)).count == 2)
  }

  @Test func persistedProfilesUseStableKeysAndNames() throws {
    let defaults = InMemoryDefaults()
    let library = ProfileLibrary(defaults: defaults)
    let work = try library.save(name: "  Work ", keys: ["a"], sources: [source()])
    #expect(work.name == "Work")
    #expect(library.nameError("wORK") != nil)
    #expect(library.nameError("WORK", excluding: work.id) == nil)
    for invalid in ["", "\t", "A\nB", String(repeating: "a", count: 49)] {
      #expect(library.nameError(invalid) != nil)
    }
    let copy = ProfileLibrary(defaults: defaults)
    #expect(copy.profiles == [work])
    #expect(copy.match(sources: [source("other"), source()])?.id == work.id)
    #expect(copy.match(sources: [source("other")]) == nil)
    #expect(copy.match(sources: [source(level: 46)]) == nil)
    #expect(copy.match(sources: [source(reason: "Ambiguous")]) == nil)
    var unknown = source()
    unknown.known = false
    #expect(copy.match(sources: [unknown]) == nil)
    try copy.rename(id: work.id, to: "Office")
    #expect(ProfileLibrary(defaults: defaults).profiles.first?.name == "Office")
    try copy.delete(id: work.id)
    #expect(ProfileLibrary(defaults: defaults).profiles.isEmpty)
  }

  @Test func unavailableTargetsAreNeverSilentlySaved() throws {
    let library = ProfileLibrary(defaults: InMemoryDefaults())
    for bad in [source(level: 9), source(level: 101), source(reason: "Disabled")] {
      #expect(throws: AutomationError.self) {
        try library.save(name: "Test", keys: ["a"], sources: [bad])
      }
    }
    #expect(throws: AutomationError.self) {
      try library.save(name: "Gone", keys: ["a", "b"], sources: [source()])
    }
    #expect(throws: AutomationError.self) {
      try library.save(name: "Empty", keys: [], sources: [source()])
    }
    #expect(library.profiles.isEmpty)
  }

  @Test func latestExplicitChoiceBreaksTiesUntilReset() throws {
    let defaults = InMemoryDefaults()
    let library = ProfileLibrary(defaults: defaults)
    let a = try library.save(name: "A", keys: ["a"], sources: [source()])
    let b = try library.save(name: "B", keys: ["a"], sources: [source()])
    #expect(library.match(sources: [source()]) == b)
    library.noteApplied(a, unverified: [], in: TestFixtures.appModel())
    #expect(library.match(sources: [source()]) == a)
    library.reset()
    #expect(ProfileLibrary(defaults: defaults).profiles.isEmpty)
  }

  @Test func unknownSchemaSurvivesUntilExplicitReset() {
    let defaults = InMemoryDefaults()
    let bytes = Data(#"{"version":99,"profiles":[]}"#.utf8)
    defaults.set(bytes, forKey: ProfileLibrary.storageKey)
    let library = ProfileLibrary(defaults: defaults)
    #expect(library.profiles.isEmpty)
    #expect(throws: AutomationError.self) {
      try library.save(name: "Test", keys: ["a"], sources: [source()])
    }
    #expect(defaults.data(forKey: ProfileLibrary.storageKey) == bytes)
    library.reset()
    #expect(defaults.data(forKey: ProfileLibrary.storageKey) == nil)
  }

  @Test func profileCommandsRequireGrantsAndKeepIdentifiersPrivate() async throws {
    let defaults = InMemoryDefaults()
    let library = ProfileLibrary(defaults: defaults)
    let policy = AutomationPolicy(defaults: defaults)
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), automation: policy, profiles: library)
    let key = "private-device-key"
    try library.save(name: "Work", keys: [key], sources: [source(key)])

    func reply(_ args: String...) async throws -> [String: Any] {
      let data = try JSONEncoder().encode(["profile"] + args)
      let response = await AutomationCommands.reply(to: data, model: model)
      #expect(!String(decoding: response, as: UTF8.self).contains(key))
      return try #require(JSONSerialization.jsonObject(with: response) as? [String: Any])
    }
    func code(_ reply: [String: Any]) -> String? {
      (reply["error"] as? [String: String])?["code"]
    }
    let disabled = try await reply("list")
    #expect(code(disabled) == "disabled")
    policy.enabled = true
    let denied = try await reply("list")
    #expect(code(denied) == "permission_denied")
    policy.readDisplays = true
    let list = try await reply("list")
    #expect((list["profiles"] as? [[String: Any]])?.first?["name"] as? String == "Work")
    let dry = try await reply("apply", "wOrk", "--dry-run")
    #expect(dry["ok"] as? Bool == true)
    #expect(dry["complete"] as? Bool == false)
    #expect(dry["result"] as? String == "dry_run")
    #expect(dry["missingPermissions"] as? [String] == ["brightness"])
    let info = try await reply("info", "Work")
    #expect((info["displays"] as? [[String: Any]])?.first?["reason"] != nil)
    let noWrite = try await reply("apply", "Work")
    #expect(code(noWrite) == "permission_denied")
    policy.brightness = true
    let missing = try await reply("apply", "Other")
    #expect(code(missing) == "profile_not_found")
    let offline = try await reply("apply", "Work")
    #expect(offline["ok"] as? Bool == false)
    #expect(code(offline) == "profile_incomplete")
    #expect((offline["displays"] as? [[String: Any]])?.first?["target"] as? Int == 45)
    #expect((offline["displays"] as? [[String: Any]])?.first?["control"] as? String == "brightness")
    #expect(!model.profileApply.canUndo)
  }

  @Test func mixedControlsRequireEverySelectedGrantAndCountDistinctDisplays() async throws {
    let defaults = InMemoryDefaults()
    let library = ProfileLibrary(defaults: defaults)
    let policy = AutomationPolicy(defaults: defaults)
    policy.enabled = true
    policy.readDisplays = true
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), automation: policy, profiles: library)
    let desk = ProfileSource(key: "private-desk", name: "Desk", level: 40, visible: true, reason: nil,
                             values: [.volume: ProfileValue(level: 42, reason: nil),
                                      .contrast: ProfileValue(level: 0, reason: nil)])
    let mode = DisplayModeDescriptor(logicalWidth: 1920, logicalHeight: 1080,
                                     pixelWidth: 1920, pixelHeight: 1080, refreshHz: 60)
    let side = ProfileSource(key: "private-side", name: "Side", level: 30, visible: true, reason: nil,
                             values: [.volume: ProfileValue(level: 12, reason: nil),
                                      .mode: ProfileValue(level: nil, reason: nil, mode: mode)])
    let tv = ProfileSource(key: "private-tv", name: "TV", level: 55, visible: true, reason: nil,
                           values: [.hdr: ProfileValue(level: 1, reason: nil)])
    try library.save(name: "Movie", selections: [
      desk.key: [.contrast, .volume], side.key: [.volume, .mode], tv.key: [.hdr],
    ], sources: [desk, side, tv])

    func reply(_ args: String...) async throws -> [String: Any] {
      let request = try JSONEncoder().encode(["profile"] + args)
      let response = await AutomationCommands.reply(to: request, model: model)
      #expect(!String(decoding: response, as: UTF8.self).contains("private-"))
      return try #require(JSONSerialization.jsonObject(with: response) as? [String: Any])
    }
    let list = try await reply("list")
    #expect((list["profiles"] as? [[String: Any]])?.first?["displays"] as? Int == 3)
    let info = try await reply("info", "Movie")
    let rows = try #require(info["displays"] as? [[String: Any]])
    #expect(rows.compactMap { $0["control"] as? String }.sorted() == ["contrast", "hdr", "mode", "volume", "volume"])
    #expect(rows.first { $0["control"] as? String == "hdr" }?["target"] as? Int == 1)
    #expect(rows.first { $0["control"] as? String == "contrast" }?["target"] as? Int == 0)
    let dry = try await reply("apply", "Movie", "--dry-run")
    #expect(dry["missingPermissions"] as? [String] == ["contrast", "audio", "configuration"])
    policy.contrast = true
    policy.audio = true
    let denied = try await reply("apply", "Movie")
    #expect((denied["error"] as? [String: String])?["code"] == "permission_denied")
    policy.configuration = true
    let offline = try await reply("apply", "Movie")
    #expect((offline["error"] as? [String: String])?["code"] == "profile_incomplete")
    #expect((offline["displays"] as? [[String: Any]])?.count == 5)
  }

  @Test(arguments: [50.0, 60.0, 120.0])
  func dryRunChecksModeGeometryAndLocalConfirmation(currentHz: Double) async throws {
    let defaults = InMemoryDefaults()
    let library = ProfileLibrary(defaults: defaults)
    let policy = AutomationPolicy(defaults: defaults)
    policy.enabled = true
    policy.readDisplays = true
    let panel = TestFixtures.displayState(persistenceKey: "private-display-key")
    let key = panel.display.persistenceKey
    func mode(_ hz: Double, id: Int32) -> DisplayMode {
      DisplayMode(ioModeID: id, logicalWidth: 1440, logicalHeight: 2560, pixelWidth: 2880,
                  pixelHeight: 5120, refreshHz: hz, isNative: false)
    }
    let desired = mode(120, id: 73429)
    let current = mode(currentHz, id: 84354)
    // At 50 Hz the display has reconnected on a link without the 120 Hz mode.
    let supported = currentHz != 50
    let needsPreview = supported && currentHz != 120
    var saved = source(key)
    saved.values[.mode] = ProfileValue(level: nil, reason: nil, mode: desired.descriptor, offered: [desired])
    try library.save(name: "Editing", selections: [key: [.mode]], sources: [saved])
    var live = source(key)
    live.values[.mode] = ProfileValue(level: nil, reason: nil, mode: current.descriptor,
                                      offered: supported ? [mode(60, id: 88234), desired] : [current])
    let operation = ProfileApply(states: { _ in [panel] }, sources: { _ in [live] })
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), automation: policy, profiles: library, profileApply: operation)
    func reply(_ args: String...) async throws -> [String: Any] {
      let request = try JSONEncoder().encode(["profile"] + args)
      let response = await AutomationCommands.reply(to: request, model: model)
      let text = String(decoding: response, as: UTF8.self)
      #expect(!text.contains(key))
      #expect(!text.contains("73429"))
      return try #require(JSONSerialization.jsonObject(with: response) as? [String: Any])
    }
    let info = try await reply("info", "Editing")
    let row = try #require((info["displays"] as? [[String: Any]])?.first)
    #expect(row["control"] as? String == "mode")
    let target = try #require(row["target"] as? [String: Any])
    #expect(target["width"] as? Int == 1440)
    #expect(target["height"] as? Int == 2560)
    #expect(target["pixelWidth"] as? Int == 2880)
    #expect(target["pixelHeight"] as? Int == 5120)
    #expect(target["refreshHz"] as? Double == 120)
    #expect(target["hiDPI"] as? Bool == true)
    #expect((row["current"] as? [String: Any])?["refreshHz"] as? Double == currentHz)
    #expect(row["requiresLocalConfirmation"] as? Bool == needsPreview)
    #expect((row["reason"] == nil) == supported)
    let dry = try await reply("apply", "Editing", "--dry-run")
    #expect(dry["missingPermissions"] as? [String] == ["configuration"])
    #expect(dry["complete"] as? Bool == false)
    let denied = try await reply("apply", "Editing")
    #expect((denied["error"] as? [String: String])?["code"] == "permission_denied")
    policy.configuration = true
    let allowed = try await reply("apply", "Editing", "--dry-run")
    #expect(allowed["complete"] as? Bool == supported)
    #expect(allowed["requiresLocalConfirmation"] as? Bool == needsPreview)
    #expect(!model.displayModes.isApplying && model.displayModes.preview == nil)
  }

  @Test func dryRunChecksGrantsWithoutPreventingReadOnlyInspection() async throws {
    let defaults = InMemoryDefaults()
    let policy = AutomationPolicy(defaults: defaults)
    policy.enabled = true
    policy.readDisplays = true
    let library = ProfileLibrary(defaults: defaults)
    let snapshot = source()
    let panel = TestFixtures.displayState(persistenceKey: snapshot.key)
    try library.save(name: "Desk", keys: [snapshot.key], sources: [snapshot])
    let operation = ProfileApply(states: { _ in [panel] }, sources: { _ in [snapshot] })
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), automation: policy, profiles: library, profileApply: operation)

    let info = try await ProfileCommands.run(["info", "Desk"], model: model)
    #expect(info["complete"] as? Bool == true)
    let args = ["apply", "Desk", "--dry-run"]
    let denied = try await ProfileCommands.run(args, model: model)
    #expect(denied["complete"] as? Bool == false)
    #expect(denied["missingPermissions"] as? [String] == ["brightness"])
    policy.brightness = true
    let allowed = try await ProfileCommands.run(args, model: model)
    #expect(allowed["complete"] as? Bool == true)
    #expect(allowed["missingPermissions"] as? [String] == [])
  }
}
