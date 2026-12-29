import CandelaKit
import SwiftUI

/// The one sentence every claimant says when the gate refuses it,
/// written once so the features cannot spell one statement several ways.
///
/// Names the feature holding the gate rather than saying "busy": "finish that
/// first" is actionable. HDR, profiles and a settings reset run to the end on their own,
/// with nothing for the person to finish, so these say to wait.
///
/// Deliberately silent about WHY the holder still holds it. The gate is taken
/// for the reconfiguration itself as well as for an unanswered preview (a mirror
/// break holds it with nothing outstanding), so a sentence promising a question
/// waiting somewhere would be false for part of the window it is shown in.
enum ReconfigurationCopy {
  /// No `default:` arm: a new claimant is a compile error here rather than a
  /// generic sentence.
  static func blocked(by claimant: ReconfigurationClaimant) -> LocalizedStringKey {
    switch claimant {
    case .displayModes: "Candela is already changing a display's resolution. Finish that first."
    case .mirroring: "Candela is already changing mirroring. Finish that first."
    case .rotation: "Candela is already rotating a display. Finish that first."
    case .profiles: "Candela is applying a display profile. Wait for it to finish."
    case .settingsReset: "Candela is already resetting settings. Wait for it to finish."
    case .checkup: "Candela is already running a display checkup. Finish that first."
    case .hdr: "Candela is already switching HDR. Wait for it to finish."
    case .arrangement: "Candela is already changing the display arrangement. Finish that first."
    }
  }
}
