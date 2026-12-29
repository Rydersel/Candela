import AppKit
import CandelaKit
import Testing

@MainActor
struct AutomationTests {
  @Test func existingPreferencesDoNotGrantAccessOrRepeatSetup() {
    let defaults = InMemoryDefaults()
    defaults.set(1, forKey: "prefsSchemaVersion")
    defaults.set(false, forKey: "SUEnableAutomaticChecks")
    let panel = DisplayPrefs(defaults: defaults, persistenceKey: "desk")
    panel.hideVolumeSlider = true
    PrefsSchema.migrateIfNeeded(in: defaults)
    let grants = AutomationPolicy(defaults: defaults)
    #expect(!grants.enabled && !grants.awake && !grants.readDisplays)
    #expect(ProfileLibrary(defaults: defaults).profiles.isEmpty)
    #expect(PrefsSchema.storedVersion(in: defaults) == PrefsSchema.currentVersion)
    #expect(defaults.object(forKey: "SUEnableAutomaticChecks") as? Bool == false)
    #expect(DisplayPrefs(defaults: defaults, persistenceKey: "desk").hideVolumeSlider)
  }

  @Test func masterSwitchPausesAccessWithoutRevokingSelectedPermissions() {
    let defaults = InMemoryDefaults()
    let grants = AutomationPolicy(defaults: defaults)
    grants.enabled = true
    grants.readDisplays = true
    grants.brightness = true
    grants.enabled = false
    let reloaded = AutomationPolicy(defaults: defaults)
    #expect(!DisplayCommands.Action.brightness.allowed(by: reloaded))
    reloaded.enabled = true
    #expect(DisplayCommands.Action.brightness.allowed(by: reloaded))
    #expect(!DisplayCommands.Action.hdr.allowed(by: reloaded))
  }

  @Test func reEnablingReadOrAwakeDoesNotRestoreMorePowerfulPermissions() {
    let defaults = InMemoryDefaults()
    let grants = AutomationPolicy(defaults: defaults)
    grants.enabled = true
    grants.awake = true
    grants.displayAwake = true
    grants.lidClosed = true
    grants.requireAC = true
    grants.maxHours = 3
    grants.readDisplays = true
    grants.brightness = true
    grants.contrast = true
    grants.audio = true
    grants.configuration = true
    grants.readDisplays = false
    #expect(grants.lidClosed && grants.displayAwake)
    grants.awake = false

    let reloaded = AutomationPolicy(defaults: defaults)
    reloaded.readDisplays = true
    reloaded.awake = true
    #expect(DisplayCommands.Action.info.allowed(by: reloaded))
    #expect(!reloaded.brightness && !reloaded.contrast && !reloaded.audio && !reloaded.configuration)
    #expect(!reloaded.lidClosed && !reloaded.displayAwake)
    #expect(reloaded.requireAC && reloaded.maxHours == 3)
  }

  @Test func grantsPersistAndResetClosed() {
    let defaults = InMemoryDefaults()
    let policy = AutomationPolicy(defaults: defaults)
    #expect(!policy.enabled)
    policy.enabled = true
    policy.awake = true
    policy.minimumBattery = 35
    let reloaded = AutomationPolicy(defaults: defaults)
    #expect(reloaded.enabled && reloaded.awake)
    #expect(reloaded.minimumBattery == 35)
    #expect(!reloaded.lidClosed && !reloaded.audio)
    reloaded.reset()
    #expect(!AutomationPolicy(defaults: defaults).enabled)
  }

