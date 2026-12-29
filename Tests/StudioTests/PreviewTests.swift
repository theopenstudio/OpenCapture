import AVFoundation
import AppKit
import DictationCore
import Testing

@testable import Studio

@MainActor struct PreviewTests {
  private func filming() async throws -> SnapBench {
    let b = SnapBench()
    b.s.pointerScreen = { NSScreen.screens[0] }
    b.s.record()
    try await b.until { b.s.snapFilmRunning }
    return b
  }

  @Test func restingOnThePillShowsItAndLeavingPutsItAway() async throws {
    let b = try await filming()
    defer { b.end() }
    let alone = WidgetSize.of(b.s)
    #expect(!b.s.showsPreview && b.film.looks == nil)
    b.s.hoverWidget(true)
    // Not at once: the pointer may only be on its way to Finish.
    #expect(!b.s.showsPreview)
    try await b.until { b.s.showsPreview }
    #expect(WidgetSize.of(b.s).height == alone.height + FilmPreview.height + 6)
    b.film.looks?(snapImage())
    #expect(b.s.filmPicture.image?.width == 60)
    b.s.hoverWidget(false)
    // The way from the pill to the picture is a moment outside both.
    b.s.hoverWidget(true)
    try await Task.sleep(for: .milliseconds(450))
    #expect(b.s.showsPreview)
    b.s.hoverWidget(false)
    try await b.until { !b.s.showsPreview }
    #expect(b.film.looks == nil && b.s.filmPicture.image == nil && WidgetSize.of(b.s) == alone)
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
  }
  @Test func aClickKeepsItOpenAlsoNextTimeAndAnotherHidesIt() async throws {
    let b = try await filming()
    defer { b.end() }
    b.s.hoverWidget(true)
    try await b.until { b.s.showsPreview }
    b.s.clickPreview()
    b.s.hoverWidget(false)
    try await Task.sleep(for: .milliseconds(400))
    #expect(b.s.showsPreview && b.film.looks != nil)
    b.s.finishSnap()
    // Nothing is drawn for it once the video is over.
    #expect(!b.s.showsPreview && b.film.looks == nil)
    try await b.until { b.s.shownSnap != nil }
    b.s.record()
    #expect(b.s.showsPreview)
    try await b.until { b.s.snapFilmRunning }
    b.s.hoverWidget(true)
    b.s.clickPreview()
    try await Task.sleep(for: .milliseconds(300))
    #expect(!b.s.showsPreview && b.film.looks == nil)
    b.s.finishSnap()
    try await b.until { b.s.snapState == .off }
  }
  @Test func itsShortcutIsOnlyOursWhileAVideoRecords() async throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s, chord = PressShortcut.preview.standard
    s.pointerScreen = { NSScreen.screens[0] }
    s.updateAgentKey()
    s.keys.filming = { s.snapState == .filming }
    s.keys.onPreview = { s.togglePreview() }
    s.keys.phase = { s.phase }
    func press() async -> Bool {
      let ours = s.keys.route(.down(chord.key!, chord.mods, false))
      #expect(s.keys.route(.up(chord.key!)) == ours)
      await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
      return ours
    }
    #expect(await !press())
    s.record()
    try await b.until { s.snapFilmRunning }
    #expect(await press() && s.showsPreview)
    #expect(await press() && !s.showsPreview)
    // The question about cancelling takes its place for a moment.
    #expect(await press() && s.showsPreview)
    s.snapAsks = true
    #expect(!s.showsPreview)
    s.snapAsks = false
    s.finishSnap()
    try await b.until { s.shownSnap != nil }
    #expect(await !press())
  }

  @Test func picturesAreSmallFewAndOnlyForSomeoneLooking() async throws {
    let look = FilmLook(), frame = picture(1920, 1080) {
      $0.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 1920, height: 1080))
    }
    var got = [CGImage]()
    look.offer(frame, keep: true)
    try await Task.sleep(for: .milliseconds(100))
    #expect(got.isEmpty)
    // A still screen has nothing new, so it starts with what was there.
    look.watch { got.append($0) }
    for _ in 0..<300 where got.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    #expect(got.count == 1 && got[0].width == 480 && got[0].height == 270)
    let start = ProcessInfo.processInfo.systemUptime
    while ProcessInfo.processInfo.systemUptime - start < 1 {
      look.offer(frame)
      try await Task.sleep(for: .milliseconds(15))
    }
    #expect(got.count >= 2 && got.count <= 7)
    look.watch(nil)
    try await Task.sleep(for: .milliseconds(100))
    let count = got.count
    look.offer(frame)
    try await Task.sleep(for: .milliseconds(150))
    #expect(got.count == count)
    let began = ProcessInfo.processInfo.systemUptime
    for _ in 0..<50 { _ = look.small(frame) }
    print("LOOK", (ProcessInfo.processInfo.systemUptime - began) / 50 * 1000, "ms each")
  }
  /// The preview is taken from what went into the file, so you are in it.
  @Test func withYourFaceItShowsTheFinishedFrame() async throws {
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("OpenCapture-drawn-\(UUID().uuidString).mp4")
    defer { try? FileManager.default.removeItem(at: url) }
    let queue = DispatchQueue(label: "drawn"), feed = FaceFeed()
    let movie = try FaceMovie(
      url: url, width: 640, height: 360, sound: false, feed: feed, queue: queue)
    let drawn = Answer<CGImage?>(), look = FilmLook()
    movie.drawn = { drawn.fire(.success(look.small($0))) }
    let blue = picture(640, 360) {
      $0.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
    }
    feed.push(facePicture(), at: FaceFeed.now)
    queue.sync {
      movie.picture(blue)
      movie.face(at: FaceFeed.now)
    }
    let image = try #require(try await drawn.wait(seconds: 5, late: Issue("Nothing was drawn")))
    let pixels = NSBitmapImageRep(cgImage: image)
    var others = 0
    for x in stride(from: 0, to: pixels.pixelsWide, by: 8) {
      for y in stride(from: 0, to: pixels.pixelsHigh, by: 8) {
        if let color = pixels.colorAt(x: x, y: y), color.blueComponent < 0.8 { others += 1 }
      }
    }
    #expect(others > 10)
    await withCheckedContinuation { done in
      queue.async { movie.finish { _ in done.resume() } }
    }
  }
}
