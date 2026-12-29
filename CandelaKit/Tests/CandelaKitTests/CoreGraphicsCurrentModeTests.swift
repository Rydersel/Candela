import Testing
@testable import CandelaKit

@Suite("CoreGraphics current mode reads")
struct CoreGraphicsCurrentModeTests {
  private func mode(
    id: Int32 = 178, width: Int = 1440, height: Int = 2560,
    pixelWidth: Int = 2880, pixelHeight: Int = 5120, hz: Double = 60,
    native: Bool = true, source: ModeProvenance = .coreGraphics
  ) -> DisplayMode {
    DisplayMode(ioModeID: id, logicalWidth: width, logicalHeight: height, pixelWidth: pixelWidth,
                pixelHeight: pixelHeight, refreshHz: hz, isNative: native, provenance: source)
  }

  @Test func onlyAnExactPublishedReadCanSkipEnumeration() {
    let live = mode()
    let hints = [
      live, mode(id: 181), mode(width: 1441), mode(height: 2561),
      mode(pixelWidth: 2881), mode(pixelHeight: 5121), mode(hz: 59.9),
      mode(native: false), mode(source: .coreGraphicsServices), mode(source: .synthesized),
    ]
    for hint in hints {
      var reads = 0
      var scans = 0
      func enumerate() -> [DisplayMode] {
        scans += 1
        return [live]
      }
      let current = CoreGraphicsDisplayConfigurator.resolveCurrent(
        read: { reads += 1; return live }, reusing: hint, in: enumerate())
      #expect(current == live)
      #expect(reads == 1)
      #expect(scans == (hint == live ? 0 : 1))
    }
  }

  @Test func cachedModeNeverReplacesAnUnreadableLiveMode() {
    let cached = mode()
    var scans = 0
    func enumerate() -> [DisplayMode] {
      scans += 1
      return [cached]
    }
    let current = CoreGraphicsDisplayConfigurator.resolveCurrent(
      read: { nil }, reusing: cached, in: enumerate())
    #expect(current == nil)
    #expect(scans == 0)
  }

  @Test("An unreadable current mode returns without enumerating modes")
  func unreadableCurrentSkipsEnumeration() {
    var reads = 0
    var enumerations = 0
    func enumerate() -> [DisplayMode] {
      enumerations += 1
      return []
    }

    let current = CoreGraphicsDisplayConfigurator.resolveCurrent(
      read: {
        reads += 1
        return nil
      },
      in: enumerate()
    )

    #expect(current == nil)
    #expect(reads == 1)
    #expect(enumerations == 0)
  }

  @Test("The captured live mode resolves to its surviving row", arguments: [178, 181])
  func capturedCurrentResolvesToSurvivor(currentID: Int32) {
    let survivor = DisplayMode(
      ioModeID: 178, logicalWidth: 1440, logicalHeight: 2560,
      pixelWidth: 2880, pixelHeight: 5120, refreshHz: 120, isNative: true
    )
    let duplicate = DisplayMode(
      ioModeID: 181, logicalWidth: 1440, logicalHeight: 2560,
      pixelWidth: 2880, pixelHeight: 5120, refreshHz: 120, isNative: false
    )
    var live = DisplayMode(
      ioModeID: currentID, logicalWidth: 1440, logicalHeight: 2560,
      pixelWidth: 2880, pixelHeight: 5120, refreshHz: 120, isNative: false
    )
    var events: [String] = []
    func enumerate() -> [DisplayMode] {
      events.append("enumerate")
      // A display can change while enumeration is in progress. Resolution must
      // use the reading already captured, without a second live read.
      live = DisplayMode(
        ioModeID: 999, logicalWidth: 800, logicalHeight: 600,
        pixelWidth: 800, pixelHeight: 600, refreshHz: 60, isNative: false
      )
      return DisplayModeList.deduplicated([survivor, duplicate])
    }

    let current = CoreGraphicsDisplayConfigurator.resolveCurrent(
      read: {
        events.append("read")
        return live
      },
      reusing: survivor,
      in: enumerate()
    )

    #expect(events == ["read", "enumerate"])
    #expect(current?.ioModeID == 178)
    #expect(current?.isNative == true)
  }
}
