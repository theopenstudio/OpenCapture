import AppKit
import DictationCore
import Testing

@testable import Studio

/// Starting from an older answer about the screen, and what the log says about a start.
@MainActor struct ScreenContentTests {
  private let frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
  private var facts: ScreenContent.Facts { .init(displays: [3: frame], windows: [10, 11], hasUs: true) }

  @Test func anOlderAnswerIsUsedOnlyWhileItIsStillTrue() {
    func covers(
      _ facts: ScreenContent.Facts, _ display: CGDirectDisplayID? = 3, _ frame: CGRect? = nil,
      _ windows: Set<CGWindowID> = [10]
    ) -> Bool {
      ScreenContent.covers(facts, display: display, frame: frame ?? self.frame, windows: windows)
    }
    #expect(covers(facts) && covers(facts, 3, nil, []))
    // Another display, or the same one with another size or place.
    #expect(!covers(facts, 8) && !covers(facts, nil))
    #expect(!covers(facts, 3, CGRect(x: 0, y: 0, width: 1280, height: 720)))
    #expect(!covers(facts, 3, frame.offsetBy(dx: 1920, dy: 0)))
    // Our window opened after it was asked, so it would be missing from the video.
    #expect(!covers(facts, 3, nil, [10, 12]))
    // Without OpenCapture in the answer, its widget could not be left out.
    var stranger = facts
    stranger.hasUs = false
    #expect(!covers(stranger))
  }
  @Test func theStartOfAVideoIsTimedInNumbersOnly() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.pointerScreen = { NSScreen.screens[0] }
    b.s.recordPressed(face: false)
    let pressed = try #require(b.s.filmPressed)
    try await b.until { b.s.snapFilmRunning }
    b.film.timing?(FilmTiming(asked: pressed + 0.012, found: pressed + 0.02, picture: pressed + 0.055))
    let line = try #require(b.s.diagnostics.recent().first { $0.event == .filmStarted })
    #expect(line.milliseconds == 55 && line.steps == .init(asked: 12, found: 20))
    #expect(line.outcome == "screen")
    b.s.recordPressed(face: false)
    try await b.until { b.s.shownSnap != nil }
    #expect(b.s.filmPressed == nil)
    // A press that started nothing is not the start of a later video.
    b.s.phase = .transcribing
    b.s.recordPressed(face: false)
    #expect(b.s.filmPressed == nil && b.s.snapState == .off)
    b.s.phase = .idle
  }
  /// Some windows in the menu bar have a number macOS's recorder has no room for. It crashed.
  @Test func aWindowNumberThatDoesNotFitIsLeftOut() {
    #expect(NSWindow.captureID(42) == 42)
    #expect(NSWindow.captureID(0) == nil && NSWindow.captureID(-1) == nil)
    #expect(NSWindow.captureID(Int(UInt32.max)) == .max)
    #expect(NSWindow.captureID(Int(UInt32.max) + 1) == nil)
  }
  /// Without a limit, one request macOS forgot would stop every later one.
  @Test func anAnswerThatNeverComesDoesNotStopTheNextQuestion() async throws {
    let content = ScreenContent()
    var asked = 0
    content.patience = 0.2
    content.ask = {
      asked += 1
      try await Task.sleep(for: .seconds(600))
      throw Issue("Too late")
    }
    func waitFor(_ count: Int) async throws {
      for _ in 0..<500 where asked < count { try await Task.sleep(for: .milliseconds(10)) }
      #expect(asked == count)
    }
    content.refresh { true }
    try await waitFor(1)
    try await Task.sleep(for: .milliseconds(400))
    content.refresh { true }
    try await waitFor(2)
    #expect(!content.isKnown)
  }
  /// Older lines have no steps, and still open.
  @Test func olderLogLinesStillOpen() throws {
    let old = #"{"event":"snapTaken","outcome":"mp4","time":"2026-12-01T10:00:00Z"}"#
    let reader = JSONDecoder()
    reader.dateDecodingStrategy = .iso8601
    #expect(try reader.decode(DiagnosticLine.self, from: Data(old.utf8)).steps == nil)
  }
}
