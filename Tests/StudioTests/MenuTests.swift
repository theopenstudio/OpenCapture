import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

struct MenuTests {
  @MainActor @Test func quitUsesStandardCommandQ() throws {
    let delegate = AppDelegate(studio: Studio(root: temporaryFolder()))
    let menu = delegate.makeStatusMenu()
    let quit = try #require(menu.item(withTitle: "Quit OpenSpeech"))
    #expect(quit.keyEquivalent == "q")
    #expect(quit.keyEquivalentModifierMask == .command)
    #expect(quit.action == #selector(AppDelegate.quit))
    let applicationMenu = try #require(menu.copy() as? NSMenu)
    #expect(applicationMenu.item(withTitle: "Quit OpenSpeech")?.keyEquivalent == "q")
  }

  final class Board: ClipboardSink {
    var text = ""
    func put(_ text: String) -> Bool { self.text = text; return true }
    func contains(_ text: String) -> Bool { self.text == text }
  }
  private func entry(_ text: String, correction: String? = nil) -> Entry {
    var e = Entry(
      raw: text, clean: text, model: "fixture", mode: .light, profile: .standard,
      application: "Notes", seconds: 2, asrSeconds: 0.1, cleanSeconds: 0.1, dictionary: [],
      instruction: "")
    e.correction = correction
    return e
  }

  @MainActor @Test func menuCopiesTheLastThreeDictations() throws {
    let studio = Studio(root: temporaryFolder()), board = Board()
    studio.clipboard = board
    let delegate = AppDelegate(studio: studio)
    let menu = delegate.makeStatusMenu()
    let plain = menu.items.map(\.title)
    delegate.menuNeedsUpdate(menu)
    #expect(menu.items.map(\.title) == plain)

    let long = "First line\nsecond line " + String(repeating: "word ", count: 30) + "end"
    studio.library.entries = [
      entry(long), entry("wrong", correction: "right"), entry("third"), entry("fourth"),
    ]
    delegate.menuNeedsUpdate(menu)
    delegate.menuNeedsUpdate(menu)  // Opening the menu again must not add rows twice.
    let rows = menu.items.filter { $0.action == #selector(AppDelegate.copyRecent) }
    #expect(rows.count == 3)
    #expect(menu.index(of: rows[0]) == menu.indexOfItem(withTitle: "Paste Back") + 3)
    #expect(rows[0].title.hasPrefix("First line second line") && rows[0].title.count == 44)
    #expect(rows[0].toolTip == long)
    #expect(rows.dropFirst().map(\.title) == ["right", "third"])
    #expect(menu.items.filter { $0.title == "See History…" }.count == 1)

    delegate.copyRecent(rows[0])
    #expect(board.text == long && studio.receipt == "Copied")
    delegate.copyRecent(rows[1])
    #expect(board.text == "right")

    studio.library.entries = []
    delegate.menuNeedsUpdate(menu)
    #expect(menu.items.map(\.title) == plain)
  }

  @MainActor @Test func copyingDuringATakeLeavesTheWidgetAlone() {
    let studio = Studio(root: temporaryFolder()), board = Board()
    studio.clipboard = board
    studio.library.entries = [entry("earlier")]
    studio.phase = .recording
    #expect(studio.copy(studio.library.entries[0].id))
    #expect(board.text == "earlier" && studio.receipt.isEmpty)
    #expect(!studio.copy(UUID()))
  }

  /// Hovering has to reveal more of the dictation, and See more all of it.
  @MainActor @Test func rowsExpand() {
    let e = entry(String(repeating: "A dictation long enough to wrap many times. ", count: 60))
    func height(open: Bool, full: Bool) -> CGFloat {
      NSHostingView(
        rootView: DictationRow(
          entry: e, detail: "Today", open: open, full: full, copy: { true }, onRest: {},
          more: "See more", onMore: {}
        ).frame(width: 560)
      ).fittingSize.height
    }
    let closed = height(open: false, full: false), open = height(open: true, full: false)
    #expect(open > closed * 2)
    #expect(height(open: false, full: true) > open)
  }

  /// Set OPENSPEECH_VIEW_CAPTURES to a folder to save pictures. Nothing appears on screen.
  @MainActor @Test(
    .enabled(if: ProcessInfo.processInfo.environment["OPENSPEECH_VIEW_CAPTURES"] != nil))
  func captures() throws {
    let folder = URL(
      fileURLWithPath: ProcessInfo.processInfo.environment["OPENSPEECH_VIEW_CAPTURES"]!)
    let studio = Studio(root: temporaryFolder())
    studio.ready = true
    studio.mic = true
    studio.keysReady = true
    studio.library.entries = [
      entry("Hello, John."),
      entry(String(repeating: "Let’s schedule the review for Wednesday at five. ", count: 9)),
      entry("Remember to send the notes."), entry("A fourth dictation."),
    ]
    func save(_ view: some View, _ size: NSSize, _ name: String) throws {
      let host = NSHostingView(rootView: view)
      host.frame.size = size
      host.layoutSubtreeIfNeeded()
      let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: image)
      try image.representation(using: .png, properties: [:])?.write(
        to: folder.appendingPathComponent(name + ".png"))
    }
    for page in [Page.desk, .history] {
      studio.page = page
      try save(StudioView(s: studio), NSSize(width: 930, height: 720), page.rawValue)
    }
    for section in SettingsSection.allCases.map(\.rawValue) {
      try save(
        Options(s: studio, section: section).background(paper), NSSize(width: 750, height: 1250),
        "settings-" + section.lowercased())
    }
    for step in SetupStep.allCases {
      studio.setup = step
      try save(SetupView(s: studio), NSSize(width: 930, height: 650), "setup-" + step.rawValue)
    }
    studio.setup = nil
    let long = studio.library.entries[1]
    try save(
      DictationRow(
        entry: long, detail: "Today", open: true, copy: { true }, onRest: {}, more: "See more",
        onMore: {}
      ).padding(20).background(.white), NSSize(width: 700, height: 170), "open")
  }
}
