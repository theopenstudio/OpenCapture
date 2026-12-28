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
    b.s.openNote()  // Not while something else is going on.
    #expect(!b.s.noting)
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
