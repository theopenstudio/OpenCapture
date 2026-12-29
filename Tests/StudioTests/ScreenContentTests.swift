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
    b.s.phase = .recording
    b.s.recordPressed(face: false)
    #expect(b.s.filmPressed == nil && b.s.snapState == .off)
    b.s.phase = .idle
  }
  /// Older lines have no steps, and still open.
  @Test func olderLogLinesStillOpen() throws {
    let old = #"{"event":"snapTaken","outcome":"mp4","time":"2026-12-01T10:00:00Z"}"#
    let reader = JSONDecoder()
    reader.dateDecodingStrategy = .iso8601
    #expect(try reader.decode(DiagnosticLine.self, from: Data(old.utf8)).steps == nil)
  }
}
