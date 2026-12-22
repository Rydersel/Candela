import AppKit
import CoreGraphics

/// A fresh reading for both picture shortcuts and OLED Care. Only the latter
/// holds its last reading on a miss. Shortcuts fall back to the pointer.
@MainActor
enum FocusedDisplay {
  static func frontmostWindowDisplayID() -> CGDirectDisplayID? {
    guard let frontmost = NSWorkspace.shared.frontmostApplication,
          let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
          )
    else { return nil }
    return resolve(windows: windows as NSArray, pid: frontmost.processIdentifier, displayAt: display)
  }

  static func resolve(windows: NSArray, pid: pid_t,
                      displayAt: (CGPoint) -> CGDirectDisplayID?) -> CGDirectDisplayID? {
    // WindowServer orders front to back. Inspect entries as needed instead of
    // bridging the entire desktop to Swift dictionaries on every focus tick.
    for case let info as NSDictionary in windows {
      guard info[kCGWindowOwnerPID] as? pid_t == pid,
            info[kCGWindowLayer] as? Int == 0,
            let raw = info[kCGWindowBounds] as? NSDictionary,
            let bounds = CGRect(dictionaryRepresentation: raw as CFDictionary),
            !bounds.isEmpty else { continue }
      // Both APIs use global coordinates with the origin at the top left.
      if let id = displayAt(CGPoint(x: bounds.midX, y: bounds.midY)) { return id }
    }
    return nil
  }

  private static func display(at center: CGPoint) -> CGDirectDisplayID? {
    var id: CGDirectDisplayID = 0
    var count: UInt32 = 0
    guard CGGetDisplaysWithPoint(center, 1, &id, &count) == .success, count > 0 else { return nil }
    return id
  }
}
