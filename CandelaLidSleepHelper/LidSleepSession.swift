import Foundation
#if !LID_SLEEP_HELPER
import CandelaKit
#endif

/// The marker belongs to the helper and is written before changing system
/// settings. launchd uses it to restart the helper if cleanup is still due.
struct LidSleepJournal {
  let url: URL

  var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

  func begin() throws {
    try Data().write(to: url, options: .atomic)
    do {
      let file = try FileHandle(forWritingTo: url)
      defer { try? file.close() }
      try file.synchronize()
      let directory = open(url.deletingLastPathComponent().path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
      guard directory >= 0 else { throw POSIXError(.EIO) }
      defer { close(directory) }
      guard fsync(directory) == 0 else { throw POSIXError(.EIO) }
    } catch {
      try? clear()
      throw error
    }
  }

  func clear() throws {
    if exists { try FileManager.default.removeItem(at: url) }
  }
}

@MainActor
final class LidSleepSession {
  // The menu owns one independent deadline. Each signed app process can also
  // renew a short lease. An app crash must never turn an unattended job into
  // an overnight global override. A backwards clock change cannot extend it.
  private struct Lease {
    let deadline: Date
    let expiry: ContinuousClock.Instant
  }
  private var leases: [pid_t: Lease] = [:]
  private var deadline: Date?
  private let journal: LidSleepJournal
  private let readOverride: () -> Bool?
  private let readConfiguredOverride: () -> Bool?
  private let writeOverride: (Bool) -> Bool
  private let clientExited: (pid_t) -> Bool

  init(journal: LidSleepJournal, readOverride: @escaping () -> Bool?,
       readConfiguredOverride: @escaping () -> Bool?, writeOverride: @escaping (Bool) -> Bool,
       clientExited: @escaping (pid_t) -> Bool = { $0 > 0 && kill($0, 0) == -1 && errno == ESRCH }) {
    self.journal = journal
    self.readOverride = readOverride
    self.readConfiguredOverride = readConfiguredOverride
    self.writeOverride = writeOverride
    self.clientExited = clientExited
  }

  var needsCleanup: Bool { journal.exists }

  func start(until requestedDeadline: Date, now: Date = Date()) -> LidSleepStatus {
    guard TimedControlDeadline.isValid(requestedDeadline, now: now) else {
      return LidSleepStatus(deadline: deadline, failure: .invalidDeadline)
    }
    if let failure = acquire(now: now) { return LidSleepStatus(failure: failure) }
    deadline = requestedDeadline
    return LidSleepStatus(deadline: deadline)
  }

  func automation(pid: pid_t, until requested: Date?, renewing: Bool, now: Date = Date()) -> LidSleepStatus {
    guard let requested else {
      leases[pid] = nil
      return LidSleepStatus(failure: status(now: now).failure)
    }
    guard TimedControlDeadline.isValid(requested, now: now) else {
      return LidSleepStatus(failure: .invalidDeadline)
    }
    if let failure = acquire(now: now, renewing: renewing ? pid : nil) {
      return LidSleepStatus(failure: failure)
    }
    let duration = min(requested.timeIntervalSince(now), LidSleepIPC.leaseSeconds)
    let lease = Lease(deadline: min(requested, now.addingTimeInterval(duration)),
                      expiry: .now.advanced(by: .seconds(duration)))
    leases[pid] = lease
    return LidSleepStatus(deadline: lease.deadline)
  }

  private func acquire(now: Date, renewing pid: pid_t? = nil) -> LidSleepFailure? {
    let current = status(now: now)
    if let failure = current.failure { return failure }
    // Do not re-enable sleep prevention after an external release or restart.
    if let pid, leases[pid] == nil { return .startFailed }
    if deadline != nil || !leases.isEmpty { return nil }
    guard let disabled = readOverride(), let configured = readConfiguredOverride() else {
      return .startFailed
    }
    guard !disabled, !configured else { return .alreadyDisabled }
    do {
      try journal.begin()
    } catch {
      return .startFailed
    }
    guard writeOverride(true) else {
      return restore().failure ?? .startFailed
    }
    return nil
  }

  func status(now: Date = Date()) -> LidSleepStatus {
    if let deadline, deadline <= now { self.deadline = nil }
    // On quit or update the signed client stops renewing. Signal 0 probes
    // its XPC PID without signalling it. Only ESRCH proves it's gone; the
    // short lease still bounds uncertain results and a reused PID.
    leases = leases.filter { pid, lease in
      lease.deadline > now && lease.expiry > .now && !clientExited(pid)
    }
    if deadline != nil || !leases.isEmpty {
      if readOverride() == false { return restore() }
      // Never project an automation lease onto the manual display switch.
      return LidSleepStatus(deadline: deadline)
    }
    // An expired hold or a marker inherited from a previous helper needs cleanup.
    return restore()
  }

  func stop() -> LidSleepStatus {
    deadline = nil
    return leases.isEmpty ? restore() : LidSleepStatus()
  }

  func restore() -> LidSleepStatus {
    leases.removeAll()
    deadline = nil
    guard journal.exists else { return LidSleepStatus() }
    // Apply the restore even when the registry currently reads off. A failed
    // enable may have written preferences before powerd updated the registry.
    guard writeOverride(false) else { return LidSleepStatus(failure: .restoreFailed) }
    do {
      try journal.clear()
    } catch {
      return LidSleepStatus(failure: .restoreFailed)
    }
    return LidSleepStatus()
  }
}
