import Darwin
import Foundation

typealias Response = [String: Any]

struct Failure: Error {
  let code: String
  let message: String
  let status: Int32
  var details: Data?

  init(_ code: String, _ message: String, status: Int32 = 1) {
    self.code = code
    self.message = message
    self.status = status
  }

  static let unavailable = Failure(
    "unavailable", "Open Candela and enable automation in Settings, then try again.", status: 3)
  static let interrupted = Failure(
    "interrupted", "Lost contact with Candela. Check the current state before retrying.", status: 3)
  static let invalidResponse = Failure(
    "invalid_response", "Unexpected response. Check that Candela and its CLI are up to date.", status: 3)
}

enum Client {
  static func request(_ arguments: [String], path: String = AutomationEndpoint.path) throws -> Response {
    var request = try JSONEncoder().encode(arguments)
    request.append(0x0A)
    guard request.count <= 8192 else {
      throw Failure("usage", "Keep the command under 8 KB.", status: 2)
    }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let capacity = MemoryLayout.size(ofValue: address.sun_path)
    guard !path.isEmpty, path.utf8.count < capacity else { throw Failure.unavailable }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }

    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw Failure.unavailable }
    defer { close(fd) }
    var timeout = timeval(tv_sec: 30, tv_usec: 0)
    var enabled: Int32 = 1
    let size = socklen_t(MemoryLayout<timeval>.size)
    guard setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, size) == 0,
          setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, size) == 0,
          setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0
    else { throw Failure.unavailable }

    let length = socklen_t(address.sun_len)
    let connected = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, length) }
    }
    var user: uid_t = 0
    var group: gid_t = 0
    guard connected == 0, getpeereid(fd, &user, &group) == 0, user == geteuid() else {
      throw Failure.unavailable
    }

    try request.withUnsafeBytes { bytes in
      var offset = 0
      while offset < bytes.count {
        let n = send(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset, 0)
        if n < 0 && errno == EINTR { continue }
        guard n > 0 else { throw Failure.interrupted }
        offset += n
      }
    }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 8192)
    while data.count < 4 * 1024 * 1024 {
      let n = recv(fd, &buffer, buffer.count, 0)
      if n < 0 && errno == EINTR { continue }
      guard n > 0 else { throw Failure.interrupted }
      let line = buffer.prefix(n).prefix { $0 != 0x0A }
      data.append(contentsOf: line)
      if line.count < n { return try decode(data) }
    }
    throw Failure.invalidResponse
  }

  private static func decode(_ data: Data) throws -> Response {
    guard let reply = try? JSONSerialization.jsonObject(with: data) as? Response,
          let ok = reply["ok"] as? NSNumber, CFGetTypeID(ok) == CFBooleanGetTypeID() else {
      throw Failure.invalidResponse
    }
    if ok.boolValue { return reply }
    guard let error = reply["error"] as? Response, let code = error["code"] as? String,
          let message = error["message"] as? String else { throw Failure.invalidResponse }
    let usage = ["usage", "invalid_argument", "invalid_arguments"].contains(code)
    var failure = Failure(code, message, status: usage ? 2 : 1)
    if reply["displays"] != nil { failure.details = data }
    throw failure
  }
}
