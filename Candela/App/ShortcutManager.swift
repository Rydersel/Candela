import AppKit
import CandelaKit
import Foundation
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
  static let brightnessUp = Self("brightnessUp")
  static let brightnessDown = Self("brightnessDown")
  static let contrastUp = Self("contrastUp")
  static let contrastDown = Self("contrastDown")
  static let volumeUp = Self("volumeUp")
  static let volumeDown = Self("volumeDown")
  static let mute = Self("mute")
  static let toggleHDR = Self("toggleHDR")
}

/// Custom-shortcut dispatch (fork KeyboardShortcutsManager): handlers are
/// registered once and guard on the CURRENT mode at fire time.
///
/// These are Carbon hotkeys, not the CGEvent tap: they work without the
/// Accessibility grant, which is why `KeyModePolicy.requiresAccessibility`
/// ignores the custom modes.
///
/// **DIVERGENCE from the fork.** The fork keeps every hotkey REGISTERED
/// regardless of mode and guards only at fire time. A Carbon registration is
/// exclusive and system-wide, so an assigned shortcut whose mode is off still
/// swallows its combination in every other app while doing nothing here, an
/// invisible dead zone with no control that explains it. `syncRegistration()`
/// makes registration follow the mode. The fire-time guards stay as a backstop:
/// a `defaults write` to a mode pref bypasses the pane and this sync.
@MainActor
final class ShortcutManager {
  private let model: AppModel
  private let executor: KeyActionExecutor

  private var prefs: DisplayPrefs { DisplayPrefs(persistenceKey: "app") }

  init(model: AppModel, executor: KeyActionExecutor) {
    self.model = model
    self.executor = executor

    KeyboardShortcuts.onKeyDown(for: .brightnessUp) { [weak self] in self?.brightness(isUp: true) }
    KeyboardShortcuts.onKeyDown(for: .brightnessDown) { [weak self] in self?.brightness(isUp: false) }
    KeyboardShortcuts.onKeyDown(for: .contrastUp) { [weak self] in self?.contrast(isUp: true) }
    KeyboardShortcuts.onKeyDown(for: .contrastDown) { [weak self] in self?.contrast(isUp: false) }
    KeyboardShortcuts.onKeyDown(for: .volumeUp) { [weak self] in self?.volume(isUp: true) }
    KeyboardShortcuts.onKeyDown(for: .volumeDown) { [weak self] in self?.volume(isUp: false) }
    KeyboardShortcuts.onKeyUp(for: .volumeUp) { [weak self] in self?.volumeKeyUp() }
    KeyboardShortcuts.onKeyUp(for: .volumeDown) { [weak self] in self?.volumeKeyUp() }
    // Fork parity: mute has key-down only.
    KeyboardShortcuts.onKeyDown(for: .mute) { [weak self] in self?.mute() }

    KeyboardShortcuts.onKeyUp(for: .toggleHDR) { [weak self] in self?.toggleHDR() }

    // Registration must match the persisted modes from the first launch
    // onward, not only after the pane is visited.
    Self.syncRegistration()
    model.profiles.shortcuts.restore(in: model)
  }

  /// Shortcut names whose registration follows `keyboardBrightness`.
  private static let brightnessNames: [KeyboardShortcuts.Name] = [
    .brightnessUp, .brightnessDown, .contrastUp, .contrastDown,
  ]

  /// …and `keyboardVolume`.
  private static let volumeNames: [KeyboardShortcuts.Name] = [.volumeUp, .volumeDown, .mute]

  /// Registers each family's hotkeys when its mode fires custom shortcuts and
  /// unregisters them otherwise, so a combination assigned under a mode that is
  /// now off goes back to the rest of the system.
  ///
  /// Static because the Keyboard pane, the only other caller, holds no reference
  /// to the instance, and there is nothing instance-scoped to do: the
  /// `KeyboardShortcuts` registry is global and the modes come from prefs.
  ///
  /// Safe against the recorder: `Recorder` suspends dispatch with
  /// `KeyboardShortcuts.isPaused` while recording, never `enable`/`disable`, so
  /// it cannot silently re-register a disabled name.
  static func syncRegistration() {
    let prefs = DisplayPrefs(persistenceKey: "app")
    setRegistered(KeyModePolicy.firesCustomShortcuts(prefs.keyboardBrightness), brightnessNames)
    setRegistered(KeyModePolicy.firesCustomShortcuts(prefs.keyboardVolume), volumeNames)
  }

  /// Remove assignments through the library before wiping defaults. It needs
  /// the stored chords to unregister their live Carbon hotkeys.
  static func clearAssignmentsForReset() {
    KeyboardShortcuts.resetAll()
  }

  private static func setRegistered(_ registered: Bool, _ names: [KeyboardShortcuts.Name]) {
    if registered {
      KeyboardShortcuts.enable(names)
    } else {
      KeyboardShortcuts.disable(names)
    }
  }

  private func toggleHDR() {
    let point = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }
    let screenID = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    // A mirroring panel has no screen of its own, so the pointer finds the
    // surface it shows (a synthesized size's virtual master, for one).
    let target = HDRShortcutAction.pointerTarget(
      underScreen: screenID, among: model.displays.map(\.id),
      ownedSurfaces: model.virtualDisplays.ownedDisplayIDs, mirrorsDisplay: CGDisplayMirrorsDisplay)
    // Resolved at the press, so a replug before the task runs cannot redirect it.
    let state: AppModel.DisplayState? = if case let .display(id) = target {
      model.displays.first(where: { $0.id == id })
    } else {
      nil
    }
    PanelMenu.endTracking()
    Task { @MainActor [weak self] in
      guard let self else { return }
      let result: HDRShortcutAction.Outcome
      if let state {
        result = await model.hdrAction.toggle(state)
      } else {
        result = await model.hdrAction.toggle(at: target)
      }
      // The pointer's screen: a mirroring panel has none of its own to show it on.
      model.hdrFeedback.show(result.message, on: screen)
    }
  }

  private func brightness(isUp: Bool) {
    guard KeyModePolicy.firesCustomShortcuts(prefs.keyboardBrightness) else { return }
    // Fork KeyboardShortcutsManager passes useFineScale straight through as
    // isSmallIncrement (no modifier inversion on the shortcut path).
    executor.execute(
      .stepBrightness(isUp: isUp, isFine: prefs.useFineScaleBrightness, scope: .affected),
      isFresh: true
    )
  }

  private func contrast(isUp: Bool) {
    guard KeyModePolicy.firesCustomShortcuts(prefs.keyboardBrightness) else { return }
    executor.execute(.stepContrast(isUp: isUp, isFine: prefs.useFineScaleBrightness), isFresh: true)
  }

  private func volume(isUp: Bool) {
    guard KeyModePolicy.firesCustomShortcuts(prefs.keyboardVolume) else { return }
    executor.execute(.stepVolume(isUp: isUp, isFine: prefs.useFineScaleVolume), isFresh: true)
  }

  private func volumeKeyUp() {
    guard KeyModePolicy.firesCustomShortcuts(prefs.keyboardVolume) else { return }
    executor.execute(.volumeKeyUp, isFresh: true)
  }

  private func mute() {
    guard KeyModePolicy.firesCustomShortcuts(prefs.keyboardVolume) else { return }
    executor.execute(.toggleMute, isFresh: true)
  }
}
