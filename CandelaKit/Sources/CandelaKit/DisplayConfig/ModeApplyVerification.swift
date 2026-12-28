import Foundation

/// The published mode path's post-commit verdict. `CGCompleteDisplayConfiguration`
/// has been measured returning `.success` over a request it did not honour, so
/// the mode read back decides, not the return code. Pure, so it tests without a
/// display. It checks the desktop framebuffer; `ScanoutVerification` separately
/// checks the controller timing when that reading is available.
enum ModeApplyVerification {
  enum Verdict: Equatable {
    case honoured
    case unhonoured
  }

  /// Different handles normally represent the same geometry. Once we have
  /// identified a fixed/variable pair, its two members are observably distinct.
  /// A position alone can never authorize a different geometry.
  static func verdict(
    requested: DisplayMode, achieved: DisplayMode?, selection: PublishedModeSelection? = nil
  ) -> Verdict {
    guard let achieved, achieved.matchesGeometry(of: requested) else { return .unhonoured }
    if let selection, selection.variable != nil, selection.id != achieved.ioModeID {
      return .unhonoured
    }
    return .honoured
  }
}
