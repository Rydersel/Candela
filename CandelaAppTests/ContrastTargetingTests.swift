import CandelaKit
import CoreGraphics
import Foundation
import Testing

@Suite("Contrast key targeting") @MainActor
struct ContrastTargetingTests {
  @Test func followsBrightnessTargetChangesBetweenPresses() async throws {
    let leftKey = UUID().uuidString
    let rightKey = UUID().uuidString
    defer {
      for key in [leftKey, rightKey] {
        UserDefaults.standard.removeObject(forKey: "contrast.\(key)")
        UserDefaults.standard.removeObject(forKey: "isDisabled.\(key)")
        UserDefaults.standard.removeObject(forKey: "forceSw.\(key)")
      }
    }
    let model = TestFixtures.appModel(discovery: ScriptedDiscovery([
      (id: 91, key: leftKey, name: "Left"), (id: 92, key: rightKey, name: "Right"),
    ]))
    await model.refresh()
    let left = try #require(model.displays.first { $0.id == 91 }?.contrast)
    let right = try #require(model.displays.first { $0.id == 92 }?.contrast)
    let prefs = TestFixtures.prefs(persistenceKey: "app")
    let focus = Focus()
    let executor = KeyActionExecutor(
      model: model, hud: nil, appPrefs: prefs, focusedDisplay: { focus.id }, pointerDisplay: { 92 }
    )
    func step(_ mode: MultiKeyboardBrightness) {
      prefs.multiKeyboardBrightness = mode
      left.setValue(0.5)
      right.setValue(0.5)
      executor.execute(.stepContrast(isUp: true, isFine: false))
    }

    step(.mouse)
    #expect(left.value == 0.5)
    #expect(right.value > 0.5)

    step(.focusInsteadOfMouse)
    #expect(left.value > 0.5)
    #expect(right.value == 0.5)

    step(.allScreens)
    #expect(left.value > 0.5)
    #expect(right.value > 0.5)

    focus.id = nil
    step(.focusInsteadOfMouse)
    #expect(left.value == 0.5)
    #expect(right.value > 0.5)
    focus.id = 91

    // A resolved but disabled target must not redirect the step elsewhere.
    let leftPrefs = DisplayPrefs(persistenceKey: leftKey)
    leftPrefs.isDisabled = true
    step(.focusInsteadOfMouse)
    #expect(left.value == 0.5)
    #expect(right.value == 0.5)

    step(.allScreens)
    #expect(left.value == 0.5)
    #expect(right.value > 0.5)

    leftPrefs.isDisabled = false
    leftPrefs.forceSoftware = true
    step(.focusInsteadOfMouse)
    #expect(left.value == 0.5)
    #expect(right.value == 0.5)
  }

  @MainActor private final class Focus {
    var id: CGDirectDisplayID? = 91
  }
}
