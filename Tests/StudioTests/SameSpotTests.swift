import AppKit
import DictationCore
import Testing

@testable import Studio

/// Circling the same thing again is one picture, not one for each time.
@MainActor struct SameSpotTests {
  /// What the made-up screen shows: a plain colour, which a test can change.
  private final class Screen { var gray = 0.5 }
  private func bench(_ screen: Screen) throws -> SnapBench {
    let b = SnapBench()
    try Files.dir(b.folder.appendingPathComponent("Temporary"))
    b.s.shelfFolder.root = b.folder.appendingPathComponent("shelf")
    b.s.recorder.fixtureInput = DraftTests.speech
    // A small runner can take longer to open a file than a microphone may.
    b.s.recorder.openLimit = 10
    b.s.ready = true
    b.s.takePicture = { request in
      await MainActor.run {
        let c = CGContext(
          data: nil, width: Int(request.area.width), height: Int(request.area.height), bitsPerComponent: 8,
          bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(gray: screen.gray, alpha: 1))
        c.fill(CGRect(origin: .zero, size: request.area.size))
        return c.makeImage()!
      }
    }
    return b
  }
  private func run(_ b: SnapBench, until done: () -> Bool) async throws {
    let end = b.s.uptime + 20
    while !done(), b.s.uptime < end {
      b.s.tick(interactive: false)
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(done())
  }
  private func circle(_ b: SnapBench, _ x: Double, _ rx: Double = 70, _ ry: Double = 45) throws -> Int? {
    var finder = LoopFinder()
    let loop = try #require((0...40).compactMap { i -> LoopFinder.Loop? in
      let angle = Double(i) / 40 * 2.1 * .pi
      return finder.add(CGPoint(x: x + rx * cos(angle), y: 300 + ry * sin(angle)), at: Double(i) * 0.02)
    }.first)
    return b.s.circled(loop, screen: CGRect(x: 0, y: 0, width: 1600, height: 900), display: 1, scale: 1)
  }
  private func settled(_ b: SnapBench) async {
    for picture in b.s.pictures { _ = await picture.value }
  }
  private func files(_ shots: [Shot]) -> [String] { shots.map(\.url.lastPathComponent) }

  @Test func theSameThingOnAnUnchangedScreenIsOnePicture() async throws {
    let screen = Screen(), b = try bench(screen), s = b.s
    defer { b.end() }
    s.agentGesture(.lock)
    try await run(b) { s.elapsed > 0.3 }
    #expect(try circle(b, 300) == 1)
    await settled(b)
    for x in [310.0, 295, 305] {
      #expect(try circle(b, x) == 1)
      await settled(b)
    }
    #expect(s.captured.map(\.number) == [1] && s.circles == 1)
    // Something small inside it, and then another place.
    #expect(try circle(b, 300, 30, 20) == 2)
    #expect(try circle(b, 900) == 3)
    await settled(b)
    let shots = await s.collectPictures()
    #expect(shots.map(\.number) == [1, 2, 3] && shots[0].again.count == 3)
    #expect(files(shots) == ["1.png", "2.png", "3.png"])
    s.discard()
  }
  @Test func aChangedScreenIsANewPicture() async throws {
    let screen = Screen(), b = try bench(screen), s = b.s
    defer { b.end() }
    s.agentGesture(.lock)
    try await run(b) { s.elapsed > 0.3 }
    #expect(try circle(b, 300) == 1)
    await settled(b)
    screen.gray = 0.9
    // The ring cannot know yet.
    #expect(try circle(b, 300) == 1)
    await settled(b)
    #expect(s.captured.map(\.number) == [1, 2] && s.circles == 2)
    #expect(try circle(b, 300) == 2)
    await settled(b)
    #expect(await s.collectPictures().map(\.number) == [1, 2])
    s.discard()
  }
  @Test func aCircleThatReachesFurtherReplacesThePicture() async throws {
    let screen = Screen(), b = try bench(screen), s = b.s
    defer { b.end() }
    s.agentGesture(.lock)
    try await run(b) { s.elapsed > 0.3 }
    #expect(try circle(b, 500, 200, 120) == 1)
    await settled(b)
    #expect(try circle(b, 500, 270, 165) == 1)
    await settled(b)
    let shots = await s.collectPictures()
    #expect(shots.map(\.number) == [1] && s.captured.count == 1)
    let image = try #require(NSBitmapImageRep(data: try Data(contentsOf: shots[0].url)))
    // The first one was about 496 wide.
    #expect(image.pixelsWide > 600)
    s.discard()
  }
  /// A later circle already had a number when the repeat turned out to be one.
  @Test func mergingLeavesNoGap() async throws {
    let screen = Screen(), b = try bench(screen), s = b.s
    defer { b.end() }
    s.agentGesture(.lock)
    try await run(b) { s.elapsed > 0.3 }
    #expect(try circle(b, 300) == 1)
    #expect(try circle(b, 305) == 1)
    #expect(try circle(b, 900) == 3)
    await settled(b)
    #expect(s.captured.map(\.number) == [1, 3])
    let shots = await s.collectPictures()
    #expect(shots.map(\.number) == [1, 2])
    s.putOnShelf("this and that", words: [], shots: shots)
    let shelf = try #require(s.shelf)
    #expect(PromptText.markers(in: shelf.text).map(\.number).sorted() == [1, 2])
    #expect(files(shelf.shots) == ["1.png", "2.png"])
    #expect(shelf.shots.allSatisfy { Files.fm.fileExists(atPath: $0.url.path) })
    s.discard()
  }
  @Test func aDraftKeepsEveryTimeItWasCircled() async throws {
    let screen = Screen(), b = try bench(screen), s = b.s
    defer { b.end() }
    s.agentGesture(.lock)
    try await run(b) { s.elapsed > 1 }
    #expect(try circle(b, 300) == 1)
    #expect(try circle(b, 305) == 1)
    #expect(try circle(b, 900) == 3)
    await settled(b)
    // What a crash would find.
    let record = try #require(s.file.flatMap { TakeRecord.read(beside: $0) })
    #expect(record.pictures.map(\.number).sorted() == [1, 2])
    #expect(record.pictures.first { $0.number == 1 }?.again?.count == 1)
    try await run(b) { s.elapsed > 3.2 }
    s.act(.cancel)
    s.saveDraft()
    try await b.until { s.drafts.drafts.first?.pictures.count == 2 }
    let draft = try #require(s.drafts.drafts.first)
    #expect(draft.pictures.map(\.number) == [1, 2] && draft.pictures[0].again?.count == 1)
    #expect(draft.pictures.allSatisfy { Files.fm.fileExists(atPath: s.drafts.picture($0.number, draft).path) })
  }
}