  @Test func installAndRemoveLeaveUnrelatedFilesAlone() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let link = AutomationLink(source: directory.appendingPathComponent("source"),
                              destination: directory.appendingPathComponent("nested/tool"))
    try Data("test".utf8).write(to: link.source)
    #expect(link.state == .available)
    try link.install()
    try link.install()
    #expect(link.installed)
    #expect(try Data(contentsOf: link.destination) == Data("test".utf8))
    try link.remove()
    #expect(!link.installed)
    try Data("existing".utf8).write(to: link.destination)
    #expect(link.state == .occupied)
    #expect(throws: (any Error).self) { try link.install() }
    try link.remove()
    #expect(try Data(contentsOf: link.destination) == Data("existing".utf8))
  }

  @Test func installerDistinguishesABrokenManagedLinkFromSomeoneElsesLink() throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: directory) }
    let link = AutomationLink(source: directory.appendingPathComponent("source"),
                              destination: directory.appendingPathComponent("tool"))
    try files.createSymbolicLink(at: link.destination, withDestinationURL: link.source)
    #expect(link.state == .missingSource)
    try link.remove()
    try Data().write(to: link.source)
    try files.createSymbolicLink(atPath: link.destination.path, withDestinationPath: "other")
    #expect(link.state == .occupied)
    #expect(throws: AutomationError.self) { try link.install() }
    try link.remove()
    #expect(try files.destinationOfSymbolicLink(atPath: link.destination.path) == "other")
  }

  private final class BundleMarker: NSObject {}

  @Test func skillIsBundledAsARegularFileInsideItsOwnDirectory() throws {
    let bundle = Bundle(for: BundleMarker.self)
    let resource = try #require(bundle.url(forResource: "SKILL", withExtension: "md", subdirectory: "candela"))
    let attributes = try FileManager.default.attributesOfItem(atPath: resource.path)
    #expect(attributes[.type] as? FileAttributeType == .typeRegular)
  }

  @Test func skillInstallerLinksOnlyTheFolderAndRequiresRegularInstructions() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let bundle = root.appendingPathComponent("Candela.app")
    let source = bundle.appendingPathComponent("Contents/Resources/candela")
    try files.createDirectory(at: source, withIntermediateDirectories: true)
    let instructions = source.appendingPathComponent("SKILL.md")
    let data = Data("Instructions".utf8)
    try data.write(to: instructions)
    for name in [".agents/skills", "Custom Skills"] {
      let folder = root.appendingPathComponent(name)
      let link = AutomationLink.skill(in: folder, bundle: bundle)
      let destination = folder.appendingPathComponent("candela")
      try link.install()
      try link.install()
      #expect(link.installed)
      #expect(try files.destinationOfSymbolicLink(atPath: destination.path) == source.path)
      let linkedFile = destination.appendingPathComponent("SKILL.md")
      let attributes = try files.attributesOfItem(atPath: linkedFile.path)
      #expect(attributes[.type] as? FileAttributeType == .typeRegular)
      #expect(try Data(contentsOf: linkedFile) == data)
      try link.remove()
      #expect(link.state == .available)
      #expect(try Data(contentsOf: instructions) == data)
    }
    let link = AutomationLink.skill(in: root.appendingPathComponent("other"), bundle: bundle)
    try link.install()
    try files.removeItem(at: instructions)
    #expect(link.state == .missingSource)
    try link.remove()
    try files.createSymbolicLink(at: instructions, withDestinationURL: bundle)
    #expect(throws: AutomationError.self) { try link.install() }
  }

  @Test func skillUpdateRequiresAnExplicitRequestAndOnlyTheOwnedFileLink() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let bundle = root.appendingPathComponent("Candela.app")
    let link = AutomationLink.skill(in: root.appendingPathComponent("skills"), bundle: bundle)
    try files.createDirectory(at: link.source, withIntermediateDirectories: true)
    try Data("Bundled".utf8).write(to: link.source.appendingPathComponent("SKILL.md"))
    try files.createDirectory(at: link.destination, withIntermediateDirectories: true)
    let old = link.destination.appendingPathComponent("SKILL.md")
    let legacy = bundle.appendingPathComponent("Contents/Resources/SKILL.md")
    try files.createSymbolicLink(at: old, withDestinationURL: legacy)
    #expect(link.state == .legacySkill)
    #expect(throws: AutomationError.self) { try link.install() }
    let extra = link.destination.appendingPathComponent(".keep")
    try Data("Keep".utf8).write(to: extra)
    #expect(throws: AutomationError.self) { try link.install(updatingLegacySkill: true) }
    #expect(try Data(contentsOf: extra) == Data("Keep".utf8))
    #expect(try files.destinationOfSymbolicLink(atPath: old.path) == legacy.path)
    try files.removeItem(at: extra)
    try link.install(updatingLegacySkill: true)
    #expect(link.installed)
    #expect(try Data(contentsOf: old) == Data("Bundled".utf8))
    try link.remove()

    let other = root.appendingPathComponent("other")
    try files.createDirectory(at: other, withIntermediateDirectories: true)
    let unrelated = other.appendingPathComponent("SKILL.md")
    try files.createSymbolicLink(at: unrelated, withDestinationURL: legacy)
    try files.createSymbolicLink(at: link.destination, withDestinationURL: other)
    #expect(link.state == .occupied)
    #expect(throws: AutomationError.self) { try link.install(updatingLegacySkill: true) }
    try link.remove()
    #expect(try files.destinationOfSymbolicLink(atPath: unrelated.path) == legacy.path)
  }

  @Test func copyInstructionsSkipsMetadataAndProtectsClipboardOnFailure() throws {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    try Data("---\nname: candela\n---\nRun candela doctor".utf8).write(to: file)
    try AgentInstructions.copy(from: file, to: board)
    let text = try #require(board.string(forType: .string))
    #expect(text.hasSuffix("Run candela doctor"))
    #expect(!text.contains("name:"))
    try Data().write(to: file)
    #expect(throws: (any Error).self) { try AgentInstructions.copy(from: file, to: board) }
    #expect(board.string(forType: .string) == text)
  }

  @Test func powerReportsUnknownValuesAndPreservesBatteryGuards() {
    let laptop = AwakeSessions.Power(source: .ac, batteryPercent: 87, isCharging: true)
    #expect(laptop.supply == .ac)
    #expect(laptop.status(lidClosed: false)["lidClosed"] as? Bool == false)
    #expect(laptop.status(lidClosed: nil)["isCharging"] as? Bool == true)
    #expect(AwakeSessions.Power(source: .battery, batteryPercent: 18).supply == .battery(18))
    #expect(AwakeSessions.Power(source: .battery).supply == .unknown)
    #expect(AwakeSessions.Power(source: .ups).supply == .unknown)
    let desktop = AwakeSessions.Power(source: .ac).status(lidClosed: nil)
    #expect(desktop["batteryPercent"] is NSNull && desktop["lidClosed"] is NSNull)
    #expect(desktop["isCharging"] is NSNull)
  }

  @Test func disconnectedCallerCannotStartButCanFinishCleanup() async throws {
    let policy = AutomationPolicy(defaults: InMemoryDefaults())
    policy.enabled = true
    policy.awake = true
    var nextID: UInt32 = 0
    var released: [UInt32] = []
    let sessions = AwakeSessions(lidSleep: nil, policy: { policy }, supply: { .ac },
                                 acquire: { _, _ in nextID += 1; return nextID },
                                 release: { released.append($0) })
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), automation: policy, awakeSessions: sessions)
    let first = try await sessions.start(name: "First", seconds: 60, display: false, lidClosed: false)
    let start = try JSONEncoder().encode(["awake", "start"])
    let response = await AutomationCommands.reply(to: start, model: model, isConnected: { nextID == 1 })
    let result = try #require(JSONSerialization.jsonObject(with: response) as? Response)
    #expect((result["error"] as? Response)?["code"] as? String == "interrupted")
    #expect(released == [2])
    #expect(sessions.active.map(\.id) == [first.id])

    let stop = try JSONEncoder().encode(["awake", "stop", "--id", first.id])
    _ = await AutomationCommands.reply(to: stop, model: model, isConnected: { false })
    #expect(sessions.active.isEmpty)
    #expect(released == [2, 1])
  }

  @Test func realTransportAndRouterWithFakePower() async throws {
    let policy = AutomationPolicy(defaults: InMemoryDefaults())
    var released: [UInt32] = []
    let sessions = AwakeSessions(lidSleep: nil, policy: { policy }, supply: { .ac },
                                 acquire: { _, _ in 42 }, release: { released.append($0) })
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), automation: policy, awakeSessions: sessions)
    let path = "/tmp/candela-\(UUID().uuidString).sock"
    let server = try AutomationServer(path: path) { data, isConnected in
      await AutomationCommands.reply(to: data, model: model, isConnected: isConnected)
    }
    defer { withExtendedLifetime(server) {} }
    func request(_ args: [String]) async throws -> Response {
      let bytes = try await Task.detached {
        try JSONSerialization.data(withJSONObject: Client.request(args, path: path))
      }.value
      return try #require(JSONSerialization.jsonObject(with: bytes) as? Response)
    }
    func denied(_ args: [String], _ code: String) async {
      do {
        _ = try await request(args)
        Issue.record("Unexpected permission or parsing success")
      } catch {
        #expect((error as? Failure)?.code == code)
      }
    }
    #expect(try await request(["capabilities"])["enabled"] as? Bool == false)
    let disabled = try await request(["doctor"])
    #expect(disabled["helper"] as? String == "disabled" && disabled["permissions"] == nil)
    await denied(["status"], "disabled")
    let start = ["awake", "start", "--name", "Build", "--max", "4h", "--key", UUID().uuidString]
    await denied(start, "disabled")
    policy.enabled = true
    let doctor = try await request(["doctor"])
    #expect(doctor["appVersion"] as? String == AppInfo.version)
    let permissions = try #require(doctor["permissions"] as? Response)
    #expect(permissions["awake"] as? Bool == false)
    #expect(sessions.active.isEmpty)
    await denied(start, "permission_denied")
    policy.awake = true
    await denied(start + ["--display"], "permission_denied")
    await denied(start + ["--max", "10m"], "usage")
    await denied(["awake", "start", "--max", "999h"], "duration_limit")
    await denied(["display", "list"], "permission_denied")
    let first = try await request(start)
    let id = try #require((first["session"] as? Response)?["id"] as? String)
    let again = try await request(start)
    #expect((again["session"] as? Response)?["id"] as? String == id)
    let status = try await request(["status"])
    let power = try #require(status["power"] as? Response)
    #expect(Set(power.keys) == ["source", "batteryPercent", "isCharging", "lidClosed"])
    let active = try #require(status["sessions"] as? [Response])
    #expect(active.count == 1)
    #expect(active.first?["id"] == nil)
    await denied(["awake", "stop", "--id", "other"], "not_found")
    _ = try await request(["awake", "stop", "--id", id])
    #expect(released == [42])
    #expect(sessions.active.isEmpty)
  }
}
