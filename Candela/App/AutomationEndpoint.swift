import Darwin
import Foundation

enum AutomationEndpoint {
  // A shell or task runner can override TMPDIR independently of the app.
  static var path: String {
    var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
    let count = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
    guard count > 1, count <= buffer.count else { return "" }
    let directory = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    return URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent("candela.sock").path
  }
}
