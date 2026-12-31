import CoreGraphics
import Darwin
import Foundation
import os

/// The app opts in only when its entry point can run the recovery process.
/// Preview sessions in other clients keep the system's app-lifetime rollback.
public struct ModePreviewProtection: Sendable {
  let arm: @Sendable (ProtectedSwitch) -> (any ModeWatch)?

  init(arm: @escaping @Sendable (ProtectedSwitch) -> (any ModeWatch)?) {
    self.arm = arm
  }

  public init(executable: URL) {
    arm = { RecoveryProcess(executable: executable, change: $0) }
  }

  public static var isRecoveryProcess: Bool {
    CommandLine.arguments.dropFirst().first == "--watch-resolution"
  }

  /// Called on a worker with the main run loop servicing display changes.
  public static func runRecoveryProcess() -> Never {
    let args = CommandLine.arguments
    guard isRecoveryProcess, args.count == 5, let id = UInt32(args[2]),
          let previous = Int32(args[3]), let requested = Int32(args[4]) else { exit(2) }
    let c = CoreGraphicsDisplayConfigurator()
    // Capture the way back independently. The launch arguments alone can
    // never specify an arbitrary mode to apply after the client goes away.
    guard let display = c.displays().first(where: { $0.id == id }),
          let original = c.modeForRestoration(for: id), original.ioModeID == previous,
          let target = c.publishedForProtection(id).first(where: { $0.ioModeID == requested }),
          let change = ProtectedSwitch(display: id, identity: display.identity, original: original,
                                       target: target, using: c) else { exit(3) }
    guard fcntl(STDOUT_FILENO, F_SETNOSIGPIPE, 1) == 0 else { exit(4) }
    let parent = getppid()
    guard parent > 1, sendByte(ready, to: STDOUT_FILENO) else { exit(4) }
    // Do nothing on a failed handshake. No client is allowed to write until
    // both processes have agreed on the original mode.
    guard receiveByte(STDIN_FILENO, until: .now + .seconds(8)) == armRequest,
          change.live(in: c) == original, sendByte(ready, to: STDOUT_FILENO) else { exit(5) }
    var staging = false
    let deadline = ContinuousClock.now + .seconds(48)
    while getppid() == parent, ContinuousClock.now < deadline {
      let result = receiveByte(STDIN_FILENO, until: min(deadline, .now + .seconds(1)))
      if result == timedOut { continue }
      if result == enterBridge || result == leaveBridge {
        staging = result == enterBridge
        guard change.bridge != nil, sendByte(ready, to: STDOUT_FILENO) else { break }
        continue
      }
      if result == cancelRequest { exit(0) }
      if result == keepRequest, change.canKeep(in: c) { exit(0) }
      break
    }

    // The parent may die inside CGCompleteDisplayConfiguration. Give an
    // in-flight change time to appear even if the first sample is still old.
    let limit = ContinuousClock.now + .seconds(6)
    var attempts = 0
    repeat {
      if let live = change.live(in: c) {
        let owned = live == target || (staging && live == change.bridge)
        if owned, attempts < 2 {
          attempts += 1
          do {
            try c.restore(original, to: id, scope: .session)
            Thread.sleep(forTimeInterval: 0.4)
            if change.live(in: c) == original { exit(10) }
          } catch {
            Logger(subsystem: "com.rydersel.Candela", category: "topology")
              .error("Resolution recovery could not verify the original mode")
          }
        } else if !owned && live != original {
          exit(11) // A later, unrelated user choice.
        }
      }
      Thread.sleep(forTimeInterval: 0.2)
    } while ContinuousClock.now < limit
    exit(12)
  }
}

protocol ModeWatch: Sendable {
  var isRunning: Bool { get }
  func keep() -> Bool
  func stage(_ enabled: Bool) -> Bool
  func stop()
}

struct ProtectedSwitch: Sendable {
  let display: CGDirectDisplayID
  let identity: DisplayConfigIdentity
  let original: DisplayMode
  let target: DisplayMode
  let bridge: DisplayMode?

