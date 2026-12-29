import AppKit
import CandelaKit
import SwiftUI
import Testing

@Suite("Directed Settings navigation", .serialized)
@MainActor
struct SettingsOpenNavigationTests {
  @Test func repeatedCheckupLinksRevealTheActionInHealthWithoutStartingARun() async throws {
    SettingsOpener.pendingSelection = .pane(.health)
    defer { SettingsOpener.pendingSelection = nil }
    let fixture = Fixture()
    defer { fixture.detach() }
    fixture.actions.openCheckup = { Issue.record("Navigation must never start a checkup") }
    try await fixture.expectTitle("Health")

    for _ in 0..<2 {
      let previous = fixture.actions.checkupRevealID
      SettingsOpener.pendingSelection = .pane(.checkup)
      try await fixture.expectCheckupReveal(after: previous)
      #expect(fixture.window.title == "Health")
    }

    let previous = fixture.actions.checkupRevealID
    fixture.actions.reveal(.pane(.checkup))
    #expect(fixture.actions.checkupRevealID != previous)
    try await fixture.expectTitle("Health")
  }

  #if DEBUG
    @Test func legacyCheckupCaptureOpensHealth() {
      #expect(DebugSettingsHook.destination(from: "pane:checkup", externalKeys: []) == .pane(.health))
    }
  #endif

  @Test(arguments: [(PaneID.keyboard, "Keyboard"), (PaneID.profiles, "Profiles"), (PaneID.checkup, "Health")])
  func aRequestReachesTheMountedRootWithoutAnotherAppearance(pane: PaneID, title: String) async throws {
    SettingsOpener.pendingSelection = nil
    defer { SettingsOpener.pendingSelection = nil }
    let fixture = Fixture()
    defer { fixture.detach() }
    try await fixture.expectTitle("General")

    // Publish through the same destination slot as open(at:), without
    // activating the test process or sending an application menu action.
    SettingsOpener.pendingSelection = .pane(pane)
    try await fixture.expectTitle(title)
    #expect(SettingsOpener.pendingSelection == nil)
  }

  @Test(arguments: [(PaneID.keyboard, "Keyboard"), (PaneID.profiles, "Profiles"), (PaneID.checkup, "Health")])
  func anEarlyRequestIsConsumedOnceAndOrdinaryReappearanceKeepsSelection(
    pane: PaneID, title: String
  ) async throws {
    SettingsOpener.pendingSelection = .pane(pane)
    defer { SettingsOpener.pendingSelection = nil }
    let fixture = Fixture()
    defer { fixture.detach() }
    try await fixture.expectTitle(title)
    #expect(SettingsOpener.pendingSelection == nil)

    fixture.actions.reveal(.pane(.general))
    try await fixture.expectTitle("General")
    fixture.reattach()
    try await fixture.expectTitle("General")
    #expect(SettingsOpener.pendingSelection == nil)

    SettingsOpener.pendingSelection = .pane(pane)
    try await fixture.expectTitle(title)
    #expect(SettingsOpener.pendingSelection == nil)
    fixture.actions.reveal(.pane(.general))
    try await fixture.expectTitle("General")
    SettingsOpener.pendingSelection = .pane(pane)
    try await fixture.expectTitle(title)
    #expect(SettingsOpener.pendingSelection == nil)
  }

  @MainActor private final class Fixture {
    let actions: SettingsActions
    let window: NSWindow
    let host: NSView

    init() {
      let model = TestFixtures.appModel()
      actions = SettingsActions(model: model)
      host = NSHostingView(rootView: SettingsRootView()
        .environment(model)
        .environment(actions)
        .transaction { $0.disablesAnimations = true })
      window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1100, height: 680),
        styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.contentView = host
      host.layoutSubtreeIfNeeded()
    }

    func expectTitle(_ title: String) async throws {
      for _ in 0..<100 {
        host.layoutSubtreeIfNeeded()
        if window.title == title { return }
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(window.title == title)
    }

    func expectCheckupReveal(after previous: UUID) async throws {
      for _ in 0..<100 {
        host.layoutSubtreeIfNeeded()
        if actions.checkupRevealID != previous { return }
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(actions.checkupRevealID != previous)
    }

    func reattach() {
      window.contentView = nil
      window.contentView = host
      host.layoutSubtreeIfNeeded()
    }

    func detach() {
      window.contentView = nil
      window.close()
    }
  }
}
