import AVFoundation
import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// Nothing a person recorded may disappear without being asked for.
@MainActor struct DraftTests {
  static let speech = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Verification/Audio/1089-134686-0000.wav")
  private func bench() throws -> SnapBench {
    let b = SnapBench()
    try Files.dir(b.folder.appendingPathComponent("Temporary"))
    b.s.shelfFolder.root = b.folder.appendingPathComponent("shelf")
    b.s.recorder.fixtureInput = Self.speech
    b.s.ready = true
    return b
  }
  private func temporary(_ b: SnapBench) throws -> [String] {
    try Files.fm.contentsOfDirectory(atPath: b.folder.appendingPathComponent("Temporary").path)
  }
  /// Runs the clock of the app, which only a launched one does by itself.
  private func run(_ b: SnapBench, _ limit: Double = 12, until done: () -> Bool) async throws {
    let end = b.s.uptime + limit
    while !done(), b.s.uptime < end {
      b.s.tick(interactive: false)
      try await Task.sleep(nanoseconds: 30_000_000)
    }
    #expect(done())
  }
  private func record(_ b: SnapBench, _ seconds: Double = 3.2) async throws {
    b.s.act(.lock)
    try await run(b) { b.s.elapsed > seconds }
  }
  private func tone(_ url: URL, seconds: Double) throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let frames = AVAudioFrameCount(seconds * 16_000)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
    buffer.frameLength = frames
    for i in 0..<Int(frames) { buffer.floatChannelData![0][i] = Float(sin(Double(i) / 6) * 0.3) }
    try AVAudioFile(
      forWriting: url,
      settings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
      ]
    ).write(from: buffer)
  }

  @Test func aCancelledRecordingAsksAndThenWaitsInDrafts() async throws {
    let b = try bench()
    defer { b.end() }
    try await record(b)
    b.s.act(.cancel)
    #expect(b.s.cancelling && WidgetSize.shows(b.s) == .cancelling && b.s.keepTitle == "Keep going")
    let asked = b.s.uptime
    try await run(b) { b.s.phase == .idle }
    #expect(b.s.uptime - asked > 4.8 && b.s.uptime - asked < 6)
    let draft = try #require(b.s.drafts.drafts.first)
    #expect(draft.kind == .speech && draft.reason == .cancelled && draft.seconds > 3)
    #expect(b.s.receipt == Studio.drafted && WidgetSize.shows(b.s) == .drafted)
    #expect(abs(DraftSound.seconds(b.s.drafts.file(draft)) - draft.seconds) < 0.05)
    #expect(try temporary(b).isEmpty)
    // Another launch finds it again.
    #expect(DraftStore(root: b.s.drafts.root).drafts == [draft])
    await b.s.shutdown()
    #expect(b.s.drafts.drafts.count == 1)
  }
  @Test func theAnswerDecides() async throws {
    let b = try bench()
    defer { b.end() }
    try await record(b)
    b.s.act(.cancel)
    b.s.keep()
    #expect(b.s.phase == .recording && b.s.drafts.drafts.isEmpty)
    b.s.act(.cancel)
    b.s.discard()
    #expect(b.s.phase == .idle && b.s.drafts.drafts.isEmpty && b.s.receipt == "Cancelled")
    #expect(try temporary(b).isEmpty && WidgetSize.shows(b.s) == .receipt)

    // A new recording during the question does not cost the old one.
    try await record(b)
    b.s.act(.cancel)
    b.s.act(.toggle)
    #expect(b.s.phase == .recording && !b.s.cancelling && b.s.drafts.drafts.count == 1)
    // A slip of the finger is not worth a draft.
    b.s.act(.cancel)
    #expect(b.s.phase == .idle && b.s.drafts.drafts.count == 1)
  }
  @Test func aLostMicrophoneAndQuittingLoseNothing() async throws {
    let b = try bench()
    defer { b.end() }
    try await record(b)
    b.s.failRecording("Gone")
    #expect(b.s.cancelling && b.s.keepTitle == "Use it")
    b.s.saveDraft()
    #expect(b.s.drafts.drafts.first?.reason == .interrupted)
    #expect(b.s.receipt == "Recording interrupted" && WidgetSize.shows(b.s) == .drafted)
    try await record(b)
    await b.s.shutdown()
    #expect(b.s.drafts.drafts.count == 2 && b.s.drafts.drafts.first?.reason == .leftOpen)
    #expect(try temporary(b).isEmpty)
  }
  /// Highlighting that found nothing leaves an ordinary dictation, also when it is cancelled.
  @Test func aCancelledTakeWithNothingCircledIsSpeech() async throws {
    let b = try bench()
    defer { b.end() }
    let s = b.s
    s.keys.phase = { [unowned s] in s.phase }
    b.s.act(.lock)
    b.s.holdHighlight()
    try await run(b) { b.s.elapsed > 3.2 }
    #expect(!b.s.agentTake && b.s.pointerLine == .drawn)
    b.s.act(.cancel)
    #expect(b.s.cancelling && b.s.pointerLine == .gone && b.s.hintedKey == nil)
    b.s.saveDraft()
    try await b.until { b.s.drafts.drafts.count == 1 }
    #expect(b.s.drafts.drafts.first?.kind == .speech && !b.s.agentTake)
  }
  @Test func aMagicCaptureKeepsItsPictures() async throws {
    let b = try bench()
    defer { b.end() }
    b.s.takePicture = { _ in snapImage() }
    b.s.agentGesture(.lock)
    try await run(b) { b.s.elapsed > 1 }
    var finder = LoopFinder()
    let loop = try #require((0...40).compactMap { i -> LoopFinder.Loop? in
      let angle = Double(i) / 40 * 2.1 * .pi
      return finder.add(
        CGPoint(x: 300 + 70 * cos(angle), y: 300 + 45 * sin(angle)), at: Double(i) * 0.02)
    }.first)
    let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
    #expect(b.s.circled(loop, screen: screen, display: 1, scale: 1) == 1)
    #expect(b.s.circled(loop, screen: screen, display: 1, scale: 1) == 2)
    try await run(b) { b.s.elapsed > 3.2 }
    b.s.act(.cancel)
    b.s.saveDraft()
    try await b.until { b.s.drafts.drafts.first?.pictures.count == 2 }
    let draft = try #require(b.s.drafts.drafts.first)
    #expect(draft.kind == .magic && draft.pictures.map(\.number) == [1, 2])
    #expect(b.s.drafts.thumbnail(draft) != nil && !b.s.agentTake && b.s.circles == 0)
    try await b.until {
      ((try? Files.fm.contentsOfDirectory(atPath: b.s.shelfFolder.root.path)) ?? []).isEmpty
    }
    // Discard still removes the pictures.
    b.s.agentGesture(.lock)
    try await run(b) { b.s.elapsed > 3.2 }
    _ = b.s.circled(loop, screen: screen, display: 1, scale: 1)
    b.s.act(.cancel)
    b.s.discard()
    try await b.until {
      ((try? Files.fm.contentsOfDirectory(atPath: b.s.shelfFolder.root.path)) ?? []).isEmpty
    }
    #expect(b.s.drafts.drafts.count == 1)
  }
  /// A crash leaves a file whose header was never finished.
  @Test func aCrashedRecordingIsRescued() throws {
    let b = try bench()
    defer { b.end() }
    let folder = b.folder.appendingPathComponent("Temporary")
    let whole = b.folder.appendingPathComponent("whole.wav")
    try tone(whole, seconds: 5)
    var bytes = try Data(contentsOf: whole)
    let mark = try #require(bytes.range(of: Data("data".utf8)))
    bytes.replaceSubrange(mark.upperBound..<mark.upperBound + 4, with: [0, 0, 0, 0])
    bytes.replaceSubrange(4..<8, with: [0, 0, 0, 0])
    let left = folder.appendingPathComponent("left.wav")
    try bytes.write(to: left)
    #expect(DraftSound.seconds(left) < 1)
    try tone(folder.appendingPathComponent("short.wav"), seconds: 2)
    try Data("not audio".utf8).write(to: folder.appendingPathComponent("broken.wav"))
    b.s.rescueLeftovers()
    #expect(b.s.drafts.drafts.count == 1 && b.s.drafts.drafts.first?.reason == .leftOpen)
    let draft = try #require(b.s.drafts.drafts.first)
    #expect(abs(draft.seconds - 5) < 0.01)
    #expect(try temporary(b).isEmpty)
    #expect(b.s.drafts.levels(draft).count == DraftStore.bars && b.s.drafts.levels(draft)[20] > 0.5)
  }
  /// What AVAudioFile has on disk while it is still being written, as a crash would leave it.
  @Test func aFileThatIsStillOpenCanBeRepaired() throws {
    let b = try bench()
    defer { b.end() }
    let source = try AVAudioFile(forReading: Self.speech)
    let open = b.folder.appendingPathComponent("open.wav"), crashed = b.folder.appendingPathComponent("crashed.wav")
    let writer = try AVAudioFile(
      forWriting: open,
      settings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: source.processingFormat.sampleRate,
        AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
      ])
    let buffer = try #require(
      AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 1024))
    while source.framePosition < source.length, (try? source.read(into: buffer)) != nil {
      try writer.write(from: buffer)
    }
    try Files.fm.copyItem(at: open, to: crashed)
    DraftSound.repair(crashed)
    let seconds = Double(source.length) / source.processingFormat.sampleRate
    #expect(abs(DraftSound.seconds(crashed) - seconds) < 0.5)
    _ = writer.length
  }
  @Test func draftsAreGoneAfterAWeekAndWhenAsked() throws {
    let b = try bench()
    defer { b.end() }
    for (index, days) in [1.0, 6.9, 7.1].enumerated() {
      let file = b.folder.appendingPathComponent("\(index).wav")
      try tone(file, seconds: 3)
      try b.s.drafts.add(
        Draft(kind: .speech, reason: .cancelled, made: Date(timeIntervalSinceNow: -days * 86_400), seconds: 3),
        moving: file)
    }
    b.s.drafts.removeOld()
    #expect(b.s.drafts.drafts.count == 2)
    #expect(StorageUsage.measure(root: b.folder, resources: b.folder).drafts > 0)
    b.s.remove(.allDrafts)
    #expect(b.s.drafts.drafts.isEmpty)
    #expect(try Files.fm.contentsOfDirectory(atPath: b.s.drafts.root.path).isEmpty)
    // One that cannot be moved leaves nothing half done behind.
    #expect(throws: (any Error).self) {
      try b.s.drafts.add(
        Draft(kind: .speech, reason: .failed, seconds: 4), moving: b.folder.appendingPathComponent("none.wav"))
    }
    #expect(try Files.fm.contentsOfDirectory(atPath: b.s.drafts.root.path).isEmpty)
  }

  // MARK: Video

  private func film(_ b: SnapBench) async throws {
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    b.s.snapStarted = b.s.uptime - 4
  }
  @Test func aCancelledVideoAsksToo() async throws {
    let b = try bench()
    defer { b.end() }
    try await film(b)
    b.s.cancelSnap()
    #expect(b.s.snapAsks && b.film.stopped == 0 && WidgetSize.shows(b.s) == .cancelling)
    b.s.keep()
    #expect(!b.s.snapAsks && b.s.snapState == .filming && WidgetSize.shows(b.s) == .filming)
    // No answer.
    b.s.cancelSnap()
    try await run(b) { b.s.snapState == .off }
    let draft = try #require(b.s.drafts.drafts.first)
    #expect(draft.kind == .video && draft.seconds > 8 && b.s.receipt == Studio.drafted)
    #expect(b.s.snaps.snaps.isEmpty && b.s.shownSnap == nil && !b.s.snapAsks)
    // Saving it makes it an ordinary snap.
    b.s.salvage(draft)
    #expect(b.s.drafts.drafts.isEmpty && b.s.snaps.snaps.count == 1)
    #expect(b.s.shownSnap?.kind == .video)

    try await film(b)
    b.s.cancelSnap()
    b.s.discard()
    try await b.until { b.s.receipt == Studio.tossed }
    #expect(b.s.drafts.drafts.isEmpty && b.s.snaps.snaps.count == 1)
    // The record keys finish the video, whatever was asked.
    try await film(b)
    b.s.cancelSnap()
    b.s.record()
    try await b.until { b.s.shownSnap != nil }
    #expect(b.s.snaps.snaps.count == 2 && !b.s.snapAsks)
    // Quitting during the question.
    try await film(b)
    b.s.cancelSnap()
    await b.s.shutdown()
    #expect(b.s.drafts.drafts.count == 1 && b.s.snaps.snaps.count == 2)
  }

  // MARK: Looks

  @Test func theQuestionFitsItsPanel() throws {
    let b = try bench()
    defer { b.end() }
    b.s.snapAsks = true
    #expect(b.s.keepTitle == "Keep going")
    let host = NSHostingView(rootView: SavePill(s: b.s))
    #expect(abs(host.fittingSize.width + 8 - WidgetSize.of(b.s).width) < 1)
    #expect(host.fittingSize.height <= WidgetSize.of(b.s).height)
  }
  /// Pictures of every view with drafts in it. A `sample.mp4` in the folder stands in for a video.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func pictures() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"]!)
    try Files.fm.createDirectory(at: folder, withIntermediateDirectories: true)
    func save(_ view: some View, _ name: String, dark: Bool = true, size: NSSize? = nil) async throws {
      let host = NSHostingView(rootView: view)
      let window = NSWindow(
        contentRect: NSRect(x: -5000, y: -5000, width: 10, height: 10), styleMask: .borderless,
        backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.alphaValue = 0
      window.contentView = host
      window.setContentSize(size ?? host.fittingSize)
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(nanoseconds: 300_000_000)
      let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: image)
      try image.representation(using: .png, properties: [:])?.write(
        to: folder.appendingPathComponent(name + ".png"))
      window.close()
    }
    func widget(_ name: String) async throws {
      try await save(
        ZStack {
          Color(white: 0.55)
          Indicator(s: s)
        }, name, size: WidgetSize.of(s))
    }
    s.snapAsks = true
    s.cancelFraction = 0.45
    try await widget("30-save-this")
    // The picture in the README: twice the size, on nothing.
    try await WindowScene.save(
      SavePill(s: s).environment(\.colorScheme, .dark).foregroundStyle(.white), "save-this", WidgetSize.of(s))
    s.snapAsks = false
    s.toast(Studio.drafted, "tray.and.arrow.down")
    s.offerDrafts()
    try await widget("31-drafted")
    s.toast("No speech heard · Studio Display Microphone", "mic.slash")
    s.offerDrafts()
    try await widget("32-no-speech")
    let usage = UsageMonitor()
    try await save(TrayView(s: s, usage: usage, showsDrafts: true, scrolls: false, close: { _ in }), "33-tray-no-drafts")

    let video = folder.appendingPathComponent("sample.mp4")
    let reasons: [(Draft.Kind, Draft.Reason, Double, Double)] = [
      (.speech, .noWords, 74, 60), (.magic, .cancelled, 12, 5000), (.video, .cancelled, 9, 90_000),
      (.speech, .leftOpen, 640, 200_000),
    ]
    for (kind, reason, seconds, ago) in reasons {
      let copy = b.folder.appendingPathComponent(UUID().uuidString)
      if kind == .video {
        guard Files.fm.fileExists(atPath: video.path) else { continue }
        try Files.fm.copyItem(at: video, to: copy)
      } else {
        try Files.fm.copyItem(at: Self.speech, to: copy)
      }
      let draft = Draft(
        kind: kind, reason: reason, made: Date(timeIntervalSinceNow: -ago), seconds: seconds)
      try s.drafts.add(draft, moving: copy)
      if kind == .magic {
        let shots = try (1...2).map { number in
          let url = b.folder.appendingPathComponent("\(number).png")
          try ScreenPicture.save(snapImage(400, 260), to: url)
          return Shot(number: number, url: url, start: 0, end: 1, thumbnail: NSImage())
        }
        s.drafts.add(shots, to: draft.id, from: b.folder)
      }
    }
    try await save(TrayView(s: s, usage: usage, scrolls: false, close: { _ in }), "34-tray")
    try await save(TrayView(s: s, usage: usage, showsDrafts: true, scrolls: false, close: { _ in }), "35-tray-drafts")
    s.page = .drafts
    try await save(StudioView(s: s), "36-page", dark: false, size: NSSize(width: 930, height: 760))
  }

  // MARK: With the real models

  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_TEST_APP"] != nil))
  func draftsBecomeWordsAndPrompts() async throws {
    _ = NSApplication.shared
    let app = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OPENCAPTURE_TEST_APP"]!)
    let folder = Files.fm.temporaryDirectory.appendingPathComponent("OpenCapture-drafts-" + UUID().uuidString)
    let board = NSPasteboard(name: .init("OpenCapture-drafts-" + UUID().uuidString))
    defer {
      board.releaseGlobally()
      try? Files.fm.removeItem(at: folder)
    }
    let s = Studio(root: folder, resources: app.appendingPathComponent("Contents/Resources"))
    s.clipboard = Clipboard(board)
    s.promptBoard = board
    s.promptTarget = { nil }
    s.shelfFolder.root = folder.appendingPathComponent("shelf")
    s.destinationProvider = {
      Testing.Issue.record("A draft must not be typed into the app in front.")
      return nil
    }
    s.launch(interactive: false)
    func wait(_ limit: Double = 20, _ done: () -> Bool) async throws {
      let end = s.uptime + limit
      while !done(), s.uptime < end { try await Task.sleep(nanoseconds: 30_000_000) }
      #expect(done(), "\(s.message) \(s.receipt)")
    }
    try await wait(120) { s.ready }
    func add(_ kind: Draft.Kind, _ from: URL, _ seconds: Double) throws -> Draft {
      let copy = folder.appendingPathComponent(UUID().uuidString + ".wav")
      try Files.fm.copyItem(at: from, to: copy)
      let draft = Draft(kind: kind, reason: .cancelled, seconds: seconds, app: "Mail")
      try s.drafts.add(draft, moving: copy)
      return draft
    }
    // Words, once they are in the history.
    s.salvage(try add(.speech, Self.speech, 10))
    #expect(s.phase == .transcribing && s.drafts.drafts.count == 1)
    try await wait { s.phase == .idle }
    #expect(s.drafts.drafts.isEmpty && s.library.entries.count == 1)
    #expect(s.library.entries.first?.application == "Mail" && !s.previewText.isEmpty)
    #expect(board.string(forType: .string) == s.library.entries.first?.text)

    // Cancelling halfway leaves the draft alone and asks nothing.
    let kept = try add(.speech, Self.speech, 10)
    s.salvage(kept)
    s.act(.cancel)
    #expect(s.phase == .idle && !s.cancelling && s.drafts.drafts == [kept])
    #expect(s.receipt == "Still in Drafts")
    s.drafts.delete(kept)

    // A prompt, with its pictures.
    let magic = try add(.magic, Self.speech, 10)
    let shot = folder.appendingPathComponent("shot.png")
    try ScreenPicture.save(snapImage(), to: shot)
    s.drafts.add([Shot(number: 1, url: shot, start: 1, end: 1.5, thumbnail: NSImage())], to: magic.id, from: folder)
    s.salvage(try #require(s.drafts.drafts.first))
    try await wait { s.phase == .idle }
    #expect(s.drafts.drafts.isEmpty && s.shelf?.shots.count == 1 && s.showsShelf)
    #expect(s.shelf?.shots.first.map { Files.fm.fileExists(atPath: $0.url.path) } == true)
    #expect(s.shelf?.text.contains("[image 1]") == true)
    s.clearShelf()

    // Silence and a file that cannot be read stay drafts.
    let silent = folder.appendingPathComponent("silent.wav"), broken = folder.appendingPathComponent("broken.wav")
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 64_000))
    buffer.frameLength = 64_000
    do { try AVAudioFile(forWriting: silent, settings: format.settings).write(from: buffer) }
    try Data("not audio".utf8).write(to: broken)
    for (file, says) in [(silent, "No words in this draft"), (broken, "Couldn't transcribe this draft")] {
      let draft = try add(.speech, file, 4)
      s.salvage(draft)
      try await wait { s.phase == .idle }
      #expect(s.drafts.drafts == [draft] && s.receipt == says && !s.cancelling)
      s.drafts.delete(draft)
    }
    // A long take without words is what started all this.
    try s.runFixture(silent, duration: 4)
    try await wait { s.phase == .idle }
    #expect(s.drafts.drafts.first?.reason == .noWords && s.receipt.hasPrefix("No speech heard"))
    #expect(WidgetSize.shows(s) == .drafted)
    let left = try Files.fm.contentsOfDirectory(atPath: folder.appendingPathComponent("Temporary").path)
    #expect(left.isEmpty)
    await s.shutdown()
  }
}
