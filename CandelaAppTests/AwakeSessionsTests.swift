import AppKit
import CandelaKit
import Foundation
import Testing

@MainActor
struct AwakeSessionsTests {
  @MainActor private final class Rig {
    let policy = AutomationPolicy(defaults: InMemoryDefaults())
    var supply = AwakeSessions.Supply.ac
    var now = Date()
    var instant = ContinuousClock.now
    var requests: [Bool] = []
    var released: [UInt32] = []
    var leases: [Date?] = []
    var refuse = false
    var revokeDuringSetup = false
    var approved = true
    var replyDuringTracking = false
    var delayNextReply = false
    var connected = true
    var pendingReply: (@MainActor @Sendable () -> Void)?
    lazy var lid: LidSleepController = {
      let controller = LidSleepController(serviceStatus: { [unowned self] in approved ? .enabled : .requiresApproval },
        register: { Issue.record("Automation must not register a helper") }, send: { [unowned self] request, reply in
          if case .status = request { return reply(LidSleepStatus(supportsAutomation: true)) }
          guard case .automation(let end, _) = request else {
            Issue.record("Automation must not touch the manual hold")
            return reply(LidSleepStatus(failure: .unavailable))
          }
          leases.append(end)
          if revokeDuringSetup { policy.enabled = false }
          if refuse { return reply(LidSleepStatus(failure: .unavailable)) }
          let result = LidSleepStatus(deadline: end.map { min($0, now.addingTimeInterval(LidSleepIPC.leaseSeconds)) })
          if delayNextReply {
            delayNextReply = false
            pendingReply = { reply(result) }
          } else if replyDuringTracking { PanelMenu.performDuringTracking { reply(result) } }
          else { reply(result) }
        })
      controller.refresh(keepAwake: KeepAwake(holder: TestPowerAssertion()))
      return controller
    }()
    lazy var sessions = AwakeSessions(lidSleep: lid, policy: { [unowned self] in policy },
      now: { [unowned self] in now }, clock: { [unowned self] in instant },
      supply: { [unowned self] in supply },
      acquire: { [unowned self] display, _ in
        requests.append(display)
        return UInt32(requests.count)
      }, release: { [unowned self] in released.append($0) })

    init() {
      policy.enabled = true
      policy.awake = true
    }

    func start(_ seconds: TimeInterval = 300, display: Bool = false, lid: Bool = false,
               key: String? = nil) async throws -> AwakeSessions.Session {
      try await sessions.start(name: "Build", seconds: seconds, display: display, lidClosed: lid, key: key)
    }

    func takeReply() async throws -> @MainActor @Sendable () -> Void {
      let limit = ContinuousClock.now.advanced(by: .seconds(3))
      while pendingReply == nil && ContinuousClock.now < limit { await Task.yield() }
      defer { pendingReply = nil }
      return try #require(pendingReply)
    }

    func track(until done: () -> Bool) {
      let deadline = Date().addingTimeInterval(0.3)
      // Keep the mode alive between replies. A timer alone doesn't return
      // control to run(mode:before:), so check the condition in short slices.
      let anchor = Timer(fire: deadline, interval: 0, repeats: false) { _ in }
      RunLoop.main.add(anchor, forMode: .eventTracking)
      defer { anchor.invalidate() }
      while !done() && Date() < deadline {
        guard RunLoop.main.run(mode: .eventTracking, before: Date().addingTimeInterval(0.005)) else { break }
      }
    }
  }

