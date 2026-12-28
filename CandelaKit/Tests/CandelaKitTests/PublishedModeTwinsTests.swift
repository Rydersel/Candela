import Testing
@testable import CandelaKit

@Suite("Published display mode twins")
struct PublishedModeTwinsTests {
  private func mode(
    _ id: Int32, width: Int = 3008, height: Int = 1692,
    pixelWidth: Int = 6016, pixelHeight: Int = 3384, hz: Double = 240,
    native: Bool = false, source: ModeProvenance = .coreGraphics
  ) -> DisplayMode {
    DisplayMode(ioModeID: id, logicalWidth: width, logicalHeight: height,
                pixelWidth: pixelWidth, pixelHeight: pixelHeight, refreshHz: hz,
                isNative: native, provenance: source)
  }

  private func observe(
    _ twins: PublishedModeTwins, active: DisplayMode?, generation: UInt64? = nil,
    published: [DisplayMode]? = nil, connection: String? = "panel-A:port1"
  ) {
    let published = published ?? [mode(11), mode(14)]
    let canonical = DisplayModeList.deduplicated(published)
    let row = active.flatMap { DisplayModeList.resolve($0, in: canonical) }
    twins.observe(displayID: 1, generation: generation ?? twins.generation,
                  active: active, row: row, published: published, connection: { connection })
  }

  private func preferred(
    _ twins: PublishedModeTwins, displayID: UInt32 = 1, connection: String? = "panel-A:port1",
    resolved: DisplayMode? = nil, published: [DisplayMode]? = nil,
    scope: DisplayConfigScope = .preview, current: DisplayMode? = nil
  ) -> DisplayMode? {
    twins.preferred(displayID: displayID, requested: mode(11), resolved: resolved ?? mode(11),
                    scope: scope, connection: { connection },
                    lookup: { id in (published ?? [mode(11), mode(14)]).first { $0.ioModeID == id } },
                    current: { current })
  }

  @Test func fractionalRefreshUsesTheSamePrecisionAsThePublishedMode() {
    #expect(DisplayRefreshReader.refreshHz(15_728_640) == 240)
    #expect(DisplayRefreshReader.refreshHz(7_856_456) == 119.9)
    #expect(DisplayRefreshReader.refreshHz(3_928_228) == 59.9)
    #expect(DisplayRefreshReader.refreshHz(15_712_911) == 239.8)
  }

  @Test func numericRefreshFrom60HzChoosesFixedRegardlessOfIDOrder() {
    for fixed: Int32 in [193, 195] {
      let choice = PublishedModeTwins.refreshChoice(
        requested: mode(193), published: [mode(193), mode(195)], active: mode(138, hz: 60),
        scope: .preview, isVariable: { $0.ioModeID != fixed })
      #expect(choice == mode(fixed))
    }
  }

  @Test func changingSizeAtTheSameRatePreservesVariableRefreshAndKeepUsesTheLiveHandle() {
    let pair = [mode(178), mode(181)]
    let active = mode(134, width: 1920, height: 1080, pixelWidth: 3840, pixelHeight: 2160)
    let selected = PublishedModeTwins.refreshChoice(
      requested: mode(178), published: pair, active: active, scope: .preview,
      isVariable: { [134, 181].contains($0.ioModeID) })
    #expect(selected == mode(181))
    for live in pair {
      let kept = PublishedModeTwins.refreshChoice(
        requested: mode(178), published: pair, active: live, scope: .session,
        isVariable: { _ in Issue.record("Keep already knows the active handle"); return nil })
      #expect(kept == live)
    }
  }

