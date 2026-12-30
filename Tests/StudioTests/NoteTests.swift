import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// The feedback circle and its box.
@MainActor struct NoteTests {
  /// Launching makes this folder. These tests do not launch.
  private func bench() throws -> SnapBench {
    let b = SnapBench()
    try Files.dir(b.folder)
    return b
  }
  @Test func aNoteIsKeptUntilItIsSaved() throws {
    let b = try bench()
    defer { b.end() }
    let s = b.s
    s.shelf = Shelf(text: "Waiting")
    s.shelfOpen = true
    s.showsQuickSettings = true
    s.openNote()
    #expect(WidgetSize.shows(s) == .note && !s.shelfOpen && !s.showsQuickSettings)
    let empty = WidgetSize.of(s).height
    s.noteDraft = String(repeating: "Make the wave calmer. ", count: 6)
    #expect(WidgetSize.of(s).height > empty)
    s.closeNote()
    #expect(WidgetSize.shows(s) == .held && s.library.feedback == nil)
    s.openNote()
    #expect(s.noteDraft.hasPrefix("Make the wave calmer."))
    s.noteDraft = "  Make the wave calmer.\n"
    s.noteCategory = "Problem"
    s.saveNote()
    let note = try #require(s.library.feedback?.first)
    #expect(note.text == "Make the wave calmer." && note.category == "Problem")
    #expect(!s.noting && s.noteDraft.isEmpty && s.noteCategory == "Idea")
    #expect(s.receipt == "Problem saved")
    let file = try Data(contentsOf: b.folder.appendingPathComponent("Library.json"))
    #expect(try JSONDecoder().decode(Library.self, from: file).feedback?.count == 1)
  }
  @Test func anEmptyNoteOnlyCloses() throws {
    let b = try bench()
    defer { b.end() }
    b.s.openNote()
    b.s.noteDraft = " \n"
    b.s.saveNote()
    #expect(!b.s.noting && b.s.library.feedback == nil && b.s.receipt.isEmpty)
  }
  @Test func aNoteIsNeverTooLongToSave() throws {
    let b = try bench()
    defer { b.end() }
    b.s.openNote()
    b.s.noteDraft = String(repeating: "a", count: 3990)
    b.s.addToNote(String(repeating: "b", count: 100))
    #expect(b.s.noteDraft.count == 4000)
    b.s.saveNote()
    #expect(b.s.library.feedback?.first?.text.count == 4000)
  }
  @Test func spokenWordsJoinTypedOnes() throws {
    let b = try bench()
    defer { b.end() }
    b.s.addToNote("One.")
    b.s.addToNote("Two.")
    b.s.noteDraft += "\n"
    b.s.addToNote("Three.")
    #expect(b.s.noteDraft == "One. Two.\nThree.")
  }
  @Test func aSnapPutsTheBoxAway() throws {
    let b = try bench()
    defer { b.end() }
    b.s.openNote()
    b.s.noteDraft = "Half an idea"
    b.s.snap()
    #expect(!b.s.noting && WidgetSize.shows(b.s) == .picking && b.s.noteDraft == "Half an idea")
    // Asked for over the picker, it waits and comes up in a box of its own afterwards.
    let delegate = AppDelegate(studio: b.s)
    delegate.hud = hidden(DockPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false))
    _ = hidden(delegate.notePanel)
    b.s.onHUD = { delegate.presentHUD($0) }
    defer { (delegate.hud.close(), delegate.notePanel.close()) }
    b.s.openNote()
    #expect(b.s.noting && b.s.noteAside && !delegate.noteShown && WidgetSize.shows(b.s) == .picking)
    b.picker.choose(nil)
    #expect(delegate.noteShown && b.s.noteAside && WidgetSize.shows(b.s) == .rest)
    #expect(b.s.noteDraft == "Half an idea")
    // The pill is free now, so asking again puts it back in there, and only there.
    b.s.openNote()
    #expect(!delegate.noteShown && !b.s.noteAside && WidgetSize.shows(b.s) == .note)
  }

  private func hidden(_ panel: NSPanel) -> NSPanel {
    panel.isReleasedWhenClosed = false
    panel.alphaValue = 0  // Keep the test box off the user's screen.
    return panel
  }
  /// A take that records from a file, so nothing real is heard.
  private func recording() throws -> SnapBench {
    let b = try bench()
    try Files.dir(b.folder.appendingPathComponent("Temporary"))
    b.s.recorder.fixtureInput = DraftTests.speech
    b.s.recorder.openLimit = 10
    b.s.ready = true
    b.s.gesture(.start)
    b.s.gesture(.lock)
    #expect(b.s.phase == .recording && b.s.recordingLocked)
    return b
  }

  @Test func theMenuBarListHasItAboveSettings() throws {
    let b = try bench()
    defer { b.end() }
    let delegate = AppDelegate(studio: b.s)
    let menu = delegate.makeStatusMenu()
    let row = try #require(menu.item(withTitle: "Give Feedback…"))
    #expect(menu.index(of: row) == menu.indexOfItem(withTitle: "Settings…") - 1)
    #expect(row.action == #selector(AppDelegate.giveFeedback) && row.target === delegate)
    delegate.giveFeedback()
    #expect(b.s.noting && WidgetSize.shows(b.s) == .note)
  }

  @Test func typingANoteLeavesTheRecordingAlone() throws {
    let b = try recording()
    let s = b.s
    defer {
      s.discard()
      b.end()
    }
    let delegate = AppDelegate(studio: s)
    delegate.hud = hidden(DockPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false))
    _ = hidden(delegate.notePanel)
    s.onHUD = { delegate.presentHUD($0) }
    defer { (delegate.hud.close(), delegate.notePanel.close()) }
    s.onHUD(true)
    let take = s.file, count = s.recordings, pill = WidgetSize.of(s)
    s.openNote()
    #expect(s.noteAside && delegate.noteShown && delegate.notePanel.canBecomeKey)
    #expect(WidgetSize.shows(s) == .recording && WidgetSize.of(s) == pill)
    #expect(delegate.notePanel.frame.minY >= delegate.hud.frame.maxY)
    s.noteDraft = "While I talk."
    s.putNoteAway()  // Going to another app.
    #expect(s.noting && delegate.noteShown)
    s.saveNote()
    #expect(!s.noting && !delegate.noteShown && s.noteDraft.isEmpty && s.receipt.isEmpty)
    #expect(s.library.feedback?.first?.text == "While I talk.")
    s.openNote()
    s.noteDraft = "Half"
    s.closeNote()
    #expect(!s.noting && !delegate.noteShown && s.noteDraft == "Half")
    #expect(s.phase == .recording && s.recordingLocked && !s.cancelling)
    #expect(s.file == take && s.recordings == count && s.snapState == .off)
  }

  @Test func typingANoteLeavesTheVideoAlone() async throws {
    let b = try bench()
    defer { b.end() }
    b.s.pointerScreen = { NSScreen.screens[0] }
    b.s.record()
    try await b.until { b.s.snapFilmRunning }
    b.s.openNote()
    #expect(b.s.noteAside && WidgetSize.shows(b.s) == .filming)
    b.s.noteDraft = "Seen while filming."
    b.s.saveNote()
    #expect(b.s.snapState == .filming && b.film.stopped == 0 && b.s.library.feedback?.count == 1)
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
  }

  @Test func keysTypedInTheBoxDoNothingToTheTake() async throws {
    let b = try recording()
    let s = b.s
    defer {
      s.discard()
      b.end()
    }
    let keys = s.keys
    keys.phase = { s.phase }
    keys.locked = { s.recordingLocked }
    var actions = [Action]()
    keys.onAction = { actions.append($0) }
    keys.highlightKey = BindingKey(4)
    var chose = 0
    keys.choosing = { true }
    keys.onChoosing = { chose += 1 }
    var typing = true
    s.noteAsideHasKeyboard = { typing }
    // Escape, Return and a capital letter all reach the box, and nothing else.
    for code in [53, 36] {
      #expect(!keys.route(.down(code, 0, false)) && !keys.route(.up(code)))
    }
    _ = keys.route(.flags(4))
    #expect(!keys.highlighting)
    #expect(!keys.route(.down(0, 4, false)) && !keys.route(.up(0)))
    _ = keys.route(.flags(0))
    try await Task.sleep(nanoseconds: 50_000_000)
    #expect(actions.isEmpty && chose == 0 && s.phase == .recording)
    // Back in the app in front, they mean what they did.
    typing = false
    keys.choosing = { false }
    _ = keys.route(.flags(4))
    #expect(keys.highlighting)
    _ = keys.route(.flags(0))
    #expect(keys.route(.down(53, 0, false)) && keys.route(.up(53)))
    try await b.until { actions == [.cancel] }
  }

  @Test func theWordsNeverGoIntoTheBox() async throws {
    let b = try TakeBench(), s = b.s
    var order = [String]()
    let box = b.box
    s.releaseNoteKeyboard = {
      order.append("let go")
      return true
    }
    s.destinationProvider = {
      order.append("find")
      return Destination(box)
    }
    s.act(.toggle)
    s.openNote()
    s.noteDraft = "Typed during the take."
    try b.finish()
    b.answers = [.success("Spoken.")]
    try await b.until { box.text == "Spoken." }
    #expect(order.first == "let go" && order.contains("find"))
    // The box is still there with its words, and the take did not go into it.
    #expect(s.noting && s.noteAside && s.noteDraft == "Typed during the take.")
    await b.end()
  }

  @Test func wordsSpokenFromThePillStillGoIntoTheNoteWithTheBoxAside() async throws {
    let b = try TakeBench(), s = b.s
    s.openNote()
    s.speakNote()
    #expect(s.phase == .recording && !s.noteAside)
    s.openNote()
    #expect(s.noteAside)
    s.closeNote()  // Back to the pill, which still waits for the words.
    #expect(s.noting && !s.noteAside)
    try b.finish()
    b.answers = [.success("For the note.")]
    try await b.until { s.phase == .idle }
    #expect(s.noteDraft == "For the note." && b.box.text.isEmpty && WidgetSize.shows(s) == .note)
    await b.end()
  }
}

