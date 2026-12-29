import Foundation
import Testing

@MainActor
struct LidSleepSessionTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  @Test func extendingAHoldKeepsSleepDisabledUntilTheNewDeadline() throws {
    let rig = try Rig()
    let session = rig.session()
    let first = now.addingTimeInterval(60)
    let second = now.addingTimeInterval(120)
    #expect(session.start(until: first, now: now).deadline == first)
    #expect(session.start(until: second, now: now).deadline == second)
    #expect(session.status(now: first).deadline == second)
    #expect(rig.disabled)
    #expect(session.status(now: second).deadline == nil)
    #expect(!rig.disabled)
    #expect(!rig.journal.exists)
  }

  @Test func anOverrideFromAnotherProcessIsLeftAlone() throws {
    let rig = try Rig(disabled: true)
    let session = rig.session()
    #expect(session.start(until: now.addingTimeInterval(60), now: now).failure == .alreadyDisabled)
    #expect(session.stop().failure == nil)
    #expect(rig.disabled)
    #expect(!rig.journal.exists)
  }

  @Test func anOverridePersistedButNotYetAppliedCannotBeClaimed() throws {
    let rig = try Rig()
    rig.configuredOverride = true
    let session = rig.session()
    #expect(session.start(until: now.addingTimeInterval(60), now: now).failure == .alreadyDisabled)
    #expect(!rig.disabled)
    #expect(!rig.journal.exists)
  }

  @Test func restartingTheHelperRestoresAnInterruptedHold() throws {
    let rig = try Rig()
    let session = rig.session()
    #expect(session.start(until: now.addingTimeInterval(60), now: now).failure == nil)
    #expect(rig.disabled)
    let restarted = rig.session()
    #expect(restarted.status(now: now).deadline == nil)
    #expect(!rig.disabled)
    #expect(!rig.journal.exists)
  }

  @Test func failedExpiryRetainsOwnershipForRetry() throws {
    let rig = try Rig()
    let session = rig.session()
    let deadline = now.addingTimeInterval(60)
    #expect(session.start(until: deadline, now: now).failure == nil)
    rig.refuseRestore = true
    #expect(session.status(now: deadline).failure == .restoreFailed)
    #expect(rig.disabled)
    #expect(rig.journal.exists)
    rig.refuseRestore = false
    #expect(session.status(now: deadline).failure == nil)
    #expect(!rig.disabled)
    #expect(!rig.journal.exists)
  }

  @Test func expiredRequestsCannotChangeSleep() throws {
    let rig = try Rig()
    #expect(rig.session().start(until: now, now: now).failure == .invalidDeadline)
    #expect(!rig.disabled)
    #expect(!rig.journal.exists)
  }

  @Test func automationNeverLightsTheMenuSwitchOrClearsAManualHold() throws {
    let rig = try Rig()
    let session = rig.session()
    let end = now.addingTimeInterval(3600)
    let lease = session.automation(pid: 43, until: end, renewing: false, now: now)
    #expect(lease.deadline == now.addingTimeInterval(LidSleepIPC.leaseSeconds))
    #expect(session.status(now: now).deadline == nil)
    #expect(rig.disabled)
    #expect(session.start(until: end, now: now).deadline == end)
    #expect(session.automation(pid: 43, until: nil, renewing: true, now: now).failure == nil)
    #expect(session.status(now: now).deadline == end)
    #expect(rig.disabled)
    #expect(session.stop().failure == nil)
    #expect(!rig.disabled)
  }

  @Test func automationExpiresEvenIfTheClientDiesAndManualStopLeavesItAlone() throws {
    let rig = try Rig()
    let session = rig.session()
    let end = now.addingTimeInterval(3600)
    #expect(session.start(until: end, now: now).deadline == end)
    #expect(session.automation(pid: 43, until: end, renewing: false, now: now).failure == nil)
    #expect(session.stop().failure == nil)
    #expect(rig.disabled)
    let next = now.addingTimeInterval(20)
    let renewed = session.automation(pid: 43, until: end, renewing: true, now: next)
    #expect(renewed.deadline == next.addingTimeInterval(LidSleepIPC.leaseSeconds))
    #expect(session.status(now: next.addingTimeInterval(LidSleepIPC.leaseSeconds)).failure == nil)
    #expect(!rig.disabled)
    #expect(!rig.journal.exists)
  }

  @Test func eachClientCanOnlyEndItsOwnAutomationLease() throws {
    let rig = try Rig()
    let session = rig.session()
    let end = now.addingTimeInterval(60)
    #expect(session.automation(pid: 43, until: end, renewing: false, now: now).failure == nil)
    #expect(session.automation(pid: 52, until: end, renewing: false, now: now).failure == nil)
    #expect(session.automation(pid: 43, until: nil, renewing: false, now: now).failure == nil)
    #expect(rig.disabled)
    #expect(session.automation(pid: 52, until: nil, renewing: false, now: now).failure == nil)
    #expect(!rig.disabled)
  }

  @Test func oneClientExitingKeepsTheOtherClientsLeaseRenewable() throws {
    let rig = try Rig()
    let helper = rig.session()
    let end = now.addingTimeInterval(300)
    for pid: pid_t in [43, 52] {
      #expect(helper.automation(pid: pid, until: end, renewing: false, now: now).failure == nil)
    }
    rig.exited.insert(43)
    let next = now.addingTimeInterval(1)
    #expect(helper.status(now: next).failure == nil)
    #expect(rig.disabled)
    #expect(helper.automation(pid: 52, until: end, renewing: true, now: next).failure == nil)
    #expect(helper.automation(pid: 52, until: nil, renewing: true, now: next).failure == nil)
    #expect(!rig.disabled)
  }

  @Test(arguments: [false, true])
  func quittingAndRelaunchingDropsOnlyThePreviousAppsLease(manual: Bool) throws {
    let rig = try Rig()
    let helper = rig.session()
    let end = now.addingTimeInterval(3600)
    if manual { #expect(helper.start(until: end, now: now).deadline == end) }
    #expect(helper.automation(pid: 43, until: end, renewing: false, now: now).failure == nil)

    // The service survives an app update. The new process reads the manual
    // timer and can immediately start and stop a job under its own PID.
    rig.exited.insert(43)
    let next = now.addingTimeInterval(1)
    #expect(helper.status(now: next).deadline == (manual ? end : nil))
    #expect(rig.disabled == manual)
    #expect(helper.automation(pid: 52, until: end, renewing: false, now: next).failure == nil)
    #expect(helper.automation(pid: 52, until: nil, renewing: true, now: next).failure == nil)
    #expect(helper.status(now: next).deadline == (manual ? end : nil))
    #expect(helper.stop().failure == nil)
    #expect(!rig.disabled)
    #expect(!rig.journal.exists)
  }

  @Test func renewalCannotUndoAnExternalRelease() throws {
    let rig = try Rig()
    let session = rig.session()
    let end = now.addingTimeInterval(3600)
    #expect(session.automation(pid: 43, until: end, renewing: false, now: now).failure == nil)
    rig.disabled = false
    #expect(session.automation(pid: 43, until: end, renewing: true, now: now).failure == .startFailed)
    #expect(!rig.disabled)
  }

  @MainActor private final class Rig {
    let directory: URL
    let journal: LidSleepJournal
    var disabled: Bool
    var refuseRestore = false
    var configuredOverride: Bool?
    var exited: Set<pid_t> = []

    init(disabled: Bool = false) throws {
      self.disabled = disabled
      directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
      journal = LidSleepJournal(url: directory.appendingPathComponent("override-active"))
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    func session() -> LidSleepSession {
      LidSleepSession(journal: journal, readOverride: { self.disabled },
                      readConfiguredOverride: { self.configuredOverride ?? self.disabled }, writeOverride: { value in
        guard value || !self.refuseRestore else { return false }
        self.disabled = value
        return true
      }, clientExited: { self.exited.contains($0) })
    }
  }
}
