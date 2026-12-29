import Darwin
import Foundation

/// One bounded, newline-delimited JSON request per connection. Only the command
/// handler runs on the main actor. A slow peer can't stall the menu or the timers.
final class AutomationServer {
  typealias Handler = @MainActor @Sendable (Data, @escaping @MainActor @Sendable () -> Bool) async -> Data
  private let listener: DispatchSourceRead

  // A helper callback may retain the check. Retire it before the descriptor
  // can be closed and recycled for another client.
  @MainActor private final class Connection {
    var descriptor: Int32?
    init(_ descriptor: Int32) { self.descriptor = descriptor }

    func isConnected() -> Bool {
      guard let descriptor else { return false }
      var byte: UInt8 = 0
      return recv(descriptor, &byte, 1, MSG_PEEK | MSG_DONTWAIT) == -1 && errno == EAGAIN
    }
  }

  init(path: String = AutomationEndpoint.path, handle: @escaping Handler) throws {
    var address = sockaddr_un()
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(size)
    guard !path.isEmpty, path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else {
      throw POSIXError(.ENAMETOOLONG)
    }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw POSIXError(.EMFILE) }
    var ready = false
    defer { if !ready { close(fd) } }
    try withUnsafePointer(to: &address) { pointer in
      try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { addr in
        if bind(fd, addr, size) != 0 {
          // Only reclaim our own stale socket after a refused connection.
          var info = stat()
          guard errno == EADDRINUSE, lstat(path, &info) == 0, info.st_uid == geteuid(),
                info.st_mode & S_IFMT == S_IFSOCK else { throw POSIXError(.EADDRINUSE) }
          let probe = socket(AF_UNIX, SOCK_STREAM, 0)
          guard probe >= 0 else { throw POSIXError(.EMFILE) }
          defer { close(probe) }
          guard connect(probe, addr, size) != 0, errno == ECONNREFUSED,
                unlink(path) == 0, bind(fd, addr, size) == 0 else { throw POSIXError(.EADDRINUSE) }
        }
      }
    }
    guard chmod(path, 0o600) == 0, listen(fd, 16) == 0,
          fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw POSIXError(.EACCES) }
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    let queue = DispatchQueue(label: "Candela.automation")
    listener = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
    let slots = DispatchSemaphore(value: 16)
    listener.setCancelHandler {
      unlink(path)
      close(fd)
    }
    listener.setEventHandler {
      let client = accept(fd, nil, nil)
      guard client >= 0 else { return }
      var uid: uid_t = 0
      var gid: gid_t = 0
      guard getpeereid(client, &uid, &gid) == 0, uid == geteuid(),
            fcntl(client, F_SETFL, 0) == 0, fcntl(client, F_SETFD, FD_CLOEXEC) == 0,
            slots.wait(timeout: .now()) == .success else { close(client); return }
      DispatchQueue.global().async {
        guard let request = Self.readRequest(client) else {
          close(client)
          slots.signal()
          return
        }
        let received = ContinuousClock.now
        Task { @MainActor in
          // Never begin a queued command after the caller has given up.
          // Leave room for the helper reply inside the CLI’s 30 s timeout.
          let connection = Connection(client)
          guard received.duration(to: .now) < .seconds(15), connection.isConnected() else {
            close(client)
            slots.signal()
            return
          }
          let response = await handle(request) { connection.isConnected() }
          connection.descriptor = nil
          DispatchQueue.global().async {
            Self.write(response, to: client)
            close(client)
            slots.signal()
          }
        }
      }
    }
    ready = true
    listener.resume()
  }

  deinit { listener.cancel() }

  private static func readRequest(_ fd: Int32) -> Data? {
    var timeout = timeval(tv_sec: 3, tv_usec: 0)
    let length = socklen_t(MemoryLayout.size(ofValue: timeout))
    var yes: Int32 = 1
    guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4) == 0,
          setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, length) == 0,
          setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, length) == 0 else { return nil }
    var data = Data()
    let deadline = DispatchTime.now() + .seconds(3)
    var chunk = [UInt8](repeating: 0, count: 1024)
    while data.count < 8192 && DispatchTime.now() < deadline {
      let count = recv(fd, &chunk, chunk.count, 0)
      guard count > 0 else { return nil }
      if let end = chunk[..<count].firstIndex(of: 10) {
        data.append(contentsOf: chunk[..<end])
        return data
      }
      data.append(contentsOf: chunk[..<count])
    }
    return nil
  }

  private static func write(_ response: Data, to fd: Int32) {
    (response + Data([10])).withUnsafeBytes { bytes in
      var offset = 0
      while offset < bytes.count {
        let count = send(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset, 0)
        guard count > 0 else { break }
        offset += count
      }
    }
  }
}
