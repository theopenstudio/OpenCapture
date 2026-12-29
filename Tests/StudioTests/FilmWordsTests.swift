import AVFoundation
import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// Counts what a speech model was asked, off the main thread.
private actor Ear {
  var heard = [Double](), open = false
  func add(_ wav: URL) throws {
    let file = try AVAudioFile(forReading: wav)
    heard.append(Double(file.length) / file.fileFormat.sampleRate)
  }
  func letGo() { open = true }
}

@MainActor struct FilmWordsTests {
  let left = PretendScreen(71, CGRect(x: 0, y: 0, width: 1920, height: 1080))
  let right = PretendScreen(72, CGRect(x: 1920, y: 0, width: 1080, height: 1920))

  /// A video with a voice that starts at `start`. The voice is loud, and still where `still` says so.
  static func talking(
    _ url: URL, seconds: Double, from start: Double = 0, still: [ClosedRange<Double>] = [],
    samples given: [Int16]? = nil
  ) async throws {
    let rate = 48_000.0
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let picture = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 200])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: picture)
    let voice = AVAssetWriterInput(
      mediaType: .audio,
      outputSettings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 96_000,
      ])
    for input in [picture, voice] {
      input.expectsMediaDataInRealTime = false
      writer.add(input)
    }
    #expect(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    for time in [0, start + seconds] {
      var buffer: CVPixelBuffer?
      CVPixelBufferCreate(nil, 320, 200, kCVPixelFormatType_32BGRA, nil, &buffer)
      while !picture.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
      adaptor.append(try #require(buffer), withPresentationTime: CMTime(seconds: time, preferredTimescale: 600))
    }
    picture.markAsFinished()
    let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: true)!
    let total = given?.count ?? Int(seconds * rate)
    for first in stride(from: 0, to: total, by: 48_000) {
      let count = min(48_000, total - first)
      var block: CMBlockBuffer?
      CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: count * 2, blockAllocator: nil, customBlockSource: nil,
        offsetToData: 0, dataLength: count * 2, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
      let part = (0..<count).map { at -> Int16 in
        if let given { return given[first + at] }
        let time = Double(first + at) / rate
        return still.contains { $0.contains(time) } ? 0 : Int16(9000 * sin(time * 440 * 2 * .pi))
      }
      let bytes = try #require(block)
      part.withUnsafeBytes {
        _ = CMBlockBufferReplaceDataBytes(
          with: $0.baseAddress!, blockBuffer: bytes, offsetIntoDestination: 0, dataLength: count * 2)
      }
      var sample: CMSampleBuffer?
      CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: bytes, formatDescription: format.formatDescription, sampleCount: count,
        presentationTimeStamp: CMTime(
          value: CMTimeValue(start * rate) + CMTimeValue(first), timescale: CMTimeScale(rate)),
        packetDescriptions: nil, sampleBufferOut: &sample)
      while !voice.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 2_000_000) }
      voice.append(try #require(sample))
    }
    voice.markAsFinished()
    await writer.finishWriting()
    #expect(writer.status == .completed)
  }
  private func bench(_ words: [SpokenWord] = [.init("This", 0.2, 0.5), .init("one.", 0.6, 1)]) async throws
    -> SnapBench
  {
    let b = SnapBench()
    let real = b.folder.appendingPathComponent("talk.mp4")
    try Files.dir(b.folder)
    try await Self.talking(real, seconds: 2)
    b.film.real = real
    b.s.screens = { [left, right] }
    b.s.pointerScreen = { left }
    b.s.pointerPlace = { CGPoint(x: 480, y: 810) }
    b.s.mic = true
    b.s.ready = true
    b.s.filmWords.hear = { _ in words }
    return b
  }
  private func film(_ b: SnapBench) async throws -> Snap {
    b.s.clearResult()
    b.s.record()
    try await b.until { b.s.snapFilmRunning }
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
    return try #require(b.s.shownSnap)
  }

  // MARK: The voice

  @Test func theVoiceIsReadInPartsAndKeepsItsTime() async throws {
    let folder = Files.fm.temporaryDirectory.appendingPathComponent("OpenCapture-voice-" + UUID().uuidString)
    try Files.dir(folder)
    defer { try? Files.fm.removeItem(at: folder) }
    let url = folder.appendingPathComponent("a.mp4"), wavs = folder.appendingPathComponent("wavs")
    try Files.dir(wavs)
    try await Self.talking(url, seconds: 130, from: 1, still: [26...27, 52...53, 80...81, 107...108])
    var parts = [(start: Double, length: Double)](), voice: Double?
    try await FilmSound.parts(url, in: wavs) { wav, start in
      let file = try AVAudioFile(forReading: wav)
      #expect(file.fileFormat.sampleRate == 16_000 && file.fileFormat.channelCount == 1)
      parts.append((start, Double(file.length) / 16_000))
      guard voice == nil else { return }
      let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 48_000))
      try file.read(into: buffer)
      let first = (0..<Int(buffer.frameLength)).first { abs(buffer.floatChannelData![0][$0]) > 0.05 }
      voice = first.map { start + Double($0) / 16_000 }
    }
    #expect(parts.count == 5)
    // It starts a second after the first picture, and is heard there.
    #expect(abs(try #require(voice) - 1) < 0.05)
    // It is cut in the breath, not in the middle of a word.
    let breaths = [27.0...28, 53...54, 81...82, 108...109]
    #expect(zip(breaths, parts.dropFirst()).allSatisfy { $0.contains($1.start) })
    #expect(zip(parts, parts.dropFirst()).allSatisfy { abs($0.start + $0.length - $1.start) < 0.01 })
    #expect(abs(parts[4].start + parts[4].length - 131) < 0.2)
    #expect(try Files.fm.contentsOfDirectory(atPath: wavs.path).isEmpty)
  }
  @Test func aVideoWithoutAVoiceAsksNobody() async throws {
    let folder = Files.fm.temporaryDirectory.appendingPathComponent("OpenCapture-voice-" + UUID().uuidString)
    try Files.dir(folder)
    defer { try? Files.fm.removeItem(at: folder) }
    let url = folder.appendingPathComponent("a.mp4")
    try await Self.talking(url, seconds: 3, still: [0...3])
    try await FilmSound.parts(url, in: folder) { _, _ in Issue.record("Silence was sent to the model") }
    await #expect(throws: (any Error).self) {
      let broken = folder.appendingPathComponent("b.mp4")
      try Data("video".utf8).write(to: broken)
      try await FilmSound.parts(broken, in: folder) { _, _ in }
    }
  }

  // MARK: With a recording

  @Test func aVideoKnowsWhereYouPointedWhatYouClickedAndWhatYouSaid() async throws {
    let b = try await bench()
    defer { b.end() }
    var click: ((CGPoint, Int) -> Void)?, stopped = 0
    b.s.watchClicks = { tell in
      click = tell
      return { stopped += 1 }
    }
    b.s.record()
    try await b.until { b.s.snapFilmRunning }
    let zero = b.s.uptime
    b.film.timing?(FilmTiming(asked: zero, found: zero, picture: zero))
    b.s.pointerScreen = { right }
    b.s.pointerPlace = { CGPoint(x: 2460, y: 480) }
    // After the first word, which starts at 0.2 seconds.
    try await Task.sleep(for: .milliseconds(300))
    b.s.tick(interactive: false)
    click?(CGPoint(x: 2460, y: 480), 0)
    // Not on any display.
    click?(CGPoint(x: -500, y: 480), 0)
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
    let snap = try #require(b.s.shownSnap), notes = try #require(FilmNote.notes(snap.url))
    #expect(notes.displays.map(\.id) == [71, 72])
    #expect(notes.pointer.first == .init(at: 0, display: 0, x: 0.25, y: 0.25))
    #expect(notes.pointer.last?.display == 1 && notes.pointer.last?.x == 0.5 && notes.pointer.last?.y == 0.75)
    #expect(notes.clicked.count == 1 && notes.clicked[0].display == 1 && notes.clicked[0].at >= 0.1)
    #expect(notes.filmed.map(\.display) == [0])
    #expect(stopped == 1 && b.s.pointerLog == nil)
    // The words come after the video, and the card grows to show them.
    b.s.openResult(byHand: true)
    try await b.until { b.s.filmWords.text(snap.url) != nil }
    #expect(b.s.filmWords.text(snap.url) == "This one." && !FilmNote.waits(snap.url))
    #expect(b.s.copyWords(snap) && b.board.string(forType: .string) == "This one." && b.s.receipt == "Words copied")
    #expect(b.s.copyWords(snap, timed: true))
    let timed = try #require(b.board.string(forType: .string))
    #expect(timed.hasPrefix("[0:00] This one. (pointer on ") && timed.contains("Display 71, 25% from the left, 25% from the top"))
    #expect(DriveList.fits(.snap(snap), "this one", names: b.s.filmWords.searchable(.snap(snap))))
    try await b.until { b.s.diagnostics.recent().contains { $0.event == .filmWords } }
    let line = try #require(b.s.diagnostics.recent().first { $0.event == .filmWords })
    #expect(line.outcome == nil && line.errorCode == nil && line.milliseconds != nil)
  }
  @Test func theCardMakesRoomForTheWords() async throws {
    let b = try await bench([SpokenWord(String(repeating: "word ", count: 80), 0, 2)])
    defer { b.end() }
    var ready = false
    b.s.filmWords.busy = { !ready }
    let snap = try await film(b)
    b.s.openResult(byHand: true)
    let before = ResultBox.size(b.s).height
    #expect(b.s.filmWords.coming(snap.url) && b.s.filmWords.text(snap.url) == nil && !b.s.copyWords(snap))
    ready = true
    try await b.until { b.s.filmWords.text(snap.url) != nil }
    #expect(ResultBox.size(b.s).height == before + 3 * ResultBox.line + ResultBox.gap)
  }
  /// Saving never waits for the words, and neither does the next recording.
  @Test func recordingComesFirst() async throws {
    let b = try await bench(), ear = Ear()
    defer { b.end() }
    b.s.filmWords.hear = { wav in
      try await ear.add(wav)
      while await !ear.open { try await Task.sleep(for: .milliseconds(5)) }
      return [.init("Late", 0, 1)]
    }
    let first = try await film(b)
    while await ear.heard.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    let second = try await film(b)
    #expect(b.s.filmWords.text(first.url) == nil && b.s.filmWords.coming(second.url))
    b.s.clearResult()
    b.s.record()
    try await b.until { b.s.snapFilmRunning }
    await ear.letGo()
    try await b.until { b.s.filmWords.text(first.url) == "Late" }
    try await Task.sleep(for: .milliseconds(500))
    #expect(b.s.filmWords.text(second.url) == nil)
    #expect(await ear.heard.count == 1)
    b.s.dropSnap()
    try await b.until { b.s.filmWords.text(second.url) == "Late" }
  }
  @Test func wordsArriveAlsoWhenTheVideoWasMovedMeanwhile() async throws {
    let b = try await bench(), ear = Ear()
    defer { b.end() }
    b.s.filmWords.hear = { _ in
      while await !ear.open { try await Task.sleep(for: .milliseconds(5)) }
      return [.init("Followed", 0, 1)]
    }
    let snap = try await film(b)
    try await b.until { b.s.filmWords.current == snap.url }
    b.s.tossSnap(snap)
    await ear.letGo()
    await b.s.filmWords.worker?.value
    let bin = b.folder.appendingPathComponent("Bin/" + snap.url.lastPathComponent)
    #expect(FilmNote.speech(bin)?.text == "Followed" && FilmNote.notes(bin) != nil)
    b.s.undoToss()
    #expect(FilmNote.speech(snap.url)?.text == "Followed")
  }
  /// The first reading fails because the video has just gone to the Trash.
  @Test func aVideoThatMovedAsItWasOpenedIsReadWhereItIsNow() async throws {
    let b = try await bench(), ear = Ear()
    defer { b.end() }
    b.s.filmWords.hear = { wav in
      while await !ear.open { try await Task.sleep(for: .milliseconds(5)) }
      try await ear.add(wav)
      if await ear.heard.count == 1 { throw Issue("The video could not be read.") }
      return [.init("Followed", 0, 1)]
    }
    let snap = try await film(b)
    try await b.until { b.s.filmWords.current == snap.url }
    // Its reading has begun once there is something to hear.
    let temporary = b.s.root.appendingPathComponent("Temporary")
    try await b.until {
      (try? FileManager.default.contentsOfDirectory(atPath: temporary.path))?.contains { $0.hasPrefix("film-") } == true
    }
    b.s.tossSnap(snap)
    await ear.letGo()
    await b.s.filmWords.worker?.value
    b.s.undoToss()
    #expect(FilmNote.speech(snap.url)?.text == "Followed")
  }
  @Test func theNotesGoWhereTheVideoGoes() async throws {
    let b = try await bench()
    defer { b.end() }
    // Another folder is a copy, and then the first one goes.
    let other = b.folder.appendingPathComponent("Other")
    try Files.dir(other)
    try b.s.snaps.choose(other, for: .video)
    let snap = try await film(b)
    #expect(snap.url.deletingLastPathComponent().lastPathComponent == "Other")
    try await b.until { b.s.filmWords.text(snap.url) != nil }
    #expect(FilmNote.notes(snap.url) != nil)
    b.s.pinSnap(snap, true)
    #expect(FilmNote.speech(snap.url)?.text == "This one.")
    try b.s.snaps.choose(nil, for: .video)

    b.s.clearResult()
    b.s.record()
    try await b.until { b.s.snapFilmRunning }
    b.s.draftSnap()
    try await b.until { b.s.drafts.drafts.count == 1 }
    let draft = b.s.drafts.drafts[0]
    #expect(FilmNote.notes(b.s.drafts.file(draft)) != nil && FilmNote.waits(b.s.drafts.file(draft)))
    b.s.salvage(draft)
    let saved = try #require(b.s.shownSnap)
    try await b.until { b.s.filmWords.text(saved.url) == "This one." }
    #expect(FilmNote.notes(saved.url) != nil)
  }
  @Test func wordsThatWereMissedComeWhenTheModelIsThere() async throws {
    let b = try await bench()
    defer { b.end() }
    b.s.ready = false
    let snap = try await film(b)
    #expect(b.s.filmWords.worker == nil && FilmNote.waits(snap.url))
    // As after a restart.
    let next = FilmWords(root: b.folder)
    next.ready = { true }
    next.hear = { _ in [.init("Later", 0, 1)] }
    next.want([snap.url])
    await next.worker?.value
    #expect(next.text(snap.url) == "Later")
    // Once is enough.
    next.want([snap.url])
    #expect(next.worker == nil)
  }
  @Test func oneThatCannotBeReadIsLeftForNextTimeAndNothingIsLost() async throws {
    let b = try await bench()
    defer { b.end() }
    b.s.filmWords.hear = { _ in throw refusal }
    let snap = try await film(b)
    await b.s.filmWords.worker?.value
    #expect(FilmNote.waits(snap.url) && !b.s.filmWords.coming(snap.url) && b.s.shownSnap?.id == snap.id)
    b.s.filmWords.want([snap.url])
    #expect(b.s.filmWords.worker == nil)
    // Nobody spoke: that is an answer too, and it is not asked again.
    b.s.filmWords.hear = { _ in throw NoSpeech() }
    let quiet = try await film(b)
    await b.s.filmWords.worker?.value
    #expect(!FilmNote.waits(quiet.url) && b.s.filmWords.text(quiet.url) == nil && b.s.filmWords.speech(quiet.url) != nil)
  }
  @Test func turnedOffAVideoIsOnlyAVideo() async throws {
    let b = try await bench()
    defer { b.end() }
    var watched = 0
    b.s.watchClicks = { _ in
      watched += 1
      return {}
    }
    b.s.library.preferences.filmNotes = false
    let snap = try await film(b)
    #expect(watched == 0 && FilmNote.notes(snap.url) == nil && !FilmNote.waits(snap.url))
    // Without the microphone there is a pointer and nothing to write down.
    b.s.library.preferences.filmNotes = nil
    b.s.library.preferences.snapSound = false
    let silent = try await film(b)
    #expect(FilmNote.notes(silent.url) != nil && !FilmNote.waits(silent.url))
  }
  /// macOS is told to leave them out when the file is shared.
  @Test func theyAreMarkedAsPrivate() async throws {
    let b = try await bench()
    defer { b.end() }
    let snap = try await film(b)
    let shared = b.folder.appendingPathComponent("shared.mp4")
    let state = copyfile_state_alloc()
    defer { copyfile_state_free(state) }
    #expect(xattr_preserve_for_intent(FilmNote.pointer, xattr_operation_intent_t(XATTR_OPERATION_INTENT_SHARE)) == 0)
    #expect(xattr_preserve_for_intent(FilmNote.speech, xattr_operation_intent_t(XATTR_OPERATION_INTENT_SHARE)) == 0)
    #expect(xattr_preserve_for_intent(FilmNote.speech, xattr_operation_intent_t(XATTR_OPERATION_INTENT_SYNC)) == 0)
    #expect(copyfile(snap.url.path, shared.path, state, copyfile_flags_t(COPYFILE_ALL)) == 0)
    #expect(FilmNote.notes(shared) != nil)
  }
  @Test func hoursOfItFitOnTheFile() throws {
    let url = Files.fm.temporaryDirectory.appendingPathComponent("OpenCapture-long-" + UUID().uuidString)
    try Data("video".utf8).write(to: url)
    defer { try? Files.fm.removeItem(at: url) }
    var log = PointerLog(), random = SystemRandomNumberGenerator()
    let desk = FilmNotes.Display(id: 1, name: "Desk", width: 1920, height: 1080)
    // Four hours in which the pointer never rests.
    for step in 0..<144_000 {
      log.see(
        desk, x: Double.random(in: 0...1, using: &random), y: Double.random(in: 0...1, using: &random),
        at: Double(step) / 10)
    }
    let words = (0..<36_000).map { SpokenWord("word\($0 % 700)", Double($0) * 0.4, Double($0) * 0.4 + 0.3) }
    let clock = ContinuousClock()
    let saved = try clock.measure { try FilmNote.write(log.notes(from: 0), speech: true, url) }
    let file = open(url.path, O_RDONLY)
    defer { close(file) }
    try FilmNote.write(FilmSpeech(words), file)
    let size = getxattr(url.path, FilmNote.pointer, nil, 0, 0, 0)
    print("four hours: \(size) bytes of pointer, \(getxattr(url.path, FilmNote.speech, nil, 0, 0, 0)) of words, saved in \(saved)")
    #expect(FilmNote.notes(url)?.pointer.count == 144_000 && FilmNote.speech(url)?.words.count == 36_000)
    let timed = clock.measure { _ = FilmNote.speech(url)?.timed(FilmNote.notes(url)) }
    #expect(size < 4_000_000 && saved < .seconds(3) && timed < .seconds(3))
  }

  // MARK: With the real model

  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_SPEECH_MODEL"] != nil))
  func aRealVoiceBecomesWords() async throws {
    let model = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OPENCAPTURE_SPEECH_MODEL"]!)
    let speech = SpeechEngine(), clock = ContinuousClock()
    try await speech.prepare(folder: model)
    let folder = Files.fm.temporaryDirectory.appendingPathComponent("OpenCapture-voice-" + UUID().uuidString)
    try Files.dir(folder)
    defer { try? Files.fm.removeItem(at: folder) }
    let audio = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("../../Verification/Audio").standardizedFileURL
    var samples = [Int16]()
    for number in 1...5 {
      let file = try AVAudioFile(
        forReading: audio.appendingPathComponent("dictation-\(number).wav"), commonFormat: .pcmFormatFloat32,
        interleaved: false)
      let buffer = try #require(
        AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
      try file.read(into: buffer)
      let scale = 48_000 / file.fileFormat.sampleRate, count = Int(Double(buffer.frameLength) * scale)
      let voice = buffer.floatChannelData![0], last = Int(buffer.frameLength) - 1
      samples += (0..<count).map { (at: Int) -> Int16 in
        Int16(max(-1, min(1, voice[min(last, Int(Double(at) / scale))])) * 32_000)
      }
      samples += [Int16](repeating: 0, count: 48_000)
    }
    let once = samples
    while samples.count < 180 * 48_000 { samples += once }
    for (name, part) in [("short", Array(once[..<(4 * 48_000)])), ("long", samples)] {
      let url = folder.appendingPathComponent(name + ".mp4")
      try await Self.talking(url, seconds: Double(part.count) / 48_000, from: 0.5, samples: part)
      try FilmNote.write(PointerLog().notes(from: 0), speech: true, url)
      let words = FilmWords(root: folder)
      words.ready = { true }
      words.hear = { try await speech.transcribe($0).words }
      let took = await clock.measure {
        words.want([url])
        await words.worker?.value
      }
      let said = try #require(words.speech(url))
      print("\(name): \(Double(part.count) / 48_000) s of video, \(said.words.count) words in \(took), the first from \(said.words[0].start) to \(said.words[0].end)")
      print(said.timed(nil).prefix(700))
      #expect(said.words.count > 4 && (0.5...1.4).contains(said.words[0].end))
      #expect(zip(said.words, said.words.dropFirst()).allSatisfy { $0.start <= $1.start + 0.05 })
    }
  }
}
private let refusal = NSError(domain: "test", code: 7)
