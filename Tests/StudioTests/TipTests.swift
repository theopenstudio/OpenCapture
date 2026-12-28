import AppKit
import Testing

@testable import Studio

@MainActor struct TipTests {
  private func view(_ width: CGFloat) -> NSView {
    NSView(frame: NSRect(x: 0, y: 0, width: width, height: 20))
  }
  @Test func aTipWaitsAndTheSmallestControlSpeaks() {
    let tips = Tips(), row = view(300), button = view(20), next = view(20)
    var under: [NSView] = [row]
    tips.holds = { view in under.contains { $0 === view } }
    tips.present = { _, _ in }
    tips.enter(row, "Row")
    tips.tick(1)
    #expect(tips.shown == nil)
    tips.tick(1.4)
    #expect(tips.shown == "Row")

    // On to a button of that row: no new wait.
    under = [row, button]
    tips.enter(button, "Copy")
    tips.tick(1.5)
    #expect(tips.shown == "Copy")
    tips.change(button, to: "Copied")
    #expect(tips.shown == "Copied")

    // A click ends it, until the pointer is on something else.
    tips.dismiss()
    tips.tick(3)
    #expect(tips.shown == nil)
    under = [row, next]
    tips.enter(next, "Toss")
    tips.tick(4)
    #expect(tips.shown == nil)
    tips.tick(4.4)
    #expect(tips.shown == "Toss")

    // A view that went away sent no exit.
    under = []
    tips.tick(4.5)
    #expect(tips.shown == nil)
  }
  @Test func tipsStayOnScreenAndPointToTheMiddle() {
    let screen = NSRect(x: -1000, y: 0, width: 1000, height: 800)
    let size = NSSize(width: 100, height: 24)
    let widget = TipPlace.frame(
      size, over: NSRect(x: -520, y: 60, width: 40, height: 30), in: screen)
    #expect(widget == NSRect(x: -550, y: 95, width: 100, height: 24))
    let menu = TipPlace.frame(size, over: NSRect(x: -30, y: 700, width: 20, height: 20), in: screen)
    #expect(menu == NSRect(x: -104, y: 671, width: 100, height: 24))
  }
  @Test func aTipOpensAboveTheWidgetAndTakesNoClicks() throws {
    let tips = Tips(), button = view(40)
    let screen = try #require(NSScreen.main).frame
    let window = NSWindow(
      contentRect: NSRect(x: screen.midX, y: screen.minY + 60, width: 40, height: 20),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.level = .floating
    window.contentView = button
    defer { window.close() }
    tips.holds = { _ in true }
    tips.enter(button, "Finish")
    tips.tick(1)
    #expect(tips.window == nil)
    tips.tick(1.4)
    let number = try #require(tips.window)
    let panel = try #require(NSApp.window(withWindowNumber: Int(number)))
    #expect(panel.isVisible && panel.ignoresMouseEvents && panel.level > window.level)
    #expect(panel.frame.minY == window.frame.maxY + TipPlace.gap)
    tips.leave(button)
    tips.tick(1.5)
    #expect(!panel.isVisible)
  }
  @Test func everyMenuCommandHasATip() {
    let menu = AppDelegate(studio: Studio(root: temporaryFolder())).makeStatusMenu()
    #expect(menu.items.allSatisfy { $0.toolTip?.isEmpty == false })
  }
  /// macOS shows `.help` only in the app in front, which OpenCapture rarely is.
  @Test func nothingOverOtherAppsUsesTheSystemsTooltips() throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/Studio")
    for name in ["Indicator", "NoteBox", "QuickSettings", "ResultCard", "ShelfView", "CameraShelf",
      "Tray", "SnapPicker", "Demo"]
    {
      let text = try String(contentsOf: sources.appendingPathComponent(name + ".swift"), encoding: .utf8)
      #expect(!text.contains(".help("), "\(name).swift")
    }
  }
}
