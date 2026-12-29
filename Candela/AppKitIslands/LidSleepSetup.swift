import AppKit

@MainActor
enum LidSleepSetup {
  static func confirm() async -> Bool {
    await present(makeAlert(startsHold: true, updating: false)) == .alertFirstButtonReturn
  }

  static func confirmAutomation(updating: Bool) async -> Bool {
    // A modal loop entered on the main dispatch queue also blocks incoming
    // job completions. Keep the settings window modal only to its own sheet.
    guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return false }
    let alert = makeAlert(startsHold: false, updating: updating)
    return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
  }

  static func makeAlert(startsHold: Bool, updating: Bool) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = updating ? "Update the Keep Awake helper?" : "Keep your Mac awake with the lid closed?"
    let purpose = updating
      ? "The current helper only knows about timers. Updating it lets Candela restore normal sleep as soon as your job finishes, even with the lid closed."
      : "Closing the lid normally puts your Mac to sleep. Candela needs a background helper to change this setting temporarily and restore it when the timer ends, even if you quit Candela."
    let next = startsHold
      ? "After approval, Keep Awake turns on. You can stop it from the menu bar."
      : "Setup won’t start a timer. You can turn off access in Automation."
    alert.informativeText = """
      \(purpose)

      If asked, allow Candela to run in the background in System Settings. macOS may ask for an administrator password.

      \(next)
      """
    alert.addButton(withTitle: updating ? "Update Helper" : "Set Up Helper")
    alert.addButton(withTitle: "Not Now").keyEquivalent = "\u{1b}"
    return alert
  }

  private static func present(_ alert: NSAlert) async -> NSApplication.ModalResponse {
    PanelMenu.endTracking()
    return await withCheckedContinuation { continuation in
      // Menu commands have no parent window. Present after tracking ends,
      // outside the dispatch queue, so the modal run loop can still drain it.
      RunLoop.main.perform(inModes: [.default]) {
        MainActor.assumeIsolated {
          NSApp.activate()
          continuation.resume(returning: alert.runModal())
        }
      }
    }
  }
}
