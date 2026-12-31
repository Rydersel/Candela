import CandelaKit
import SwiftUI

/// Handle resolution recovery and virtual display enumeration before the
/// single-instance check. Only the primary app builds an AppModel, starts
/// the updater or touches gamma.
@main
enum CandelaMain {
  @MainActor static func main() {
    if ModePreviewProtection.isRecoveryProcess {
      // Keep CoreGraphics current even if the previewing process stalls.
      // No app model, updater, single-instance alert or DDC writer here.
      let app = NSApplication.shared
      app.setActivationPolicy(.prohibited)
      DispatchQueue.global(qos: .userInitiated).async { ModePreviewProtection.runRecoveryProcess() }
      app.run()
      exit(2)
    }
    VirtualDisplayHost.handleEngageHelperInvocation()
    SingleInstanceGuard.terminateIfAlreadyRunning()
    CandelaApp.main()
  }
}

struct CandelaApp: App {
  // A real NSMenu rather than SwiftUI: an auto-hidden menu bar stays visible
  // while the panel is open. Full rationale in StatusItemController.
  @NSApplicationDelegateAdaptor(StatusItemController.self) private var statusItemController

  var body: some Scene {
    Settings {
      SettingsRootView()
        .environment(statusItemController.model)
        .environment(statusItemController.settingsActions)
        .environment(statusItemController.updaterModel)
        .environment(statusItemController.updaterModel.reminder)
    }
    // A `Settings` scene sizes to its content and refuses to resize by default,
    // which pinned the window to whichever pane it opened on (a hard 900x512,
    // immovable). `.contentMinSize` lets the user grow it; the root view's
    // `minWidth`/`minHeight` still hold the floor.
    .windowResizability(.contentMinSize)

    // Display Health is deliberately NOT a scene. Adding a WindowGroup
    // for it changed plain launch behavior on this LSUIElement app: the settings
    // window opened where a control build opened nothing [MEASURED 2026-08-17],
    // and the suppressing API does not exist at the macOS 14 floor.
    // `DisplayHealthWindowPresenter` makes those windows on demand instead.
  }
}
