import CandelaKit
import Foundation
import Testing

@MainActor
@Suite("Display refresh across sleep", .timeLimit(.minutes(1)))
struct DisplayRefreshRecoveryTests {
  @Test func recycledIDCannotBeUsedBeforeTheWakeSurvey() async {
    let discovery = ScriptedDiscovery([(79002, UUID().uuidString, "Desk")])
    let policy = AutomationPolicy(defaults: InMemoryDefaults())
    policy.enabled = true
    policy.readDisplays = true
    policy.brightness = true
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), automation: policy, discoverDisplays: discovery.discover)
    await model.refresh()
    #expect(model.profileConnectionGeneration != nil)
    discovery.topology = [(79002, UUID().uuidString, "Replacement")]
    await wake(model)
    #expect(model.profileConnectionGeneration == nil)
    do {
      _ = try await DisplayCommands.run(["brightness", "79002", "45"], model: model, policy: policy)
      Issue.record("Unexpected write before rediscovery")
    } catch {
      #expect((error as? AutomationError)?.code == "display_busy")
    }
    await model.refresh(settling: true)
    #expect(model.profileConnectionGeneration != nil)
    #expect(model.displays.first?.display.name == "Replacement")
  }

  @Test func repeatedDockCyclesReleaseTheOldControllers() async {
    let discovery = ScriptedDiscovery()
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), safeMode: true, discoverDisplays: discovery.discover)
    let key = UUID().uuidString
    let retired = NSHashTable<BrightnessController>.weakObjects()
    await model.recoverInterruptedDims()
    for cycle in 0..<64 {
      let id = UInt32(79003 + cycle % 2)
      discovery.topology = [(id, key, "Dock")]
      await model.refresh(settling: true)
      #expect(model.displays.map(\.id) == [id])
      retired.add(model.controller(for: id))
      discovery.topology = []
      #expect(await model.refresh(settling: true) == [id])
    }
    // A cancelled poller or outstanding capability read can briefly hold
    // its last target until the task has returned.
    let limit = ContinuousClock.now + .seconds(2)
    while !retired.allObjects.isEmpty && ContinuousClock.now < limit {
      try? await Task.sleep(for: .milliseconds(5))
    }
    #expect(retired.allObjects.isEmpty)
  }

  @Test func wakeDuringAReadReplacesTheDepartedMonitorBeforeReturning() async {
    let rig = Rig()
    let model = rig.model()
    var departures: [[UInt32]] = []
    model.onDisplaysDeparted = { departures.append($0) }
    let first = Task { await model.refresh() }
    await rig.slow.waitForRead()
    rig.discovery.topology = [(79001, "replacement", "New monitor")]
    await wake(model)
    // The caller joins the blocked pass before this main-actor task can run.
    Task { @MainActor in await rig.slow.release() }
    await model.refresh(settling: true)
    #expect(model.displays.map(\.display.persistenceKey) == ["replacement"])
    #expect(departures == [[79001]])
    _ = await first.value
  }

  @Test func wakeRechecksAudioAfterAnOldProbeFinishesLate() async {
    let rig = Rig()
    let model = rig.model(safeMode: true)
    await model.refresh()
    await rig.slow.waitForRead()
    await wake(model)
    await model.refresh(settling: true)
    #expect(model.volumeSupport[rig.key] == nil)
    await rig.slow.release()
    let limit = ContinuousClock.now + .seconds(2)
    while model.volumeSupport[rig.key] == nil && ContinuousClock.now < limit {
      try? await Task.sleep(for: .milliseconds(5))
    }
    #expect(model.volumeSupport[rig.key] == .supported)
    #expect(model.muteSupport[rig.key] == .supported)
  }

  @Test func sleepingScreensParkPollingUntilFreshDiscovery() async {
    let discovery = ScriptedDiscovery([(79002, UUID().uuidString, "Desk")])
    let model = AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                         audioDevices: FakeAudio(), safeMode: true, discoverDisplays: discovery.discover)
    await model.refresh()
    await model.recoverInterruptedDims()
    #expect(model.isNativeBrightnessPolling)
    var events = model.displayManager.topologyChanges.makeAsyncIterator()
    model.displayManager.noteSleep()
    model.pausePollingIfAsleep()
    #expect(!model.isNativeBrightnessPolling)
    model.notePollConsumerAppeared()
    #expect(!model.isNativeBrightnessPolling)
    model.displayManager.noteWake()
    _ = await events.next()
    model.notePollConsumerAppeared()
    #expect(!model.isNativeBrightnessPolling)
    await model.refresh(settling: true)
    // A delayed sleep callback should leave the new job alone.
    model.pausePollingIfAsleep()
    #expect(model.isNativeBrightnessPolling)
  }

  private func wake(_ model: AppModel) async {
    var events = model.displayManager.topologyChanges.makeAsyncIterator()
    model.displayManager.noteSleep()
    model.displayManager.noteWake()
    _ = await events.next()
  }

  @MainActor private final class Rig {
    let key = UUID().uuidString
    let slow = DelayedMonitor()
    let discovery = ScriptedDiscovery()
    func model(safeMode: Bool = false) -> AppModel {
      discovery.topology = [(79001, key, "Original monitor")]
      var first = true
      return AppModel(shade: FakeShade(), gamma: FakeGamma(), hdrToggling: FakeHDR(),
                      audioDevices: FakeAudio(), safeMode: safeMode, discoverDisplays: { ids in
        let survey = self.discovery.discover(ids)
        let writer: any DDCWriting = first ? self.slow : FakeDDCWriter(capabilities: "(vcp(10 62 8D))")
        first = false
        return .init(controlled: survey.controlled.map { ($0.display, writer, $0.facts) }, report: survey.report)
      })
    }
  }
}

private actor DelayedMonitor: DDCWriting {
  private var started: CheckedContinuation<Void, Never>?
  private var pending: CheckedContinuation<Void, Never>?
  private var released = false

  func waitForRead() async {
    if pending == nil { await withCheckedContinuation { started = $0 } }
  }
  func release() {
    released = true
    pending?.resume()
    pending = nil
  }
  private func pause() async {
    guard !released else { return }
    await withCheckedContinuation {
      pending = $0
      started?.resume()
      started = nil
    }
  }
  func read(command: UInt8) async -> (current: UInt16, max: UInt16)? {
    await pause()
    return nil
  }
  func readCapabilityString() async -> String? {
    await pause()
    return "(vcp(10))"
  }
  func write(command: UInt8, value: UInt16) async -> Bool { false }
}