extension DesktopTests {
  /// Real models and a recorded voice. The panel is invisible and nothing reaches another app.
  @MainActor struct NoteFlowTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_TEST_APP"] != nil))
    func speakingGoesIntoTheNoteOnlyFromItsBox() async throws {
      _ = NSApplication.shared
      let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("OpenCapture-note-" + UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: root) }
      let app = ProcessInfo.processInfo.environment["OPENCAPTURE_TEST_APP"]!
      let s = Studio(
        root: root, resources: URL(fileURLWithPath: app).appendingPathComponent("Contents/Resources"))
      let board = NSPasteboard(name: .init(root.lastPathComponent))
      defer { board.releaseGlobally() }
      s.clipboard = Clipboard(board)
      var asked = 0, keyboard = false
      s.destinationProvider = {
        asked += 1
        return nil
      }
      s.noteHasKeyboard = { keyboard }
      s.recorder.fixtureInput = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Verification/Audio/1089-134686-0000.wav")
      s.launch(interactive: false)
      defer { Task { await s.shutdown() } }
      func waitFor(_ seconds: Double = 20, _ done: () -> Bool) async throws {
        let until = s.uptime + seconds
        while !done() {
          if s.uptime > until { throw Issue("Timed out. " + s.message) }
          try await Task.sleep(nanoseconds: 20_000_000)
        }
      }
      try await waitFor(90) { s.ready }

