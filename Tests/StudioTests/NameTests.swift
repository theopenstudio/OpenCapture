import AVFoundation
import AppKit
import DictationCore
import Testing

@testable import Studio

/// White, with a large heading and smaller text.
func titledPage(_ heading: String) -> CGImage {
  let size = CGSize(width: 900, height: 500)
  let c = CGContext(
    data: nil, width: 900, height: 500, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.setFillColor(.white)
  c.fill(CGRect(origin: .zero, size: size))
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
  func draw(_ text: String, _ points: CGFloat, _ y: CGFloat) {
    (text as NSString).draw(
      at: CGPoint(x: 60, y: y),
      withAttributes: [.font: NSFont.systemFont(ofSize: points, weight: .bold), .foregroundColor: NSColor.black])
  }
  draw(heading, 56, 320)
  draw("some smaller words underneath the heading", 24, 220)
  NSGraphicsContext.restoreGraphicsState()
  return c.makeImage()!
}
/// Every capture has a name, the person's wins, and no file is touched.
@MainActor struct NameTests {
  private func entry(_ text: String) -> Entry {
    Entry(
      raw: text, clean: text, model: "", mode: .light, profile: .standard, application: "",
      seconds: 4, asrSeconds: 0, cleanSeconds: 0, dictionary: [], instruction: "")
  }
  /// Ten frames a second. The first five show one heading, the rest another.
  private func film(_ url: URL) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 900, AVVideoHeightKey: 500])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
    writer.add(input)
    #expect(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    let early = titledPage("Starting soon"), later = titledPage("Budget review")
    for frame in 0..<45 {
      var buffer: CVPixelBuffer?
      CVPixelBufferCreate(nil, 900, 500, kCVPixelFormatType_32BGRA, nil, &buffer)
      let made = try #require(buffer)
      CVPixelBufferLockBaseAddress(made, [])
      let c = try #require(
        CGContext(
          data: CVPixelBufferGetBaseAddress(made), width: 900, height: 500, bitsPerComponent: 8,
          bytesPerRow: CVPixelBufferGetBytesPerRow(made), space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
      c.draw(frame < 5 ? early : later, in: CGRect(x: 0, y: 0, width: 900, height: 500))
      CVPixelBufferUnlockBaseAddress(made, [])
      while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
      adaptor.append(made, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
    }
    input.markAsFinished()
    await writer.finishWriting()
    #expect(writer.status == .completed)
  }
  private func settle(_ names: CaptureNames) async {
    await names.worker?.value
  }

  @Test(.disabled(if: onGitHub, "Accurate text recognition fails on GitHub's virtual Mac"))
  func picturesAndVideosAreNamedFromTheirText() async throws {
    let b = SnapBench()
    defer { b.end() }
    let picture = try b.s.snaps.add(titledPage("Quarterly revenue"))
    let blank = try b.s.snaps.add(snapImage(200, 100))
    let url = try b.s.snaps.newFile(.video)
    try await film(url)
    let video = try b.s.snaps.added(url)
    let items = [picture, blank, video].map(Capture.snap)
    let bytes = try Data(contentsOf: picture.url)
    let time = picture.made.formatted(date: .omitted, time: .shortened)
    #expect(b.s.names.name(items[0]) == "Picture, \(time)")
    b.s.names.read(items)
    await settle(b.s.names)
    #expect(b.s.names.name(items[0]) == "Quarterly revenue")
    #expect(b.s.names.name(items[1]).hasPrefix("Picture, "))
    // One early frame, not the first.
    #expect(b.s.names.name(items[2]) == "Budget review")
    // The same file in the same place, and known to another launch.
    #expect(try Data(contentsOf: picture.url) == bytes)
    #expect(CaptureNames(root: b.folder).name(items[0]) == "Quarterly revenue")
    #expect(DriveList.fits(items[0], "quarterly", names: b.s.names.searchable(items[0])))
  }

  @Test func eachFileIsReadOnceOneAtATimeAndNeverWhileRecording() async throws {
    final class Seen: @unchecked Sendable {
      let lock = NSLock()
      var files = [String](), inside = 0, most = 0
      func enter(_ name: String) { lock.withLock { files.append(name); inside += 1; most = max(most, inside) } }
      func leave() { lock.withLock { inside -= 1 } }
    }
    let b = SnapBench()
    defer { b.end() }
    let seen = Seen()
    let names = b.s.names
    names.reader = { url, _ in
      seen.enter(url.lastPathComponent)
      try await Task.sleep(nanoseconds: 20_000_000)
      seen.leave()
      return url.lastPathComponent.contains("-2") ? "Second" : nil
    }
    let items = try (0..<3).map { _ in Capture.snap(try b.s.snaps.add(snapImage())) }
    b.s.phase = .recording
    names.read(items)
    names.read(items)
    try await Task.sleep(nanoseconds: 100_000_000)
    #expect(seen.files.isEmpty)
    b.s.phase = .idle
    await settle(names)
    #expect(seen.files.count == 3 && Set(seen.files).count == 3 && seen.most == 1)
    // Neither the one with a name nor the ones with nothing are read again.
    names.read(items)
    await settle(names)
    CaptureNames(root: b.folder).read(items)
    #expect(seen.files.count == 3)
    b.s.snapState = .filming
    #expect(names.busy())
    b.s.snapState = .off
  }

  @Test func theirNameWinsAndClearingBringsTheAutomaticOneBack() async throws {
    let b = SnapBench()
    defer { b.end() }
    let said = entry("Um, check the slow chart.")
    b.s.library.entries = [said]
    let words = Capture.words(said)
    let snap = try b.s.snaps.add(snapImage())
    let picture = Capture.snap(snap)
    let names = b.s.names
    names.reader = { _, _ in "Read from it" }
    try names.rename(words, to: "  Tuesday\n numbers ")
    try names.rename(picture, to: "The red one")
    names.read([picture])
    await settle(names)
    #expect(names.name(words) == "Tuesday numbers" && names.name(picture) == "The red one")
    #expect(names.addedName(words) == "Tuesday numbers")
    #expect(FileManager.default.fileExists(atPath: snap.url.path) && b.s.snaps.snaps.map(\.id) == [snap.id])
    // Only given names are in the file, which only this person can read.
    let file = b.folder.appendingPathComponent("Names.json")
    #expect(try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file)) == [words.id: "Tuesday numbers"])
    #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
    #expect(CaptureNames(root: b.folder).name(words) == "Tuesday numbers")
    try names.rename(words, to: "")
    try names.rename(picture, to: " ")
    #expect(names.name(words) == "Check the slow chart" && names.name(picture) == "Read from it")
    #expect(names.addedName(words) == nil)
    // Saving the automatic name as it stands chooses nothing.
    try names.rename(words, to: "Check the slow chart")
    #expect(names.givenName(words) == nil)
  }

  @Test func aNameIsGoneWithItsCapture() throws {
    let b = SnapBench()
    defer { b.end() }
    let one = entry("One"), two = entry("Two")
    b.s.library.entries = [one, two]
    b.s.putOnShelf("A prompt", words: [], shots: [])
    let prompt = Capture.prompt(try #require(b.s.shelf), held: true)
    let snap = try b.s.snaps.add(snapImage())
    for item in [.words(one), .words(two), prompt, .snap(snap)] { try b.s.names.rename(item, to: "Mine") }
    func kept() throws -> Set<String> {
      Set(try JSONDecoder().decode(
        [String: String].self, from: Data(contentsOf: b.folder.appendingPathComponent("Names.json"))).keys)
    }
    b.s.remove(.entry(one.id))
    #expect(try kept() == [two.id.uuidString, prompt.id])
    b.s.remove(.prompt(try #require(UUID(uuidString: prompt.id))))
    #expect(try kept() == [two.id.uuidString])
    b.s.remove(.allEntries)
    #expect(try kept().isEmpty)
    // A tossed snap brings its name back with it.
    b.s.tossSnap(snap)
    b.s.undoToss()
    #expect(b.s.names.name(.snap(try #require(b.s.snaps.snaps.first))) == "Mine")
  }

  @Test(.disabled(if: onGitHub, "Accurate text recognition fails on GitHub's virtual Mac"))
  func aMagicCaptureWithoutWordsIsNamedFromItsFirstPicture() async throws {
    let b = SnapBench()
    defer { b.end() }
    let folder = try b.s.shelfFolder.make()
    let url = folder.appendingPathComponent("1.png")
    try ScreenPicture.save(titledPage("Sales dashboard"), to: url)
    let item = Capture.prompt(Shelf(shots: [Shot(number: 1, url: url, start: 0, end: 1)]), held: true)
    #expect(b.s.names.name(item).hasPrefix("Magic Capture, "))
    b.s.names.read([item])
    await settle(b.s.names)
    #expect(b.s.names.name(item) == "Sales dashboard" && b.s.names.addedName(item) == "Sales dashboard")
  }

  @Test func oldDataIsLeftAsItWas() throws {
    let b = SnapBench()
    defer { b.end() }
    let file = b.folder.appendingPathComponent("Names.json")
    try Files.dir(b.folder)
    try Data("not names".utf8).write(to: file)
    let names = CaptureNames(root: b.folder)
    let words = Capture.words(entry("Check the chart"))
    #expect(throws: (any Error).self) { try names.rename(words, to: "New") }
    names.forget([words.id])
    #expect(try String(contentsOf: file, encoding: .utf8) == "not names")
    #expect(names.name(words) == "Check the chart")
  }
}
