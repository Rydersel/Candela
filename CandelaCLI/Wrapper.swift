import Darwin
import Foundation
import os

enum Wrapper {
  static func run(options: [String], command: [String], report: (Failure) -> Void) throws -> Int32 {
    guard let executable = command.first, !executable.isEmpty, !options.contains("--key") else {
      throw Failure("usage", "Use candela awake [options] -- command arguments. Omit --key for wrapped commands.", status: 2)
    }

    // Keep interactive jobs in the terminal's foreground group. For a headless
    // job, forward cancellation to the shell's workers as well as the shell.
    let grouped = ![STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO].contains { isatty($0) != 0 }
    // A signal may arrive before the session ID is available for cleanup.
    let child = OSAllocatedUnfairLock(initialState: (pid: pid_t(0), interrupted: Int32(0)))
    let signals = [SIGINT, SIGTERM, SIGHUP, SIGQUIT]
    let sources = signals.map { number in
      Darwin.signal(number, SIG_IGN)
      let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
      source.setEventHandler {
        child.withLock { state in
          state.interrupted = number
          if state.pid > 0 { kill(grouped ? -state.pid : state.pid, number) }
        }
      }
      source.resume()
      return source
    }
    defer { sources.forEach { $0.cancel() } }

    var args = ["awake", "start"] + options
    if !options.contains("--name") {
      args += ["--name", URL(fileURLWithPath: executable).lastPathComponent]
    }
    // A dropped reply can leave a running session without a known stop ID.
    // Retry the same start with a private key, never the wrapped command.
    args += ["--key", UUID().uuidString]
    let id: String = try confirmed(args) { response in
      guard let session = response["session"] as? Response,
            let id = session["id"] as? String, !id.isEmpty else { return nil }
      return id
    }

    defer {
      // A task runner may retry a failed command. Preserve the actual exit
      // status even if the app quit between starting and stopping the hold.
      do {
        _ = try confirmed(["awake", "stop", "--id", id]) { $0["stopped"] as? Bool == true ? true : nil }
      } catch {
        report(Failure("cleanup_failed", "Could not confirm session cleanup. Check active sessions in Candela."))
      }
    }

    let (pid, interrupted) = try child.withLock { state in
      if state.interrupted == 0 { state.pid = try spawn(command, signals: signals, grouped: grouped) }
      return state
    }
    if interrupted != 0 { return 128 + interrupted }
    var status: Int32 = 0
    while waitpid(pid, &status, 0) < 0 {
      if errno == EINTR { continue }
      throw Failure("wait_failed", "Could not read the command’s exit status.")
    }
    child.withLock { $0.pid = 0 }
    let signal = status & 0x7f
    return signal == 0 ? (status >> 8) & 0xff : 128 + signal
  }

  private static func confirmed<T>(_ args: [String], extract: (Response) -> T?) throws -> T {
    func attempt() throws -> T {
      guard let value = extract(try Client.request(args)) else { throw Failure.invalidResponse }
      return value
    }
    do {
      return try attempt()
    } catch let failure as Failure where failure.status == 3 && failure.code != "unavailable" {
      return try attempt()
    }
  }

  private static func spawn(_ command: [String], signals: [Int32], grouped: Bool) throws -> pid_t {
    var attributes: posix_spawnattr_t?
    guard posix_spawnattr_init(&attributes) == 0 else { throw Failure("spawn_failed", "Could not prepare the command.") }
    defer { posix_spawnattr_destroy(&attributes) }
    var defaults = sigset_t()
    for number in signals { sigaddset(&defaults, number) }
    let flags = POSIX_SPAWN_SETSIGDEF | (grouped ? POSIX_SPAWN_SETPGROUP : 0)
    guard posix_spawnattr_setsigdefault(&attributes, &defaults) == 0,
          posix_spawnattr_setflags(&attributes, Int16(flags)) == 0 else {
      throw Failure("spawn_failed", "Could not configure signal forwarding.")
    }
    var argv = command.map { strdup($0) }
    defer { for pointer in argv { free(pointer) } }
    guard !argv.contains(nil) else { throw Failure("spawn_failed", "Could not prepare arguments.") }
    argv.append(nil)
    var pid = pid_t()
    let code = posix_spawnp(&pid, command[0], nil, &attributes, &argv, environ)
    guard code == 0 else {
      let reason = String(cString: strerror(code))
      throw Failure("spawn_failed", "Could not run command. \(reason).", status: code == ENOENT ? 127 : 126)
    }
    return pid
  }
}
