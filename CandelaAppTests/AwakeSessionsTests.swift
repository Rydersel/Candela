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
          reply(LidSleepStatus(deadline: end.map { min($0, now.addingTimeInterval(LidSleepIPC.leaseSeconds)) }))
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
