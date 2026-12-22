import Darwin
import Foundation
import IOKit
import os

private let log = Logger(subsystem: LidSleepIPC.serviceName, category: "Power")

private enum SystemSleepOverride {
  static func read() -> Bool? {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != IO_OBJECT_NULL else { return nil }
    defer { IOObjectRelease(root) }
    guard let value = IORegistryEntryCreateCFProperty(root, "SleepDisabled" as CFString, nil, 0) else {
      // powerd can omit the property when no override has ever been set.
      return false
    }
    return value.takeRetainedValue() as? Bool
  }

  static func readConfigured() -> Bool? {
    guard let output = runPmset(["-g"], captureOutput: true),
          let header = output.range(of: "Currently in use:") else { return nil }
    for line in output[..<header.lowerBound].split(whereSeparator: \.isNewline) {
      let fields = line.split(whereSeparator: \.isWhitespace)
      guard fields.first == "SleepDisabled" else { continue }
      switch fields.dropFirst().first {
      case "0": return false
      case "1": return true
      default: return nil
      }
    }
    // pmset omits this setting when it has never been written.
    return false
  }

  static func write(_ disabled: Bool) -> Bool {
    guard runPmset(["-a", "disablesleep", disabled ? "1" : "0"]) != nil,
          readConfigured() == disabled else {
      log.error("SleepDisabled preference did not reach the requested value")
      return false
    }
    let readbackDeadline = DispatchTime.now() + .seconds(1)
    repeat {
      if read() == disabled { return true }
      Thread.sleep(forTimeInterval: 0.025)
    } while DispatchTime.now() < readbackDeadline
    log.error("Live SleepDisabled did not reach the requested value")
    return false
  }

  private static func runPmset(_ arguments: [String], captureOutput: Bool = false) -> String? {
    let process = Process()
    let output = captureOutput ? Pipe() : nil
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    process.environment = ["LC_ALL": "C"]
    process.arguments = arguments
    process.standardOutput = output
    do {
      try process.run()
    } catch {
      log.error("Could not launch pmset: \(error.localizedDescription, privacy: .public)")
      return nil
    }

    // Keep the serialized helper responsive if power-management IPC stalls.
    let timeout = DispatchTime.now() + .seconds(3)
    while process.isRunning && DispatchTime.now() < timeout {
      Thread.sleep(forTimeInterval: 0.02)
    }
    guard !process.isRunning else {
      kill(process.processIdentifier, SIGKILL)
      process.waitUntilExit()
      log.error("pmset timed out")
      return nil
    }
    guard process.terminationStatus == 0 else { return nil }
    guard let output else { return "" }
    return String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)
  }
}

@MainActor
private final class Helper {
  let session: LidSleepSession
  private var timer: Timer?

  init(session: LidSleepSession) {
    self.session = session
    _ = session.status()
    scheduleCleanup()
  }

  func scheduleCleanup() {
    guard session.needsCleanup else {
      timer?.invalidate()
      timer = nil
      return
    }
    guard timer == nil else { return }
    // Check the wall clock even if a system clock change moves the deadline.
    // The timer exists only while the helper owns an override.
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        _ = self.session.status()
        self.scheduleCleanup()
      }
    }
    self.timer = timer
    RunLoop.main.add(timer, forMode: .common)
  }
}

private final class Listener: NSObject, NSXPCListenerDelegate, LidSleepService {
  private let helper: Helper

  init(helper: Helper) { self.helper = helper }

  func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
    guard connection.effectiveUserIdentifier != 0 else { return false }
    connection.setCodeSigningRequirement(LidSleepIPC.appRequirement)
    connection.exportedInterface = NSXPCInterface(with: LidSleepService.self)
    connection.exportedObject = self
    connection.resume()
    return true
  }

  func status(reply: @escaping @Sendable (Date?, Int) -> Void) {
    Task { @MainActor [helper] in
      let result = helper.session.status()
      helper.scheduleCleanup()
      reply(result.deadline, result.failure?.rawValue ?? LidSleepIPC.automationStatus)
    }
  }

  func start(until deadline: Date, reply: @escaping @Sendable (Date?, Int) -> Void) {
    Task { @MainActor [helper] in
      let result = helper.session.start(until: deadline)
      helper.scheduleCleanup()
      reply(result.deadline, result.failure?.rawValue ?? 0)
    }
  }

  func automation(until deadline: Date?, renewing: Bool, reply: @escaping @Sendable (Date?, Int) -> Void) {
    guard let pid = NSXPCConnection.current()?.processIdentifier else {
      reply(nil, LidSleepFailure.unavailable.rawValue)
      return
    }
    Task { @MainActor [helper] in
      let result = helper.session.automation(pid: pid, until: deadline, renewing: renewing)
      helper.scheduleCleanup()
      reply(result.deadline, result.failure?.rawValue ?? 0)
    }
  }

  func stop(reply: @escaping @Sendable (Date?, Int) -> Void) {
    Task { @MainActor [helper] in
      let result = helper.session.stop()
      helper.scheduleCleanup()
      reply(result.deadline, result.failure?.rawValue ?? 0)
    }
  }
}

@MainActor
private func runHelper() {
  guard geteuid() == 0 else { exit(EXIT_FAILURE) }
  // /var/db is root-owned. No path or argument comes from the client.
  umask(0o077)
  let marker = URL(fileURLWithPath: "/var/db/com.rydersel.Candela.LidSleep-override")
  let session = LidSleepSession(journal: LidSleepJournal(url: marker),
                                readOverride: SystemSleepOverride.read,
                                readConfiguredOverride: SystemSleepOverride.readConfigured,
                                writeOverride: SystemSleepOverride.write)
  let helper = Helper(session: session)

  signal(SIGTERM, SIG_IGN)
  let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
  termination.setEventHandler {
    MainActor.assumeIsolated { _ = session.restore() }
    exit(EXIT_SUCCESS)
  }
  termination.resume()

  let listener = NSXPCListener(machServiceName: LidSleepIPC.serviceName)
  let delegate = Listener(helper: helper)
  listener.delegate = delegate
  listener.resume()
  withExtendedLifetime((listener, delegate, termination)) { RunLoop.main.run() }
}

runHelper()
