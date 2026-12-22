import CoreGraphics
import Foundation
import Testing

@Suite("Active window targeting") @MainActor
struct FocusedDisplayTests {
  private func window(_ x: CGFloat, pid: pid_t = 17, layer: Int = 0, width: CGFloat = 100) -> [String: Any] {
    [
      kCGWindowOwnerPID as String: pid,
      kCGWindowLayer as String: layer,
      kCGWindowBounds as String: CGRect(x: x, y: 10, width: width, height: 80).dictionaryRepresentation,
    ]
  }

  @Test func aFloatingPanelOnAnotherScreenDoesNotRedirectBrightness() {
    let windows = [
      window(0, pid: 20), window(10, layer: 3), window(25, width: 0),
      window(-200), window(50),
    ]
    let id = FocusedDisplay.resolve(windows: windows as NSArray, pid: 17) { point in
      point == CGPoint(x: -150, y: 50) ? 2 : 1
    }
    #expect(id == 2)
  }

  @Test func noDocumentWindowLeavesThePointerFallbackAvailable() {
    let windows = [window(20, layer: 25), window(10, pid: 42)]
    #expect(FocusedDisplay.resolve(windows: windows as NSArray, pid: 17) { _ in 1 } == nil)
  }

  @Test func anOffscreenWindowDoesNotHideTheNextVisibleWindow() {
    let windows = [window(-400), window(0), window(500)]
    let id = FocusedDisplay.resolve(windows: windows as NSArray, pid: 17) { point in
      point.x < 0 ? nil : point.x < 300 ? 1 : 2
    }
    #expect(id == 1)
  }
}