      // Speak, in the box.
      s.openNote()
      s.noteDraft = "Typed."
      s.speakNote()
      #expect(WidgetSize.shows(s) == .recording && s.recordingLocked)
      try await waitFor { s.elapsed > 2.5 }
      s.closeNote()  // Looking at another app while speaking calls this.
      s.act(.toggle)
      try await waitFor { s.phase == .idle }
      #expect(WidgetSize.shows(s) == .note && s.noteDraft.hasPrefix("Typed. "))
      #expect(s.noteDraft.count > 20 && asked == 0 && s.library.entries.isEmpty)

      // The dictation keys, while the box has the keyboard.
      let spoken = s.noteDraft
      keyboard = true
      s.gesture(.start)
      try await waitFor { s.elapsed > 2.5 }
      s.gesture(.finish)
      try await waitFor { s.phase == .idle }
      #expect(s.noteDraft.count > spoken.count + 10 && asked == 0)

      // The same keys after a click in another app: an ordinary dictation.
      let kept = s.noteDraft
      keyboard = false
      s.gesture(.start)
      #expect(!s.noting)
      try await waitFor { s.elapsed > 2.5 }
      s.gesture(.finish)
      try await waitFor { s.phase == .idle }
      #expect(s.noteDraft == kept && asked > 0 && s.library.entries.count == 1 && !s.noting)
    }
  }
}
