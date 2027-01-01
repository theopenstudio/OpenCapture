import AVFoundation
import Accelerate
import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// One recording that goes on, with the screen as something you add and take away.
@MainActor struct EyesTests {
  private func bench(speaks: Bool = true) throws -> SnapBench {
    let b = SnapBench()
    try Files.dir(b.folder.appendingPathComponent("Temporary"))
    b.s.shelfFolder.root = b.folder.appendingPathComponent("shelf")
    b.s.recorder.fixtureInput = DraftTests.speech
    // A small runner can take longer to open a file than a microphone may.
    b.s.recorder.openLimit = 10
    b.s.mic = speaks
    b.s.ready = true
    b.s.takePicture = { _ in snapImage() }
    b.s.pointerScreen = { NSScreen.screens[0] }
    return b
  }
  private func run(_ b: SnapBench, _ limit: Double = 12, line: Int = #line, until done: () -> Bool) async throws {
    let end = b.s.uptime + limit
    while !done(), b.s.uptime < end {
      b.s.tick(interactive: false)
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(done(), "line \(line)")
  }
  /// An ordinary dictation, hands-free.
  private func speak(_ b: SnapBench, _ seconds: Double = 0.2) async throws {
    b.s.act(.lock)
    try await run(b) { b.s.elapsed > seconds }
    #expect(b.s.phase == .recording && !b.s.agentTake && b.s.recordingLocked)
  }
  private func film(_ b: SnapBench) async throws {
    b.s.record()
    #expect(b.s.phase == .idle && b.s.snapState == .filming)
    try await run(b) { b.s.snapFilmRunning && b.s.recorder.elapsed > 0.2 }
  }
  /// Long enough to be a part, without waiting for it.
  private func age(_ s: Studio, _ seconds: Double = 5) { s.snapStarted = s.uptime - seconds }
  private func temporary(_ b: SnapBench) throws -> [String] {
    try Files.fm.contentsOfDirectory(atPath: b.folder.appendingPathComponent("Temporary").path)
  }
  private func exists(_ url: URL?) -> Bool { url.map { Files.fm.fileExists(atPath: $0.path) } ?? false }

  // MARK: The voice is never touched

  /// Where every tenth of a second of a recording lies in what was played, in samples. Away from
  /// the main thread, which the other tests share.
  private func places(_ recording: URL) async throws -> (offsets: [Int], rate: Double) {
    try await Task.detached { try Self.find(recording, in: DraftTests.speech) }.value
  }
  private nonisolated static func samples(_ url: URL, at rate: Double) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let from = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length)))
    try file.read(into: from)
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
    let change = try #require(AVAudioConverter(from: file.processingFormat, to: format))
    let room = UInt32(Double(file.length) * rate / file.fileFormat.sampleRate) + 4096
    let to = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room))
    var given = false
    change.convert(to: to, error: nil) { _, status in
      status.pointee = given ? .endOfStream : .haveData
      defer { given = true }
      return given ? nil : from
    }
    return Array(UnsafeBufferPointer(start: to.floatChannelData![0], count: Int(to.frameLength)))
  }
  private nonisolated static func find(_ recording: URL, in source: URL) throws -> (offsets: [Int], rate: Double) {
    let rate = try AVAudioFile(forReading: recording).fileFormat.sampleRate
    let heard = try samples(recording, at: rate), played = try samples(source, at: rate)
    let block = Int(rate / 10)
    /// How alike the two are there, from -1 to 1.
    func match(_ at: Int, _ offset: Int) -> Float {
      guard at + offset >= 0, at + offset + block <= played.count else { return -1 }
      let a = heard[at..<at + block], b = played[at + offset..<at + offset + block]
      let (x, y) = (vDSP.sumOfSquares(a), vDSP.sumOfSquares(b))
      return x > 0.01 && y > 0.01 ? vDSP.dot(a, b) / (x * y).squareRoot() : -1
    }
    func best(_ at: Int, _ offsets: ClosedRange<Int>) -> (Int, Float) {
      offsets.map { ($0, match(at, $0)) }.max { $0.1 < $1.1 }!
    }
    var offsets = [Int](), last: Int?
    for at in stride(from: 0, to: heard.count - block, by: block) {
      // Once it is found the next one is close by, unless something is missing.
      var found = last.map { best(at, $0 - 2...$0 + 2) } ?? (0, -1)
      if found.1 < 0.95 { found = best(at, last.map { $0 - block...$0 + block } ?? -Int(rate)...Int(rate)) }
      guard found.1 > 0.95 else { continue }  // A pause between words.
      last = found.0
      offsets.append(found.0)
    }
    return (offsets, rate)
  }
  @Test func theVoiceLosesNoSampleWhileTheEyesComeAndGo() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await speak(b)
    var moves = 0
    while moves < 10 {
      let next = s.elapsed + 0.45
      if s.eyesOpen { age(s) }
      s.toggleEyes()
      moves += 1
      try await run(b) { s.elapsed > next }
      #expect(s.eyesOpen == (moves % 2 == 1))
    }
    #expect(s.captured.count == 5 && s.phase == .recording)
    s.act(.cancel)
    s.saveDraft()
    try await b.until { s.drafts.drafts.first?.pictures.count == 5 }
    let (offsets, rate) = try await places(s.drafts.file(try #require(s.drafts.drafts.first)))
    let missing = (offsets.max() ?? 0) - (offsets.min() ?? 0)
    print("EYES VOICE moves \(moves), blocks matched \(offsets.count), rate \(rate), samples missing \(missing)")
    #expect(offsets.count > 20 && missing == 0)
  }
  @Test func theVoiceOfAScreenRecordingGoesOnWithoutAGap() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await film(b)
    try await run(b) { s.recorder.elapsed > 1.5 }
    let before = s.recorder.elapsed
    age(s, 1.5)
    s.closeEyes()
    #expect(s.elapsed >= before)
    try await run(b) { s.elapsed > 4 }
    s.act(.cancel)
    s.saveDraft()
    try await b.until { s.drafts.drafts.first?.pictures.count == 1 }
    let draft = try #require(s.drafts.drafts.first)
    let (offsets, rate) = try await places(s.drafts.file(draft))
    let missing = (offsets.max() ?? 0) - (offsets.min() ?? 0)
    print("EYES SCREEN FIRST blocks matched \(offsets.count), rate \(rate), samples missing \(missing)")
    #expect(offsets.count > 10 && missing == 0 && draft.seconds > 3.9)
  }

  // MARK: Adding and taking away

  @Test func theEyesOpenAndCloseWhileTheVoiceGoesOn() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await speak(b)
    #expect(s.canMoveEyes && !s.eyesOpen && WidgetSize.shows(s) == .recording)
    s.toggleEyes()
    // The pill says so at once, and the panel does not move.
    #expect(s.eyesOpen && s.snapState == .filming && s.phase == .recording && s.captured.count == 1)
    #expect(b.film.safely == 0 && !s.trayShown)
    try await run(b) { s.snapFilmRunning }
    #expect(b.film.safely == 1)
    age(s, 7)
    let before = s.elapsed
    s.toggleEyes()
    #expect(!s.eyesOpen && s.phase == .recording && WidgetSize.shows(s) != .snapping)
    try await run(b) { s.captured.first?.url != nil && s.elapsed > before + 0.2 }
    #expect(s.captured[0].length >= 7 && s.snapState == .off)
    // As often as wanted, and every part is kept in order.
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning }
    age(s)
    s.toggleEyes()
    try await run(b) { s.captured.count == 2 && s.captured[1].url != nil }
    #expect(s.captured.map(\.number) == [1, 2] && s.captured[1].start > s.captured[0].start)
    #expect(await s.collectPictures().map(\.number) == [1, 2])
    #expect(s.snaps.snaps.count == 2 && s.snaps.snaps.allSatisfy { exists($0.url) } && s.shownSnap == nil)
    s.discard()
  }
  @Test func neverOpenedItIsAnOrdinaryDictation() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await speak(b)
    try await run(b) { s.elapsed > 3.2 }
    #expect(b.film.starts == 0 && !s.agentTake && !s.hasCaptures && s.filmVoice == nil)
    s.act(.cancel)
    s.saveDraft()
    #expect(s.drafts.drafts.map(\.kind) == [.speech])
  }
  /// The second tap came right after the first.
  @Test func aGlanceLeavesNothingBehind() async throws {
    for slow in [false, true] {
      let b = try bench(), s = b.s
      defer { b.end() }
      b.film.slow = slow
      try await speak(b)
      s.toggleEyes()
      if !slow { try await run(b) { s.snapFilmRunning } }
      s.toggleEyes()
      #expect(!s.eyesOpen && s.captured.isEmpty)
      try await run(b) { s.snapState == .off && !s.agentTake }
      #expect(s.phase == .recording && s.sessionNote == nil && s.snaps.snaps.isEmpty && !s.hasCaptures)
      #expect(try temporary(b).filter { $0.hasSuffix(".json") }.isEmpty)
      // The next part is the first.
      s.toggleEyes()
      #expect(s.captured.map(\.number) == [1])
      s.discard()
      try await b.until { s.snapState == .off }
    }
  }
  /// The last tap counts, however busy it is.
  @Test func threeQuickTapsLeaveThemOpen() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    b.film.slow = true
    try await speak(b)
    s.toggleEyes()
    s.toggleEyes()
    #expect(s.snapState == .saving && !s.eyesOpen)
    s.toggleEyes()
    #expect(s.snapState == .saving && s.eyesOpen)
    try await run(b) { s.snapFilmRunning && s.snapState == .filming }
    #expect(s.eyesOpen && s.eyesWaiting == nil && b.film.starts == 2 && s.captured.count == 1)
    // And an even number leaves them closed.
    age(s)
    s.toggleEyes()
    s.toggleEyes()
    s.toggleEyes()
    try await run(b) { s.snapState == .off }
    try await Task.sleep(nanoseconds: 100_000_000)
    #expect(!s.eyesOpen && s.snapState == .off && b.film.starts == 2 && s.captured.count == 1)
    s.discard()
  }
  @Test func addedWhileTheMicrophoneIsStillStarting() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    s.recorder.beforeOpening = { Thread.sleep(forTimeInterval: 0.4) }
    s.act(.lock)
    #expect(s.openingMicrophone && s.canMoveEyes)
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning && s.elapsed > 0.2 }
    #expect(s.phase == .recording && s.captured.map(\.start) == [0])
    age(s)
    s.toggleEyes()
    try await run(b) { s.captured.first?.url != nil }
    s.discard()
  }
  /// Finish before the microphone gave anything: the video is all there is, and it is kept.
  @Test func finishedBeforeTheMicrophoneWasOn() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    let microphone = DispatchSemaphore(value: 0)
    s.recorder.beforeOpening = { microphone.wait() }
    defer { microphone.signal() }
    s.act(.lock)
    s.toggleEyes()
    try await b.until { s.snapFilmRunning }
    s.act(.toggle)
    #expect(s.phase == .idle && s.receipt.contains("the video is in the Drive"))
    try await b.until { s.snapState == .off }
    #expect(s.snaps.snaps.count == 1 && exists(s.snaps.snaps.first?.url))
  }
  @Test func finishOrEscapeWhileTheVideoIsStillStarting() async throws {
    for escape in [false, true] {
      let b = try bench(), s = b.s
      defer { b.end() }
      try await speak(b, 3.2)
      b.film.waits = true
      s.toggleEyes()
      #expect(s.snapState == .filming && !s.snapFilmRunning)
      if escape {
        s.act(.cancel)
        #expect(s.cancelling)
        s.saveDraft()
      } else {
        await Task.yield()
        s.settleSession()
      }
      #expect(s.snapState == .saving && !s.eyesOpen)
      b.film.waits = false
      try await b.until { s.snapState == .off && s.snaps.snaps.count == 1 }
      #expect(b.film.stopped == 1)
      if escape {
        try await b.until { s.drafts.drafts.first?.pictures.count == 1 }
      } else {
        #expect(await s.collectPictures().map(\.number) == [1])
        s.discard()
      }
    }
  }

  // MARK: Pause

  @Test func aPauseRestsTheEyesAndTheyOpenAgain() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await speak(b)
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning }
    age(s)
    s.act(.pause)
    #expect(s.phase == .paused && s.eyesOpen && s.snapState == .saving)
    try await run(b) { s.snapState == .off }
    try await Task.sleep(nanoseconds: 80_000_000)
    // Nothing is recorded while it is paused.
    #expect(s.snapState == .off && s.eyesOpen && b.film.starts == 1 && s.captured[0].url != nil)
    s.act(.pause)
    try await run(b) { s.snapFilmRunning }
    #expect(s.phase == .recording && b.film.starts == 2 && s.captured.count == 2)
    // Closed during a pause they stay closed.
    age(s)
    s.act(.pause)
    s.toggleEyes()
    try await run(b) { s.snapState == .off }
    s.act(.pause)
    try await Task.sleep(nanoseconds: 80_000_000)
    #expect(!s.eyesOpen && b.film.starts == 2 && s.phase == .recording)
    // Asked for during a pause they open when it goes on.
    s.act(.pause)
    s.toggleEyes()
    #expect(s.eyesOpen && s.snapState == .off)
    s.act(.pause)
    #expect(s.snapState == .filming && s.eyesWaiting == nil)
    s.discard()
  }
  @Test func thePauseRemembersTheCamera() async throws {
    let b = try bench(), s = b.s, camera = FakeCamera()
    defer { b.end() }
    s.faceSource = camera
    s.cameraAccess = { .authorized }
    s.onFace = { $0 == nil ? nil : 4242 }
    try await speak(b)
    s.record(face: true)
    try await run(b) { s.snapFilmRunning }
    #expect(s.filmsFace)
    age(s)
    s.act(.pause)
    try await run(b) { s.snapState == .off }
    #expect(!s.filmsFace)
    s.act(.pause)
    #expect(s.filmsFace && s.snapState == .filming)
    s.discard()
    try await b.until { s.snapState == .off }
  }

  @Test func theFaceButtonHoldsForTheNextPartOfTheSameRecording() async throws {
    let b = try bench(), s = b.s, camera = FakeCamera()
    defer { b.end() }
    s.faceSource = camera
    s.cameraAccess = { .authorized }
    s.onFace = { $0 == nil ? nil : 4242 }
    try await speak(b)
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning }
    s.toggleFace()
    try await run(b) { s.faceCame }
    age(s)
    s.toggleEyes()
    try await run(b) { s.snapState == .off }
    #expect(!camera.on)
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning && s.faceCame }
    #expect(s.filmsFace && camera.on && b.film.face != nil)
    // Taken out again it stays out, also after a pause and although the shortcut had asked for you.
    s.toggleFace()
    age(s)
    s.act(.pause)
    try await run(b) { s.snapState == .off }
    s.act(.pause)
    try await run(b) { s.snapFilmRunning }
    #expect(!s.filmsFace && !camera.on)
    // The key that asks for your face still does.
    age(s)
    s.toggleEyes()
    try await run(b) { s.snapState == .off }
    s.record(face: true)
    try await run(b) { s.snapFilmRunning && s.faceCame }
    #expect(s.filmsFace && s.library.preferences.snapFace == nil)
    s.discard()
    try await b.until { s.snapState == .off }
    // The next recording starts as the setting says.
    try await speak(b)
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning }
    #expect(!s.filmsFace && !camera.on && s.keptFace == nil)
    s.discard()
    try await b.until { s.snapState == .off }
  }

  // MARK: When something fails

  @Test func aScreenThatDoesNotStartLeavesTheVoiceAlone() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await speak(b)
    b.film.refusesToStart = true
    s.toggleEyes()
    try await run(b) { s.snapState == .off }
    #expect(s.phase == .recording && !s.eyesOpen && s.captured.isEmpty)
    #expect(s.sessionNote == "The screen could not be recorded. Your voice goes on.")
    #expect(s.foldedNote == s.sessionNote)
    try await run(b) { s.elapsed > 3.2 && !s.agentTake }
    s.act(.cancel)
    s.saveDraft()
    #expect(s.drafts.drafts.map(\.kind) == [.speech])
  }
  @Test func aPartThatFailsLeavesTheWordsAndTheOtherParts() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await speak(b)
    for part in 1...3 {
      s.toggleEyes()
      try await run(b) { s.snapFilmRunning }
      age(s)
      b.film.breaks = part == 2
      s.toggleEyes()
      try await run(b) { s.snapState == .off }
    }
    #expect(s.captured.map(\.number) == [1, 3] && s.captured.allSatisfy { exists($0.url) })
    #expect(s.phase == .recording)
    try await run(b) { s.elapsed > 3.2 }
    await s.shutdown()
    let draft = try #require(s.drafts.drafts.first)
    #expect(draft.kind == .magic && draft.pictures.map(\.number) == [1, 3] && draft.seconds > 3)
  }
  /// As when its display is unplugged.
  @Test func aScreenThatStopsByItselfIsKeptAndTheVoiceGoesOn() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await speak(b)
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning }
    age(s)
    b.film.failed?(Issue("The display is gone"))
    #expect(!s.eyesOpen && s.phase == .recording)
    #expect(s.sessionNote == "The screen stopped. Your voice goes on.")
    try await run(b) { s.captured.first?.url != nil }
    // The next one may be on the display that is left.
    s.toggleEyes()
    #expect(s.snapState == .filming)
    s.discard()
  }
  @Test func withoutAnyDisplayTheVoiceGoesOn() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await speak(b)
    s.pointerScreen = { nil }
    s.toggleEyes()
    #expect(!s.eyesOpen && s.phase == .recording && s.sessionNote == "No display to record. Your voice goes on.")
    s.discard()
  }
  @Test func withoutScreenRecordingTheVoiceGoesOnAndItSaysSo() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    var asked = [String]()
    s.askPermission = { asked.append($0) }
    s.screenAllowed = { false }
    try await speak(b)
    for way in [{ s.toggleEyes() }, { s.record() }, { s.record(face: true) }] {
      s.sessionNote = nil
      way()
      #expect(s.sessionNote == "The screen needs Screen Recording. Your voice goes on.")
      #expect(!s.eyesOpen && s.phase == .recording && b.film.starts == 0 && !s.agentTake)
    }
    #expect(asked == Array(repeating: "Screen Recording", count: 3))
    s.discard()
  }

  // MARK: A recording that began with Screen

  @Test func closingTheEyesOfAScreenRecordingKeepsTheVoice() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await film(b)
    #expect(s.canMoveEyes && WidgetSize.shows(s) == .filming)
    age(s, 9)
    s.toggleEyes()
    #expect(!s.eyesOpen && s.phase == .recording && s.recordingLocked && s.elapsed > 0.2)
    try #require(s.captured.map(\.start) == [0] && s.canMoveEyes)
    try await run(b) { s.captured[0].url != nil && s.elapsed > 0.8 }
    #expect(s.captured[0].length >= 9 && s.shownSnap == nil)
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning }
    age(s)
    s.toggleEyes()
    try await run(b) { s.captured.count == 2 && s.captured[1].url != nil && s.elapsed > 3.2 }
    s.act(.cancel)
    #expect(s.cancelling)
    s.saveDraft()
    try await b.until { s.drafts.drafts.first?.pictures.count == 2 }
    #expect(s.drafts.drafts.first?.kind == .magic && s.snaps.snaps.count == 2)
    #expect(try temporary(b).isEmpty)
  }
  @Test func picturesTakenInAVideoStayWhenItGoesOnAsSpeech() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await film(b)
    s.pictureWhileFilming()
    try await b.until { s.snaps.snaps.count == 1 }
    // The second one is still being taken when the eyes close, and the third one fails.
    var asked = 0, waits = true
    s.snapPicture = { _, _ in
      asked += 1
      let bad = asked == 2
      while waits { try await Task.sleep(nanoseconds: 5_000_000) }
      if bad { throw Issue("No") }
      return snapImage()
    }
    for number in 1...2 {
      s.pictureWhileFilming()
      try await b.until { asked == number }
    }
    age(s)
    s.toggleEyes()
    #expect(s.phase == .recording && s.filmPictures.count == 2)
    waits = false
    try await run(b) { s.filmPictures.isEmpty && s.captured.first?.url != nil && s.elapsed > 3.2 }
    #expect(s.snaps.snaps.filter { $0.kind == .picture }.count == 2)
    #expect(s.sessionNote == "Couldn't save the picture" && s.phase == .recording)
    s.act(.cancel)
    s.saveDraft()
    try await b.until { s.drafts.drafts.first?.pictures.count == 3 }
    // The two pictures and the video, each once, with their files.
    #expect(s.snaps.snaps.count == 3)
    #expect(s.snaps.snaps.allSatisfy { Files.fm.fileExists(atPath: $0.url.path) })
  }
  @Test func openFromBeginningToEndItIsAScreenVideo() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await film(b)
    age(s)
    s.record()
    #expect(s.snapState == .saving && s.phase == .idle)
    try await b.until { s.shownSnap != nil }
    #expect(s.shownSnap?.kind == .video && s.receipt == "Copied to clipboard" && s.shelf == nil)
    #expect(try temporary(b).isEmpty && s.filmVoice == nil && s.drafts.drafts.isEmpty)
  }
  @Test func aScreenRecordingWithoutSoundHasNoVoiceToGoOnWith() async throws {
    let b = try bench(speaks: false), s = b.s
    defer { b.end() }
    s.record()
    try await b.until { s.snapFilmRunning }
    #expect(!s.canMoveEyes && s.filmVoice == nil)
    age(s)
    s.closeEyes()
    try await b.until { s.shownSnap?.kind == .video }
    #expect(s.phase == .idle)
  }
  @Test func normalSpeechPasteIncludesTheFinishedScreenVideo() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    s.library.preferences.mode = .verbatim
    s.listen = { _ in ("Look at this screen", [SpokenWord("Look at this screen", 0, 1)]) }
    let target = FakeTarget("com.t3tools.t3code", b.board)
    s.promptTarget = { target }
    try await speak(b, 0.4)
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning }
    age(s)
    s.toggleEyes()
    try await run(b) { s.captured.first?.url != nil }
    let movie = try #require(s.captured.first?.url)
    s.finish()
    try await run(b) { target.got.count == 2 && !s.pasting }
    #expect(target.got.first?.contains("Look at this screen") == true)
    #expect(target.got.last == "file " + movie.lastPathComponent)
  }
  @Test func aMicrophoneThatFailsLeavesTheVideoAlone() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await film(b)
    s.failRecording("Gone")
    #expect(!s.canMoveEyes && s.snapState == .filming && s.phase == .idle)
    age(s)
    s.record()
    try await b.until { s.shownSnap?.kind == .video }
  }
  @Test func aScreenVideoThatFailsLeavesTheVoiceInDrafts() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await film(b)
    try await run(b) { s.recorder.elapsed > 3.2 }
    b.film.breaks = true
    s.record()
    try await b.until { s.snapState == .off }
    let draft = try #require(s.drafts.drafts.first)
    #expect(draft.kind == .speech && draft.reason == .interrupted && draft.seconds > 3)
    #expect(exists(s.drafts.file(draft)) && s.offersDrafts && s.receipt.contains("your voice is in Drafts"))
    // One that was thrown away stays away.
    s.dismissReceipt()
    b.film.breaks = false
    try await film(b)
    s.dropSnap()
    try await b.until { s.snapState == .off }
    #expect(s.drafts.drafts.count == 1 && s.filmVoice == nil)
    #expect(try temporary(b).isEmpty)
  }

  /// The voice beside the video is thrown away only when the video has it too.
  @Test func aVideoWithoutItsSoundLeavesTheVoiceInDrafts() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    let silent = b.folder.appendingPathComponent("silent.mp4"), queue = DispatchQueue(label: "eyes.silent")
    let movie = try FaceMovie(url: silent, width: 320, height: 180, sound: true, feed: FaceFeed(), queue: queue)
    movie.followsScreen = true
    let image = picture(320, 180) { $0.fill(CGRect(x: 0, y: 0, width: 320, height: 180)) }
    for _ in 0..<5 {
      queue.sync { movie.picture(image) }
      try await Task.sleep(for: .milliseconds(40))
    }
    let error: Error? = await withCheckedContinuation { next in
      queue.async { movie.finish { next.resume(returning: $0) } }
    }
    #expect(error == nil)
    b.film.real = silent
    try await film(b)
    try await run(b) { s.recorder.elapsed > 3.2 }
    s.record()
    try await b.until { s.snapState == .off && !s.drafts.drafts.isEmpty }
    let draft = try #require(s.drafts.drafts.first)
    #expect(draft.kind == .speech && draft.seconds > 3 && exists(s.drafts.file(draft)))
    #expect(s.offersDrafts && s.receipt.contains("no sound") && s.snaps.snaps.count == 1)
    #expect(try temporary(b).isEmpty && s.filmVoice == nil)
  }

  /// The video of a crash cannot be opened, but what was said in it can.
  @Test func aCrashDuringAScreenRecordingLeavesTheVoice() async throws {
    let b = try bench(), s = b.s, next = SnapBench()
    defer { b.end() }
    defer { next.end() }
    try await film(b)
    try await run(b) { s.recorder.elapsed > 4 }
    try Files.dir(next.folder)
    try Files.fm.copyItem(
      at: b.folder.appendingPathComponent("Temporary"), to: next.folder.appendingPathComponent("Temporary"))
    next.s.rescueLeftovers()
    let draft = try #require(next.s.drafts.drafts.first)
    #expect(draft.kind == .speech && draft.reason == .leftOpen && draft.seconds > 3)
    s.dropSnap()
    try await b.until { s.snapState == .off }
  }

  // MARK: The keys

  /// The record keys as the keyboard sends them.
  private func keyboard(_ b: SnapBench) -> (press: (Double) async -> Void, later: (Double) -> Void) {
    let s = b.s, keys = s.keys
    var clock = 1000.0
    s.updateAgentKey()
    keys.now = { clock }
    keys.phase = { s.phase }
    keys.agentTake = { s.agentTake }
    keys.locked = { s.recordingLocked }
    keys.sessionOn = { s.inSession }
    keys.filming = { s.snapState == .filming }
    keys.onRecord = { s.recordPressed(face: $0) }
    keys.onRecordHold = { s.recordHeld($0) }
    let chord = PressShortcut.record.standard
    func settle() async {
      await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }
    let press: (Double) async -> Void = { held in
      _ = keys.route(.flags(chord.mods))
      #expect(keys.route(.down(chord.key!, chord.mods, false)))
      await settle()
      clock += held
      #expect(keys.route(.up(chord.key!)))
      _ = keys.route(.flags(0))
      await settle()
    }
    return (press, { clock += $0 })
  }
  @Test func theScreenKeysAddItAndThenEndEverything() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    s.library.preferences.mode = .verbatim
    s.listen = { _ in ("Hello there", [SpokenWord("Hello", 0, 0.1), SpokenWord("there", 0.1, 0.2)]) }
    let keys = keyboard(b)
    let finish = try #require(s.keys.bindings[.toggle]?.label)
    try await speak(b)
    #expect(s.keysLine == "\(finish) ends the recording")
    await keys.press(0.1)
    #expect(s.eyesOpen && s.phase == .recording)
    try await run(b) { s.snapFilmRunning }
    let record = try #require(s.pressShortcuts[.record]?.label)
    #expect(s.keysLine == "\(record) ends the recording")
    age(s)
    keys.later(5)
    await keys.press(0.1)
    #expect(s.phase != .recording && !s.eyesOpen)
    try await run(b) { s.phase == .idle && s.snapState == .off && (s.shelf ?? s.shownPrompt) != nil }
    // One result with the video in it, and nothing new began.
    #expect((s.shelf ?? s.shownPrompt)?.shots.count == 1 && b.film.starts == 1 && s.snaps.snaps.count == 1)
  }
  @Test func recordShortcutStopsTheVideoWhileTheHighlightKeyIsHeld() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    _ = keyboard(b)
    s.keys.highlightKey = BindingKey(4)
    var pictures = 0
    s.keys.snapKey = BindingKey(2, 19)
    s.keys.onSnap = { pictures += 1 }
    try await film(b)
    age(s)
    _ = s.keys.route(.flags(4))
    #expect(s.keys.highlighting)
    #expect(!s.keys.route(.down(19, 2 | 4, false)))
    #expect(pictures == 0 && s.snapState == .filming)
    _ = s.keys.route(.flags(0))
    _ = s.keys.route(.flags(4))
    let record = try #require(s.pressShortcuts[.record])
    _ = s.keys.route(.flags(record.mods | 4))
    #expect(s.keys.route(.down(record.key!, record.mods | 4, false)))
    try await run(b) { s.snapState == .off && b.film.stopped == 1 }
    #expect(s.snaps.snaps.last?.kind == .video)
    _ = s.keys.route(.up(record.key!))
    _ = s.keys.route(.flags(0))
  }
  /// Held on a voice recording, the screen is there for as long as the keys are.
  @Test func aHoldShowsTheScreenOnlyWhileTheKeysAreDown() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    let keys = keyboard(b)
    try await speak(b)
    await keys.press(3)
    #expect(!s.eyesOpen && s.phase == .recording && s.captured.count == 1)
    s.discard()
    // While you hold to speak as well, after the first moment. Pressed again, all of it ends.
    try await b.until { s.snapState == .off && s.phase == .idle }
    s.gesture(.start)
    try await run(b) { s.elapsed > 0.2 }
    #expect(s.keysLine == "Let go to finish")
    keys.later(5)
    await keys.press(0.1)
    #expect(s.eyesOpen && s.phase == .recording && !s.recordingLocked)
    #expect(s.keysLine == "Let go to finish")
    try await run(b) { s.snapFilmRunning }
    keys.later(5)
    await keys.press(0.1)
    #expect(s.phase != .recording && !s.eyesOpen && b.film.starts == 2)
    s.discard()
  }
  /// However the recording came to have the screen.
  @Test func theRecordKeysEndItInEveryState() async throws {
    for state in ["added", "paused", "saving", "was a video"] {
      let b = try bench(), s = b.s
      defer { b.end() }
      s.library.preferences.mode = .verbatim
      s.listen = { _ in ("Hello there", [SpokenWord("Hello", 0, 0.1), SpokenWord("there", 0.1, 0.2)]) }
      if state == "was a video" {
        try await film(b)
        age(s)
        s.clickEyes()
        try await run(b) { s.captured.first?.url != nil && s.elapsed > 0.8 }
        // The voice alone: the keys add the screen.
        s.record()
        try await run(b) { s.snapFilmRunning }
        age(s)
      } else {
        try await speak(b, 0.4)
        s.toggleEyes()
        try await run(b) { s.snapFilmRunning }
        age(s)
      }
      if state == "paused" { s.act(.pause) }
      if state == "saving" {
        // The part before is still on its way to disk, and the screen already asked for again.
        b.film.waits = true
        s.toggleEyes()
        s.toggleEyes()
        #expect(s.snapState == .saving && s.eyesWaiting != nil)
      }
      #expect(s.eyesOpen, "\(state)")
      let starts = b.film.starts
      s.record()
      #expect(s.phase != .recording && s.phase != .paused && !s.eyesOpen, "\(state)")
      b.film.waits = false
      try await run(b) { s.phase == .idle && s.snapState == .off && (s.shelf ?? s.shownPrompt) != nil }
      let videos = (s.shelf ?? s.shownPrompt)?.shots.count
      #expect(videos == (state == "was a video" ? 2 : 1) && b.film.starts == starts, "\(state)")
    }
  }
  @Test func onlyTheEyesInThePillLeaveTheVoiceGoingAndTheySaySo() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await speak(b)
    s.clickEyes()
    #expect(s.eyesOpen && s.sessionNote == nil)
    try await run(b) { s.snapFilmRunning }
    age(s)
    s.clickEyes()
    #expect(!s.eyesOpen && s.phase == .recording)
    #expect(s.sessionNote == "The screen stopped. Your voice is still recording.")
    #expect(s.foldedNote == s.sessionNote)
    s.discard()
  }
  @Test func aVideoSaysWhichKeysEndIt() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    let keys = keyboard(b)
    #expect(s.keysLine == nil)
    await keys.press(0.1)
    try await run(b) { s.snapFilmRunning }
    let record = try #require(s.pressShortcuts[.record]?.label)
    #expect(s.keysLine == "\(record) ends the recording" && s.keysLineRoom == KeysLine.room)
    // The person's own keys, not fixed text.
    s.library.preferences[keysOf: .record] = BindingKey(10, 20)
    #expect(s.keysLine == "\(BindingKey(10, 20).label) ends the recording")
    s.library.preferences[keysOf: .record] = nil
    // The tour has its own words.
    s.tour = Tour(s.tourFacts, at: s.uptime)
    #expect(s.tourShowing && s.keysLine == nil)
    s.tour = nil
    age(s)
    keys.later(5)
    await keys.press(0.1)
    try await b.until { s.shownSnap?.kind == .video }
    #expect(s.keysLine == nil && s.keysLineRoom == 0 && b.film.starts == 1)
  }

  // MARK: What comes after

  @Test func theNextRecordingWaitsForTheLastPart() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await speak(b, 3.2)
    b.film.waits = true
    s.toggleEyes()
    s.act(.cancel)
    s.act(.toggle)
    #expect(s.phase == .idle && s.snapState == .saving)
    b.film.waits = false
    try await run(b) { s.phase == .recording }
    #expect(!s.eyesOpen && s.captured.isEmpty && !s.agentTake && s.snaps.snaps.count == 1)
    try await b.until { s.drafts.drafts.first?.pictures.count == 1 }
    s.discard()
  }
  /// One result: every word in order, with a mark where each part began.
  @Test func finishGivesTheWordsAndEveryPart() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    s.library.preferences.mode = .verbatim
    s.listen = { _ in
      ("Before the screen after it", [
        SpokenWord("Before", 0, 0.1), SpokenWord("the", 0.1, 0.2),
        SpokenWord("screen", 30, 31), SpokenWord("after", 31, 32),
        SpokenWord("it", 32, 33),
      ])
    }
    var returned = 0
    s.destinationProvider = {
      returned += 1
      return nil
    }
    try await speak(b, 0.4)
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning }
    age(s)
    s.toggleEyes()
    try await run(b) { s.captured.first?.url != nil }
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning }
    // One Finish ends everything. Talk and send does not press Return for a prompt with a video.
    s.talkAndSend()
    try await run(b) { s.shelf != nil || s.shownPrompt != nil }
    let shelf = try #require(s.shelf ?? s.shownPrompt)
    #expect(returned == 0 && shelf.shots.map(\.number) == [1, 2])
    #expect(shelf.shots.allSatisfy { exists($0.url) && $0.url.pathExtension == "mp4" })
    let bare = [1, 2].reduce(shelf.text) { PromptText.remove($1, from: $0) }
    #expect(bare == "Before the screen after it", "\(shelf.text)")
    print("EYES RESULT", shelf.text)
    #expect(s.snapState == .off && !s.eyesOpen && s.snaps.snaps.count == 2)
  }
  /// In the guided tour the bar has the eyes too. What is said there stays practice.
  @Test func inTheTourItIsStillPractice() async throws {
    for screenFirst in [false, true] {
      let b = try bench(), s = b.s
      defer { b.end() }
      s.library.preferences.mode = .verbatim
      s.listen = { _ in ("Hello there", [SpokenWord("Hello", 0, 0.1), SpokenWord("there", 0.1, 0.2)]) }
      s.startTour(from: .bar)
      #expect(s.tour?.step == .bar && s.tourShowing)
      if screenFirst { try await film(b) } else { try await speak(b) }
      if !screenFirst {
        s.toggleEyes()
        try await run(b) { s.snapFilmRunning }
      }
      age(s)
      s.toggleEyes()
      try await run(b) { s.captured.first?.url != nil }
      s.act(.toggle)
      try await run(b) { s.practice.text == "Hello there" }
      #expect(s.tour?.worked == true && s.shelf == nil && s.snaps.snaps.count == 1)
      s.endTour()
    }
  }
}
