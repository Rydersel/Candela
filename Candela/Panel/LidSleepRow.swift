import SwiftUI

struct LidSleepRow: View {
  let controller: LidSleepController
  let setIncluded: @MainActor @Sendable (Bool) -> Void

  var body: some View {
    let includesLid = controller.isOn
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 8) {
        Text("Keep awake with lid closed")
          .accessibilityHidden(true)
        Spacer(minLength: 0)
        // Passing the isolated setter directly crashes Swift 6.3 during code generation.
        Toggle("", isOn: Binding(get: { includesLid }, set: { setIncluded($0) }))
          .labelsHidden()
          .toggleStyle(.switch)
          .controlSize(.mini)
          // The native switch snapshots its binding when SwiftUI creates it.
          .id(includesLid)
          .accessibilityLabel("Keep awake with lid closed")
          .disabled(controller.isBusy)
      }
      if controller.needsApproval {
        Button("Allow in System Settings…") {
          setIncluded(true)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .help("Allow Candela to restore sleep automatically.")
      }
      if let error = controller.errorMessage {
        Text(verbatim: error)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .font(.system(size: 11))
  }
}