  init?(display: CGDirectDisplayID, identity: DisplayConfigIdentity, original: DisplayMode,
        target: DisplayMode, using c: any DisplayConfiguring) {
    // WindowServer can undo an app-only preview when it revalidates these
    // HiDPI modes. Limit session writes to the verified combinations.
    func supported(_ m: DisplayMode) -> Bool {
      m.provenance == .coreGraphics && (m.refreshHz == 60 || m.refreshHz == 240)
        && ((m.logicalWidth == 1920 && m.logicalHeight == 1080 && m.pixelWidth == 3840 && m.pixelHeight == 2160)
        || (m.logicalWidth == 3008 && m.logicalHeight == 1692 && m.pixelWidth == 6016 && m.pixelHeight == 3384))
    }
    guard supported(original), supported(target), original.descriptor != target.descriptor,
          original.refreshHz == 240 || target.refreshHz == 240 else { return nil }
    self.display = display
    self.identity = identity
    self.original = original
    self.target = target
    // The ordinary picker has already collapsed refresh twins.
    let modes = (c as? CoreGraphicsDisplayConfigurator)?.publishedForProtection(display) ?? c.modes(for: display)
    let intermediates = modes.filter {
      $0.provenance == .coreGraphics && $0.logicalWidth == 3008 && $0.logicalHeight == 1692
        && $0.pixelWidth == 6016 && $0.pixelHeight == 3384 && $0.refreshHz == 60
    }
    let directPair = (original.logicalWidth == 1920 && original.refreshHz == 60
      && target.logicalWidth == 3008 && target.refreshHz == 240)
      || (target.logicalWidth == 1920 && target.refreshHz == 60
        && original.logicalWidth == 3008 && original.refreshHz == 240)
    bridge = directPair && intermediates.count == 1 ? intermediates.first : nil
    guard modes.filter({ $0.descriptor == original.descriptor }) == [original],
          modes.filter({ $0.descriptor == target.descriptor }) == [target],
          live(in: c) == original else { return nil }
  }

  func live(in c: any DisplayConfiguring) -> DisplayMode? {
    let displays = c.displays()
    guard displays.filter({ $0.identity == identity }).count == 1,
          let row = displays.first(where: { $0.id == display && $0.identity == identity }),
          !row.isBuiltIn, !row.isInMirrorSet, !row.isAlwaysInMirrorSet else { return nil }
    return c.achievedMode(for: display)
  }

  func canKeep(in c: any DisplayConfiguring) -> Bool {
    guard live(in: c) == target else { return false }
    if let timing = c.scanoutTiming(for: display) {
      let verdict = ScanoutVerification.verdict(requested: target, nativePixels: c.nativePixels(for: display),
                                                timing: timing)
      if verdict == .unexpected || verdict == .mismatch { return false }
    }
    return live(in: c) == target
  }
}

private let ready: UInt8 = 1
private let armRequest: UInt8 = 2
private let cancelRequest: UInt8 = 3
private let keepRequest: UInt8 = 4
private let timedOut: UInt8 = 5
private let enterBridge: UInt8 = 6
private let leaveBridge: UInt8 = 7

private func sendByte(_ value: UInt8, to fd: Int32) -> Bool {
  var byte = value
  return Darwin.write(fd, &byte, 1) == 1
}

// nil means closed or broken. A timeout is distinct from parent death.
private func receiveByte(_ fd: Int32, until deadline: ContinuousClock.Instant) -> UInt8? {
  var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
  while ContinuousClock.now < deadline {
    let result = poll(&p, 1, 100)
    if result < 0 && errno != EINTR { return nil }
    if result > 0 {
      var value: UInt8 = 0
      return Darwin.read(fd, &value, 1) == 1 ? value : nil
    }
  }
  return timedOut
}

/// Access to the commands is serialized by ModePreviewSession. Closing
/// the write end without a final command intentionally triggers recovery.
private final class RecoveryProcess: ModeWatch, @unchecked Sendable {
  private let child = Process()
  private let commands = Pipe()
  private let responses = Pipe()
  private let completed = DispatchSemaphore(value: 0)
  var isRunning: Bool { child.isRunning }

  init?(executable: URL, change: ProtectedSwitch) {
    child.executableURL = executable
    child.arguments = ["--watch-resolution", String(change.display), String(change.original.ioModeID),
                       String(change.target.ioModeID)]
    child.standardInput = commands
    child.standardOutput = responses
    child.terminationHandler = { [completed] _ in completed.signal() }
    // An unexpectedly dead helper must not take down the app with SIGPIPE.
    let output = commands.fileHandleForWriting.fileDescriptor
    guard fcntl(output, F_SETNOSIGPIPE, 1) == 0 else { return nil }
    do { try child.run() } catch { return nil }
    let input = responses.fileHandleForReading.fileDescriptor
    let end = ContinuousClock.now + .seconds(5)
    guard receiveByte(input, until: end) == ready,
          sendByte(armRequest, to: output), receiveByte(input, until: end) == ready,
          isRunning else {
      stop()
      return nil
    }
  }

  func stage(_ enabled: Bool) -> Bool {
    isRunning && sendByte(enabled ? enterBridge : leaveBridge, to: commands.fileHandleForWriting.fileDescriptor)
      && receiveByte(responses.fileHandleForReading.fileDescriptor, until: .now + .seconds(2)) == ready
  }

  func keep() -> Bool {
    guard isRunning, sendByte(keepRequest, to: commands.fileHandleForWriting.fileDescriptor),
          completed.wait(timeout: .now() + 3) == .success else { return false }
    return child.terminationReason == .exit && child.terminationStatus == 0
  }

  func stop() {
    if isRunning { _ = sendByte(cancelRequest, to: commands.fileHandleForWriting.fileDescriptor) }
  }

  deinit { try? commands.fileHandleForWriting.close() }
}
