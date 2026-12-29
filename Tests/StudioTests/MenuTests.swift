import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

struct MenuTests {
  @MainActor @Test func quitUsesStandardCommandQ() throws {
    let delegate = AppDelegate(studio: Studio(root: temporaryFolder()))
    let menu = delegate.makeStatusMenu()
    let quit = try #require(menu.item(withTitle: "Quit OpenCapture"))
    #expect(quit.keyEquivalent == "q")
    #expect(quit.keyEquivalentModifierMask == .command)
    #expect(quit.action == #selector(AppDelegate.quit))
    let applicationMenu = try #require(menu.copy() as? NSMenu)
    #expect(applicationMenu.item(withTitle: "Quit OpenCapture")?.keyEquivalent == "q")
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

  /// The list keeps every dictation short. The whole text is next to it.
  @MainActor @Test func historyRowsStayShort() {
    func height(_ text: String) -> CGFloat {
      NSHostingView(
        rootView: HistoryRow(entry: entry(text), chosen: false, copy: { true }, choose: {}).frame(width: 340)
      ).fittingSize.height
    }
    let one = height("Short."), two = height("A dictation that is long enough to need a second line in the list.")
    #expect(two > one)
    #expect(height(String(repeating: "A dictation long enough to wrap many times. ", count: 60)) == two)
  }
  @MainActor @Test func historyFindsShowsAndCorrects() {
    var mail = entry("Send the numbers"), note = entry("Buy stamps")
    (mail.application, note.application) = ("Mail", "Notes")
    let all = [note, mail]
    #expect(HistoryList.find(all, "").count == 2 && HistoryList.find(all, "nothing").isEmpty)
    #expect(HistoryList.find(all, "NUMBERS").map(\.id) == [mail.id] && HistoryList.find(all, "mail").map(\.id) == [mail.id])
    // The newest until one is chosen, and again when the chosen one is gone or not found.
    #expect(HistoryList.shown(all, nil)?.id == note.id && HistoryList.shown(all, mail.id)?.id == mail.id)
    #expect(HistoryList.shown([note], mail.id)?.id == note.id && HistoryList.shown([], mail.id) == nil)
    // After a delete the next one takes its place, or the last when there is no next one.
    #expect(HistoryList.after(mail.id, at: 0, in: [note], [note]) == note.id)
    #expect(HistoryList.after(mail.id, at: 5, in: [note], [note]) == note.id)
    #expect(HistoryList.after(note.id, at: 0, in: [note], [note]) == nil)
    #expect(HistoryList.after(mail.id, at: 0, in: [], []) == nil)
    // A correction has to say something new, and is approved again.
    mail.approved = true
    #expect(!HistoryList.canSave(mail, "Send the numbers") && !HistoryList.canSave(mail, " \n"))
    #expect(HistoryList.canSave(mail, "Send the new numbers"))
    HistoryList.correct(&mail, "Send the new numbers")
    #expect(mail.text == "Send the new numbers" && mail.clean == "Send the numbers" && !mail.approved)
  }
  @MainActor @Test func historySaysWhereWhenAndHowLong() {
    var e = entry("Hello")
    let now = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date())!
    e.date = now.addingTimeInterval(-600)
    (e.application, e.seconds) = ("Mail", 14)
    let time = e.date.formatted(date: .omitted, time: .shortened)
    #expect(HistoryList.story(e, now: now) == "Mail, today at \(time), 14 seconds")
    (e.application, e.seconds) = ("", 134)
    #expect(HistoryList.story(e, now: now) == "Today at \(time), 2 min 14 s")
    e.mode = .light
    e.model = "Qwen · Cleanup unavailable · light rules used"
    #expect(HistoryList.cleaner(e) == "Qwen, Cleanup unavailable, light rules used, Light")
    (e.model, e.mode) = ("Qwen", .verbatim)
    #expect(HistoryList.cleaner(e) == "No model, Verbatim")
  }

  /// The tour draws the held keys one by one, and the other key without them.
  @MainActor @Test func theTourDrawsEachKeyOnce() {
    #expect(TourKeys.plainKey(BindingKey(3, 49)) == "Space" && TourKeys.plainKey(BindingKey(16, 53)) == "Esc")
    #expect(TourKeys.plainKey(BindingKey(10)) == nil)
  }

  /// Set OPENCAPTURE_VIEW_CAPTURES to a folder to save pictures. Nothing appears on screen.
  @MainActor @Test(
    .enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func captures() throws {
    let folder = URL(
      fileURLWithPath: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"]!)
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
    let rows = VStack(spacing: 2) {
      ForEach(Array(studio.library.entries.enumerated()), id: \.element.id) { index, entry in
        HistoryRow(entry: entry, chosen: index == 0, copy: { true }, choose: {}, hovering: index == 1)
      }
    }
    try save(
      rows.padding(12).foregroundStyle(ink).font(.words).background(paper).environment(\.colorScheme, .dark),
      NSSize(width: 372, height: 330), "history-rows")
  }
}