  @Test func keepResolvesThePreviewedKindEvenAfterAnExternalModeChange() {
    let pair = [mode(193), mode(195)]
    for variable in [false, true] {
      for live in [mode(138, hz: 60), mode(193), mode(195)] {
        for fixed: Int32 in [193, 195] {
          let selected = PublishedModeTwins.refreshChoice(
            requested: mode(193), published: pair, active: live, scope: .session,
            matchingVariableRefresh: variable, isVariable: { $0.ioModeID != fixed })
          #expect(selected == pair.first { ($0.ioModeID != fixed) == variable })
        }
      }
      for ambiguous: Bool? in [true, false, nil] {
        #expect(PublishedModeTwins.refreshChoice(
          requested: mode(193), published: pair, active: mode(193), scope: .session,
          matchingVariableRefresh: variable, isVariable: { _ in ambiguous }) == nil)
      }
    }
  }

  @Test func onlyKnownRefreshPairsRequireTheSubmittedHandleAtReadback() {
    let selected = PublishedModeSelection(id: 195, count: 2, variable: false)
    #expect(ModeApplyVerification.verdict(requested: mode(193), achieved: mode(195), selection: selected) == .honoured)
    #expect(ModeApplyVerification.verdict(requested: mode(193), achieved: mode(193), selection: selected) == .unhonoured)
    #expect(ModeApplyVerification.verdict(requested: mode(193), achieved: mode(195, hz: 60), selection: selected) == .unhonoured)
    #expect(ModeApplyVerification.verdict(requested: mode(193), achieved: mode(193),
      selection: .init(id: 195, count: 2, variable: nil)) == .honoured)
  }

  @Test func ambiguousOrUnrelatedModesCannotAuthorizeASubstitution() {
    let pair = [mode(193), mode(195)]
    for other in [mode(195, hz: 239.9), mode(195, pixelWidth: 3840), mode(195, native: true),
                  mode(195, source: .coreGraphicsServices)] {
      let selection = PublishedModeTwins.refreshChoice(
        requested: mode(193), published: [mode(193), other], active: mode(138, hz: 60),
        scope: .preview, isVariable: { _ in Issue.record("No exact pair"); return nil })
      #expect(selection == nil)
    }
    for flag: Bool? in [true, false, nil] {
      #expect(PublishedModeTwins.refreshChoice(
        requested: mode(193), published: pair, active: mode(138, hz: 60), scope: .preview,
        isVariable: { _ in flag }) == nil)
    }
    for scope in [DisplayConfigScope.session, .permanent] {
      #expect(PublishedModeTwins.refreshChoice(
        requested: mode(193), published: pair, active: mode(138, hz: 60), scope: scope,
        isVariable: { $0.ioModeID == 193 }) == nil)
    }
  }

  @Test func observingTheLiveTwinPreservesThePickerAndKeepsOnlyWhatWasShown() {
    let twins = PublishedModeTwins()
    observe(twins, active: mode(14))
    #expect(preferred(twins) == nil)
    twins.start()
    #expect(preferred(twins) == nil)
    observe(twins, active: mode(14))
    // A mode switch away leaves the working handle available on return.
    observe(twins, active: mode(15, hz: 60), published: [mode(15, hz: 60)])
    #expect(preferred(twins) == mode(14))
    #expect(preferred(twins, scope: .session, current: mode(14)) == mode(14))
    #expect(preferred(twins, scope: .session, current: mode(11)) == nil)
    #expect(preferred(twins, scope: .session) == nil)
    #expect(preferred(twins, scope: .permanent, current: mode(14)) == nil)
    observe(twins, active: mode(11))
    #expect(preferred(twins) == nil)
  }

  @Test func onlyPublishedDesktopUsableTwinsCanBeRemembered() {
    let twins = PublishedModeTwins()
    twins.start()
    observe(twins, active: mode(14), published: [mode(11)])
    #expect(preferred(twins) == nil)
    observe(twins, active: mode(14), connection: nil)
    #expect(preferred(twins) == nil)
    for source in [ModeProvenance.coreGraphicsServices, .synthesized] {
      let other = mode(14, source: source)
      observe(twins, active: other, published: [mode(11), other])
      #expect(preferred(twins) == nil)
    }
  }

  @Test func bothHandlesMustStillMatchTheFullPublishedDescriptor() {
    let twins = PublishedModeTwins()
    twins.start()
    observe(twins, active: mode(14))
    #expect(preferred(twins, resolved: mode(11, hz: 239.9)) == nil)
    #expect(preferred(twins, resolved: mode(12)) == nil)
    #expect(preferred(twins, published: [mode(11)]) == nil)
    for changed in [
      mode(14, width: 1920), mode(14, height: 1080),
      mode(14, pixelWidth: 3840), mode(14, pixelHeight: 2160),
      mode(14, hz: 239.9), mode(14, native: true), mode(14, source: .coreGraphicsServices),
    ] {
      #expect(preferred(twins, published: [mode(11), changed]) == nil)
    }
  }

  @Test func neitherAReplugNorAnInFlightReadCanResurrectAPreference() {
    let twins = PublishedModeTwins()
    twins.start()
    let before = twins.generation
    observe(twins, active: mode(14))
    #expect(preferred(twins, displayID: 2) == nil)
    #expect(preferred(twins, connection: "panel-B:port1") == nil)
    #expect(preferred(twins, connection: "panel-A:port2") == nil)
    #expect(preferred(twins, connection: nil) == nil)
    let callback = twins
    let result = twins.preferred(
      displayID: 1, requested: mode(11), resolved: mode(11), scope: .preview,
      connection: { callback.invalidate(); return "panel-A:port1" },
      lookup: { mode($0) }, current: { nil })
    #expect(result == nil)
    #expect(preferred(twins) == nil)
    observe(twins, active: mode(14), generation: before)
    #expect(preferred(twins) == nil)
    observe(twins, active: mode(14))
    #expect(preferred(twins) == mode(14))
  }
}