  @Test func menuTrackingKeepsRenewingAndRevokesTheHoldOnBattery() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    let job = try await rig.start(lid: true)
    // Stagger ordinary deadlines so each real one-shot timer is due in
    // 10 ms, while each tick advances both injected clocks by 20 seconds.
    for seconds in [0.01, 20.01, 40.01] { _ = try await rig.start(seconds) }
    rig.replyDuringTracking = true
    for count in 2...3 {
      rig.now.addTimeInterval(20)
      rig.instant = rig.instant.advanced(by: .seconds(20))
      rig.track { rig.leases.count >= count }
      try #require(rig.leases.count == count)
      #expect(rig.leases.last == .some(job.deadline))
    }
    rig.supply = .battery(10)
    rig.track { rig.sessions.history.contains { $0.id == job.id } }
    #expect(rig.sessions.active.isEmpty)
    #expect(rig.released.sorted() == [1, 2, 3, 4])
    #expect(rig.leases.last == .some(nil))
  }

  @Test func openingMenuDuringSetupDoesNotStrandQueuedStopOrRenewal() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    let first = try await rig.start(24, lid: true)
    let other = try await rig.start()
    _ = try await rig.start(0.02)
    rig.delayNextReply = true
    let start = Task { try await rig.start(lid: true) }
    let reply = try await rig.takeReply()
    var stopping = false
    let stop = Task {
      stopping = true
      try await rig.sessions.stop(id: other.id)
    }
    let limit = ContinuousClock.now.advanced(by: .seconds(3))
    while !stopping && ContinuousClock.now < limit { await Task.yield() }
    #expect(stopping)
    rig.replyDuringTracking = true
    PanelMenu.performDuringTracking(reply)
    rig.track { rig.sessions.history.contains { $0.id == other.id } }
    #expect(!rig.sessions.active.contains { $0.id == other.id })
    rig.now.addTimeInterval(20)
    rig.instant = rig.instant.advanced(by: .seconds(20))
    rig.track { rig.leases.count >= 3 }
    #expect(rig.leases.count == 3)
    #expect(rig.sessions.active.contains { $0.id == first.id })
    _ = try await start.value
    try await stop.value
    await rig.sessions.stopAll()
  }

  @Test func cancellingWhileTheHelperIsStartingRollsBackTheHold() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    rig.delayNextReply = true
    let start = Task { try await rig.start(lid: true) }
    let reply = try await rig.takeReply()
    start.cancel()
    reply()
    await #expect(throws: AutomationError.self) { try await start.value }
    #expect(rig.sessions.active.isEmpty)
    #expect(rig.released == [1])
    #expect(rig.leases.last == .some(nil))
  }

  @Test func callerLostAfterApprovalReleasesOnlyItsUnclaimedHoldDuringTracking() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    let existing = try await rig.start(0.02)
    rig.delayNextReply = true
    let start = Task {
      try await rig.sessions.start(name: "Build", seconds: 300, display: false, lidClosed: true,
                                   isConnected: { rig.connected })
    }
    let reply = try await rig.takeReply()
    PanelMenu.performDuringTracking {
      reply()
      // The helper approved the request but the CLI timed out before
      // its suspended handler could return a session ID.
      rig.connected = false
    }
    rig.track { rig.released == [2] }
    #expect(rig.released == [2])
    #expect(rig.leases.last == .some(nil))
    await #expect(throws: AutomationError.self) { try await start.value }
    #expect(rig.sessions.active.map(\.id) == [existing.id])
    await rig.sessions.stopAll()
  }

  @Test func expiredApprovalCannotStartACommand() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    rig.delayNextReply = true
    let start = Task { try await rig.start(10, lid: true) }
    let reply = try await rig.takeReply()
    reply()
    rig.instant = rig.instant.advanced(by: .seconds(11))
    await #expect(throws: AutomationError.self) { try await start.value }
    #expect(rig.released == [1])
    #expect(rig.leases.last == .some(nil))
  }

  @Test func cancelledCallerAfterApprovalLeavesItsQueuedRetryAlive() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    rig.delayNextReply = true
    let original = Task { try await rig.start(lid: true, key: "build") }
    let reply = try await rig.takeReply()
    var retrying = false
    let retry = Task {
      retrying = true
      return try await rig.start(lid: true, key: "build")
    }
    let limit = ContinuousClock.now.advanced(by: .seconds(3))
    while !retrying && ContinuousClock.now < limit { await Task.yield() }
    try #require(retrying)
    reply()
    original.cancel()
    await #expect(throws: AutomationError.self) { try await original.value }
    let item = try await retry.value
    #expect(rig.sessions.active.map(\.id) == [item.id])
    #expect(rig.requests == [false])
    #expect(rig.released.isEmpty)
    try await rig.sessions.stop(id: item.id)
  }

  @Test func systemAndDisplayHoldsEndIndependently() async throws {
    let rig = Rig()
    rig.policy.displayAwake = true
    let system = try await rig.start()
    let display = try await rig.start(10, display: true)
    #expect(rig.requests == [false, true])
    rig.now.addTimeInterval(11)
    await rig.sessions.refresh()
    #expect(rig.sessions.active.map(\.id) == [system.id])
    #expect(rig.sessions.history.first?.id == display.id)
    #expect(rig.released == [2])
    try await rig.sessions.stop(id: system.id)
    try await rig.sessions.stop(id: system.id)
    #expect(rig.released == [2, 1])
  }

  @Test func overnightJobsShareShortLeasesUntilTheLastJobEnds() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    let end = rig.now.addingTimeInterval(8 * 3600)
    let longest = try await rig.start(8 * 3600, lid: true)
    let other = try await rig.start(8 * 3600, lid: true)
    // Drive the normal five-second checks on both clocks. A command
    // finishing halfway through must not strand or end the other hold.
    var lastRenewal = rig.now
    for tick in 1...(8 * 3600 / 5) {
      rig.now.addTimeInterval(5)
      rig.instant = rig.instant.advanced(by: .seconds(5))
      let previous = rig.leases.count
      try #require(rig.now.timeIntervalSince(lastRenewal) < LidSleepIPC.leaseSeconds)
      await rig.sessions.refresh()
      if rig.leases.count != previous { lastRenewal = rig.now }
      if tick == 4 * 3600 / 5 {
        try await rig.sessions.stop(id: other.id)
        #expect(rig.released == [2])
      }
      if rig.now < end {
        try #require(rig.leases.last == .some(end))
        try #require(rig.sessions.active.first?.id == longest.id)
      }
    }
    #expect(rig.sessions.active.isEmpty)
    #expect(rig.released == [2, 1])
    #expect(rig.leases.last == .some(nil))
    #expect(rig.sessions.history.map(\.reason) == ["Expired", "Stopped"])
  }

  @Test func retriesDoNotExtendOrDuplicateHolds() async throws {
    let rig = Rig()
    let item = try await rig.start(key: "unique")
    rig.now.addTimeInterval(5)
    let retry = try await rig.start(key: "unique")
    #expect(item.id == retry.id)
    #expect(item.deadline == retry.deadline)
    #expect((try? await rig.start(301, key: "unique")) == nil)
    #expect(rig.requests == [false])
    await rig.sessions.stopAll()
  }

  @Test func disconnectedStartCannotTakeAnAssertionOrUndoAnEarlierStart() async throws {
    let rig = Rig()
    let existing = try await rig.start(key: "same")
    for key in ["new", "same"] {
      await #expect(throws: AutomationError.self) {
        try await rig.sessions.start(name: "Build", seconds: 300, display: false, lidClosed: false,
                                     key: key, isConnected: { false })
      }
    }
    #expect(rig.requests == [false])
    #expect(rig.released.isEmpty)
    #expect(rig.sessions.active.map(\.id) == [existing.id])
    try await rig.sessions.stop(id: existing.id)
  }

  @Test func disconnectDuringHelperStartReleasesOnlyTheNewRequest() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    let existing = try await rig.start()
    await #expect(throws: AutomationError.self) {
      try await rig.sessions.start(name: "New job", seconds: 300, display: false, lidClosed: true,
                                   isConnected: { rig.leases.isEmpty })
    }
    #expect(rig.leases == [rig.now.addingTimeInterval(300), nil])
    #expect(rig.released == [2])
    #expect(rig.sessions.active.map(\.id) == [existing.id])
    try await rig.sessions.stop(id: existing.id)
  }

  @Test func disconnectedExtensionRestoresTheExistingLidDeadline() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    let first = try await rig.start(20, lid: true)
    await #expect(throws: AutomationError.self) {
      try await rig.sessions.start(name: "Longer job", seconds: 300, display: false, lidClosed: true,
                                   isConnected: { rig.leases.count == 1 })
    }
    #expect(rig.leases == [first.deadline, rig.now.addingTimeInterval(300), first.deadline])
    #expect(rig.released == [2])
    #expect(rig.sessions.active.map(\.id) == [first.id])
    try await rig.sessions.stop(id: first.id)
  }

  @Test func requestsFailClosedBeforeTakingAnAssertion() async {
    let rig = Rig()
    #expect((try? await rig.start(display: true)) == nil)
    #expect((try? await rig.start(lid: true)) == nil)
    #expect((try? await rig.start(36000)) == nil)
    #expect((try? await rig.start(.nan)) == nil)
    rig.policy.lidClosed = true
    rig.approved = false
    #expect((try? await rig.start(lid: true)) == nil)
    rig.supply = .unknown
    #expect((try? await rig.start()) == nil)
    rig.supply = .battery(20)
    #expect((try? await rig.start()) == nil)
    rig.policy.requireAC = true
    rig.supply = .battery(95)
    #expect((try? await rig.start()) == nil)
    rig.supply = .ac
    rig.policy.enabled = false
    #expect((try? await rig.start()) == nil)
    #expect(rig.requests.isEmpty)
    #expect(rig.leases.isEmpty)
  }

  @Test func unplugAndPolicyRevocationEndLiveSessions() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    _ = try await rig.start(lid: true)
    _ = try await rig.start()
    rig.policy.lidClosed = false
    await rig.sessions.refresh()
    #expect(rig.released == [1])
    #expect(rig.leases.count == 2)
    #expect(rig.leases.compactMap { $0 }.count == 1)
    rig.supply = .battery(10)
    await rig.sessions.refresh()
    #expect(rig.released == [1, 2])
    #expect(rig.sessions.active.isEmpty)
  }

  @Test func stricterDurationLimitEndsLongHoldsAndHistoryIsBounded() async throws {
    let rig = Rig()
    _ = try await rig.start(7200)
    rig.policy.maxHours = 1
    await rig.sessions.refresh()
    #expect(rig.sessions.active.isEmpty)
    #expect(rig.released == [1])
    for _ in 0..<21 {
      let session = try await rig.start()
      try await rig.sessions.stop(id: session.id)
    }
    #expect(rig.sessions.history.count == 20)
    #expect(rig.released.count == 22)
  }

  @Test func revocationDuringSetupRollsBackTheLidLease() async {
    let rig = Rig()
    rig.policy.lidClosed = true
    rig.revokeDuringSetup = true
    #expect((try? await rig.start(lid: true)) == nil)
    #expect(rig.sessions.active.isEmpty)
    #expect(rig.released == [1])
    #expect(rig.leases.count == 2)
    #expect(rig.leases.compactMap { $0 }.count == 1)
  }

  @Test func failedLidReleaseStaysPendingAcrossStopRetriesUntilAcknowledged() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    let item = try await rig.start(lid: true)
    rig.refuse = true
    for _ in 0..<2 {
      await #expect(throws: AutomationError.self) { try await rig.sessions.stop(id: item.id) }
      #expect(rig.sessions.history.isEmpty)
      #expect(rig.sessions.errorMessage != nil)
    }
    #expect(rig.leases.count == 3)
    rig.refuse = false
    await rig.sessions.refresh()
    #expect(rig.leases.count == 4)
    #expect(rig.sessions.errorMessage == nil)
    try await rig.sessions.stop(id: item.id)
    #expect(rig.sessions.history.map(\.id) == [item.id])
    #expect(rig.released == [1])
  }

  @Test func unacknowledgedReleaseRetriesUntilLeaseExpires() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    let item = try await rig.start(lid: true)
    rig.refuse = true
    await rig.sessions.stopAll()
    #expect(rig.sessions.history.isEmpty)
    rig.instant = rig.instant.advanced(by: .seconds(LidSleepIPC.leaseSeconds))
    try await rig.sessions.stop(id: item.id)
    #expect(rig.sessions.history.map(\.id) == [item.id])
    #expect(rig.sessions.errorMessage == nil)
  }

  @Test func aLostStartReplyStillSendsARelease() async {
    let rig = Rig()
    rig.policy.lidClosed = true
    rig.refuse = true
    #expect((try? await rig.start(lid: true)) == nil)
    #expect(rig.sessions.active.isEmpty)
    #expect(rig.leases.count == 2)
    #expect(rig.released == [1])
    rig.refuse = false
    await rig.sessions.refresh()
    #expect(rig.leases.count == 3)
    #expect(rig.sessions.errorMessage == nil)
  }

  @Test func movingClockBackwardsDoesNotDelayRenewalOrProlongASession() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    let item = try await rig.start(60, lid: true)
    rig.now.addTimeInterval(-3600)
    rig.instant = rig.instant.advanced(by: .seconds(21))
    await rig.sessions.refresh()
    #expect(rig.leases.count == 2)
    #expect(rig.sessions.active.map(\.id) == [item.id])
    rig.instant = rig.instant.advanced(by: .seconds(39))
    await rig.sessions.refresh()
    #expect(rig.sessions.active.isEmpty)
    #expect(rig.leases.count == 3)
    #expect(rig.released == [1])
  }

  @Test func lidHoldsShareALeaseAndRenewalFailureReleasesAssertions() async throws {
    let rig = Rig()
    rig.policy.lidClosed = true
    let first = try await rig.start(lid: true)
    _ = try await rig.start(lid: true)
    try await rig.sessions.stop(id: first.id)
    #expect(rig.leases.count == 1)
    #expect(rig.released == [1])
    rig.now.addTimeInterval(30)
    rig.refuse = true
    await rig.sessions.refresh()
    #expect(rig.released == [1, 2])
    #expect(rig.sessions.active.isEmpty)
    #expect(rig.sessions.errorMessage != nil)
  }
}
