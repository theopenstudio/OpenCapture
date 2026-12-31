import AVFoundation
import DictationCore
import Foundation
import Testing

@testable import Studio

/// The microphone for jobs: a file of speech, and levels that a test makes up.
private final class FakeEar: Ear {
  var onFailure: (String) -> Void = { _ in }
  var keepsTail = 0.0, elapsed = 0.0, level: Double?, running = false
  private(set) var files = [URL]()
  private func write(_ path: URL) throws {
    try Files.fm.copyItem(at: DraftTests.speech, to: path)
    files.append(path)
  }
  func choose(_ id: String?) {}
  func start(_ path: URL, opened: @escaping (Error?) -> Void) {
    (elapsed, running, filed) = (0, true, 0)
    try? write(path)
  }
  func stop() { running = false }
  func roll(to path: URL) throws {
    filed = elapsed - min(keepsTail, elapsed - filed)
    try write(path)
  }
  private var filed = 0.0
  /// How much sound was asked for, each time.
  private(set) var asked = [Double]()
  /// Silence of the length that was asked for: the words are made up by the test.
  func heard(from seconds: Double) -> AVAudioPCMBuffer? {
    let length = elapsed - filed - seconds
    guard length > 0,
      let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1),
      let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(length * 16000))
    else { return nil }
    asked.append(length)
    sound.frameLength = sound.frameCapacity
    return sound
  }
  func takeLevel() -> Double? {
    defer { level = nil }
    return level
  }
}

@MainActor private struct JobBench {
  let b: TakeBench, a: AddOnBench, ear = FakeEar()
  var s: Studio { b.s }
  init(wait: Double = 10, command: Bool = false, preview: Bool = false) async throws {
    (b, a) = (try TakeBench(), try await AddOnBench(wait: wait, command: command, preview: preview))
    b.s.addOns = a.addOns
    b.s.ear.mic = ear
  }
  func play(_ seconds: Double, _ level: (Int) -> Double = { _ in -62 }) {
    for i in 0..<Int((seconds * 10).rounded()) {
      ear.elapsed += 0.1
      ear.level = level(i)
      s.hearJobs()
    }
  }
  func speak(_ seconds: Double = 2) { play(seconds) { [0, -3, -11, -1, -7][$0 % 5] - 24 } }
  func sentence() {
    play(1)
    speak()
    play(1.5)
  }
  /// On, connected and ready.
  func on() async throws {
    s.clickHighlight()
    try await a.until { a.addOns.states[a.helper.id] == .ready }
  }
  var jobs: [String] { a.heard.filter { $0.hasPrefix("job ") } }
  /// Everything it was told about what was said, in order.
  var told: [String] { a.heard.filter { $0.hasPrefix("hear") || $0.hasPrefix("job ") } }
  func end() async {
    a.end()
    await b.end()
  }
}

@Suite(.serialized) @MainActor struct JobTests {
  @Test func learnModifierCommandLockThenFinishOrCancel() async throws {
    let t = try await JobBench(command: true), s = t.s
    s.hearPart = { _ in ("Local", []) }
    s.keysReady = true
    s.keys.bindings[.toggle] = BindingKey(3)
    s.keys.bindings[.lock] = BindingKey(3, 49)
    s.learnJob()
    let learn = try #require(s.keys.learn)
    s.keys.endLearn()
    learn(BindingKey(13))
    #expect(s.keys.jobKey == BindingKey(13))
    for cancel in [false, true] {
      _ = s.keys.route(.flags(13))
      #expect(s.keys.route(.down(49, 13, false)))
      _ = s.keys.route(.up(49))
      _ = s.keys.route(.flags(0))
      try await t.a.until { t.ear.running && s.ear.heldTurn == nil }
      t.speak(0.6)
      if cancel {
        #expect(s.keys.route(.down(53, 0, false)))
        _ = s.keys.route(.up(53))
      } else {
        t.b.answers = [.success("Open Notes.")]
        _ = s.keys.route(.flags(13))
        _ = s.keys.route(.flags(0))
        try await t.a.until { t.a.heard == ["command Open Notes."] }
      }
      try await t.a.until { !t.ear.running && s.jobsOn == nil }
    }
    #expect(t.a.heard == ["command Open Notes."])
    await t.end()
  }

  @Test func commandWaitsAcrossPausesAndSendsOnlyOnceOnRelease() async throws {
    let t = try await JobBench(command: true), s = t.s
    s.hearPart = { _ in ("Local only", []) }
    #expect(s.highlightClick == "Command Mode")
    #expect(s.keys.route(.down(49, 5, false)))
    try await t.a.until { t.ear.running }
    t.sentence()
    t.sentence()
    try await t.a.until { s.commandWords == "Local only" }
    #expect(WidgetSize.shows(s) == .command)
    #expect(t.ear.files.count == 1 && !t.ear.asked.isEmpty && t.a.clients.isEmpty)
    t.b.answers = [.success("Open Notes and Calendar.")]
    _ = s.keys.route(.flags(1))
    try await t.a.until { !t.ear.running }
    _ = s.keys.route(.up(49))
    try await t.a.until { t.a.heard == ["command Open Notes and Calendar."] }
    #expect(s.jobsOn == nil && t.b.box.text.isEmpty && s.library.entries.count == 1)
    t.a.client.say("state working\n")
    try await t.a.until { t.a.addOns.states[t.a.helper.id] == .working }
    s.clickHighlight()
    t.speak(0.5)
    t.b.answers.append(.success("Next."))
    s.clickHighlight()
    try await t.a.until { t.a.heard == ["command Open Notes and Calendar.", "command Next."] }
    #expect(!t.ear.running)
    await t.end()
  }

  @Test func escapeCancelsTheCommandEvenBeforeConnecting() async throws {
    let t = try await JobBench(command: true), s = t.s
    #expect(s.keys.route(.down(49, 5, false)))
    try await t.a.until { t.ear.running }
    s.hearPart = { _ in ("Local", []) }
    t.speak(4)
    t.b.answers = [.success("Cancelled.")]
    #expect(s.keys.route(.down(53, 5, false)))
    _ = s.keys.route(.up(49))
    try await t.a.until { !t.ear.running }
    try await t.b.until { s.jobs.isEmpty }
    #expect(!t.ear.running && t.a.clients.isEmpty && s.library.entries.count == 1)
    await t.end()
  }

  @Test func commandPreviewUsesTheRealRecorderAndOnlyReleaseRunsIt() async throws {
    let t = try await JobBench(command: true, preview: true), s = t.s
    let recorder = Recorder()
    recorder.fixtureInput = DraftTests.speech
    s.ear.mic = recorder
    defer { recorder.stop() }
    s.library.terms = [Term("cube", "Kube")]
    s.hearPart = { buffer in
      #expect(buffer.frameLength > 0)
      return ("find the cube", [])
    }
    s.clickHighlight()
    try await t.a.until { t.a.heard == ["preview"] }
    #expect(WidgetSize.shows(s) != .command)
    try await t.a.until {
      s.hearJobs()
      return t.a.heard == ["preview", "preview find the Kube"]
    }
    #expect(s.library.entries.isEmpty && s.jobsOn != nil)
    s.clickHighlight()
    try await t.a.until { t.a.heard.last == "preview-end" }
    #expect(s.commandWords.isEmpty && s.jobsOn == nil)
    t.b.answers = [.success("find the cube folder")]
    try await t.a.until { t.a.heard == ["preview", "preview find the Kube", "preview-end", "command find the Kube folder"] }
    #expect(s.library.entries.count == 1 && t.b.box.text.isEmpty)
    await t.end()
  }

  @Test func aCancelledPreviewCannotReachANewCommand() async throws {
    let t = try await JobBench(command: true, preview: true), s = t.s
    var release: CheckedContinuation<Void, Never>?
    s.hearPart = { _ in
      await withCheckedContinuation { release = $0 }
      return ("old", [])
    }
    s.clickHighlight()
    t.speak(1)
    try await t.a.until { release != nil && t.a.heard == ["preview"] }
    s.act(.cancel)
    s.hearPart = { _ in ("new", []) }
    s.clickHighlight()
    t.speak(1)
    try await t.a.until { t.a.heard == ["preview", "preview-end", "preview", "preview new"] }
    release?.resume()
    await Task.yield()
    #expect(s.commandWords == "new")
    s.stopJobs(saying: "Command timed out")
    try await t.a.until { t.a.heard.last == "preview-end" }
    #expect(!t.ear.running && s.commandWords.isEmpty && t.b.heard == 0 && t.a.heard.count == 5)
    await t.end()
  }

  @Test func aClickTurnsItOnAndEachPauseIsAJob() async throws {
    let t = try await JobBench(), s = t.s
    #expect(s.highlightClick == "Helper" && !s.jobsShown)
    try await t.on()
    #expect(s.jobsShown && s.phase == .idle && s.file == nil && t.ear.running)
    #expect(s.highlightClick == "Turn off Helper" && WidgetSize.of(s).width > 50)
    try await t.a.until { t.a.heard == ["on", "listening"] }
    t.sentence()
    t.b.answers = [.success("Tidy the desktop.")]
    try await t.a.until { t.jobs == ["job Tidy the desktop."] }
    // It goes on listening, without a click.
    #expect(t.ear.running && s.jobsOn != nil && t.ear.files.count == 2)
    #expect(t.b.box.text.isEmpty && s.receipt.isEmpty && s.drafts.drafts.isEmpty)
    #expect(s.library.entries.map(\.application) == ["Helper"])
    s.clickHighlight()
    #expect(s.jobsOn == nil && !t.ear.running && !s.jobsShown)
    try await t.a.until { t.a.heard.suffix(2) == ["quiet", "off"] }
    await t.end()
  }

  @Test func itListensWhileTheAddOnWorksAndKeepsTheOrder() async throws {
    let t = try await JobBench()
    try await t.on()
    for state in [AddOnState.working, .paused, .asks] {
      try await t.a.says(state)
      t.sentence()
      #expect(t.ear.running)
    }
    t.b.answers = [.success("One."), .success("Two."), .success("Three.")]
    try await t.a.until { t.jobs == ["job One.", "job Two.", "job Three."] }
    #expect(!t.a.heard.contains("quiet"))
    await t.end()
  }

  @Test func aDictationInBetweenIsPastedAndIsNoJob() async throws {
    let t = try await JobBench(), s = t.s
    try await t.on()
    s.act(.toggle)
    #expect(s.phase == .recording && !t.ear.running && !s.jobsShown)
    try await t.a.until { t.a.heard.last == "quiet" }
    try t.b.finish()
    t.b.answers = [.success("Plain words.")]
    try await t.b.until { t.b.box.text == "Plain words." && s.phase == .idle }
    #expect(t.ear.running && s.jobsShown && t.jobs.isEmpty)
    try await t.a.until { t.a.heard == ["on", "listening", "quiet", "listening"] }
    await t.end()
  }

  @Test func wordsSaidWhenADictationBeginsStayInHistory() async throws {
    let t = try await JobBench(), s = t.s
    try await t.on()
    t.play(1)
    t.speak()
    s.act(.toggle)
    t.b.answers = [.success("Half a thought.")]
    try await t.b.until { s.library.entries.map(\.text) == ["Half a thought."] }
    #expect(t.b.box.text.isEmpty && t.jobs.isEmpty && s.phase == .recording)
    s.discard()
    await t.end()
  }

  @Test func turningOffMidSentenceHandsNothingOverAndKeepsTheWords() async throws {
    let t = try await JobBench(), s = t.s
    try await t.on()
    t.play(1)
    t.speak()
    s.clickHighlight()
    t.b.answers = [.success("Half a job")]
    try await t.b.until { s.receipt == Studio.keptInHistory }
    #expect(s.library.entries.map(\.text) == ["Half a job"] && t.jobs.isEmpty)
    #expect(t.b.box.text.isEmpty)
    await t.end()
  }

  @Test func silenceIsHeardQuietlyAndThrownAwayWithoutWords() async throws {
    let t = try await JobBench(), s = t.s
    try await t.on()
    t.play(61)
    #expect(t.ear.files.count == 2)
    t.b.answers = [.success("")]
    try await t.b.until { s.jobs.isEmpty }
    #expect(s.library.entries.isEmpty && s.drafts.drafts.isEmpty && s.receipt.isEmpty)
    #expect(s.held.isEmpty && !Files.fm.fileExists(atPath: t.ear.files[0].path))
    // Words that were missed are kept, and handed to nobody.
    t.play(60)
    t.b.answers.append(.success("Faint words."))
    try await t.b.until { s.library.entries.map(\.text) == ["Faint words."] }
    #expect(t.jobs.isEmpty && s.receipt.isEmpty)
    await t.end()
  }

  @Test func threeMinutesOfSilenceTurnItOffButNotWhileItWorks() async throws {
    let t = try await JobBench(), s = t.s
    try await t.on()
    t.b.answers = Array(repeating: .success(""), count: 12)
    try await t.a.says(.working)
    t.play(200)
    #expect(s.jobsOn != nil)
    try await t.a.says(.ready)
    t.play(100)
    // A short ready between two tasks, and a sentence, start the three minutes again.
    try await t.a.says(.working)
    t.play(1)
    try await t.a.says(.ready)
    t.play(100)
    t.sentence()
    t.play(178)
    #expect(s.jobsOn != nil)
    t.play(3)
    #expect(s.jobsOn == nil && !t.ear.running)
    try await t.b.until { s.receipt == "Helper is off · nothing was said" }
    await t.end()
  }

  @Test func escapeTurnsItOffOnlyWhileTheAddOnIsReady() async throws {
    let t = try await JobBench(), s = t.s
    try await t.on()
    try await t.a.says(.working)
    #expect(!s.keys.changing())
    try await t.a.says(.ready)
    #expect(s.keys.changing())
    s.act(.cancel)
    #expect(s.jobsOn == nil && !s.keys.changing())
    await t.end()
  }

  @Test func sleepOrAnAddOnThatDiesTurnsItOff() async throws {
    let t = try await JobBench(), s = t.s
    try await t.on()
    s.leftTheMac()
    #expect(s.jobsOn == nil && !t.ear.running)
    try await t.b.until { s.receipt == "Helper is off" }
    s.dismissReceipt()

    try await t.on()
    t.a.client.close()
    try await t.a.until { s.jobsOn == nil }
    #expect(!t.ear.running)
    try await t.b.until { s.receipt == "Helper stopped" }
    // Its next start does not turn it on.
    await t.a.addOns.open(t.a.helper)
    try await t.a.until { t.a.clients.count == 2 }
    #expect(s.jobsOn == nil && !t.ear.running)
    await t.end()
  }

  @Test func oneThatNeverAnswersTurnsItOff() async throws {
    let t = try await JobBench(wait: 0.2), s = t.s
    t.a.greeting = nil
    s.clickHighlight()
    #expect(t.ear.running)
    try await t.a.until { s.jobsOn == nil }
    #expect(!t.ear.running)
    await t.end()
  }

  @Test func theShortcutIsOursOnlyWithSuchAnAddOn() async throws {
    let keys = BindingKey(5, 49)
    let t = try await JobBench(), s = t.s
    try await t.a.until { s.keys.jobKey == keys }
    #expect(s.jobShortcut == keys)
    #expect(s.keys.route(.down(49, 5, false)))
    try await t.a.until { s.jobsOn != nil }
    _ = s.keys.route(.up(49))
    _ = s.keys.route(.flags(0))
    #expect(s.keys.route(.down(49, 5, false)))
    try await t.a.until { s.jobsOn == nil }
    #expect(s.pressClash(keys, s.keys.bindings, agent: s.agentShortcut) == nil)
    s.library.preferences.jobBinding = keys
    var taking = s.keys.bindings
    taking[.pause] = keys
    s.keys.bindings[.pause] = BindingKey(1, 35)
    #expect(s.pressClash(keys, taking, agent: s.agentShortcut)?.contains("turns jobs on") == true)
    await t.end()

    let plain = try TakeBench()
    #expect(plain.s.jobShortcut == nil && plain.s.keys.jobKey == nil)
    #expect(!plain.s.keys.route(.down(49, 5, false)))
    #expect(plain.s.highlightClick == "Speak and highlight")
    await plain.end()
  }

  @Test func duringAnotherRecordingTheCircleStillHighlightsAndTheTourIsAsItWas() async throws {
    let t = try await JobBench(), s = t.s
    try await t.on()
    s.act(.lock)
    #expect(s.highlightClick == "Highlight")
    s.clickHighlight()
    #expect(s.highlightOn && s.phase == .recording && s.jobsOn != nil)
    s.discard()
    (s.mic, s.access, s.keysReady, s.screen) = (true, true, true, true)
    s.startTour()
    s.followEar()
    #expect(s.jobsOn == nil && s.helper == nil && s.highlightClick == "Speak and highlight")
    s.endTour()
    await t.end()
  }

  @Test func theGreenButtonStaysInSight() async throws {
    let t = try await JobBench(), s = t.s
    try await t.on()
    let look = WidgetLookTests()
    #expect(WidgetSize.shows(s) == .rest && WidgetSize.of(s) == NSSize(width: 106, height: 28))
    try look.capture(s, "jobs-1-resting")
    s.widgetHovered = true
    try look.capture(s, "jobs-2-open", tip: .highlight)
    s.widgetHovered = false
    s.toast("Nothing to paste yet", "text.badge.minus")
    try look.capture(s, "jobs-3-receipt")
    await t.end()
  }

  @Test func theWordsGoOutWhileTheyAreSaid() async throws {
    let t = try await JobBench(), s = t.s
    var words = "tidy the", parts = 0
    s.hearPart = { _ in
      parts += 1
      return (words, [])
    }
    try await t.on()
    t.play(1)
    t.speak(1)
    try await t.a.until { t.told == ["hearing", "hearing tidy the"] }
    // The same words are not sent again.
    let before = parts
    try await Task.sleep(nanoseconds: 400_000_000)
    t.speak(0.2)
    try await t.a.until { parts > before }
    words = "tidy the desktop"
    try await Task.sleep(nanoseconds: 400_000_000)
    t.speak(0.2)
    try await t.a.until { t.told.last == "hearing tidy the desktop" }
    t.b.answers = [.success("tidy the desktop now")]
    t.play(1)
    try await t.a.until { t.jobs.count == 1 }
    #expect(
      t.told == ["hearing", "hearing tidy the", "hearing tidy the desktop", "job tidy the desktop now"])
    await t.end()
  }

  @Test func noWordsSoFarFollowTheirJobAndASlowOneDoesNotHoldItUp() async throws {
    let t = try await JobBench(), s = t.s
    var release: CheckedContinuation<Void, Never>?, parts = 0
    s.hearPart = { _ in
      parts += 1
      await withCheckedContinuation { release = $0 }
      return ("too late", [])
    }
    try await t.on()
    t.play(1)
    t.speak()
    try await t.a.until { release != nil }
    // Only one at a time.
    t.speak()
    t.b.answers = [.success("In time.")]
    t.play(1)
    try await t.a.until { t.jobs == ["job In time."] }
    release?.resume()
    try await Task.sleep(nanoseconds: 200_000_000)
    #expect(parts == 1, "\(parts)")
    #expect(t.told == ["hearing", "job In time."], "\(t.told)")
    await t.end()
  }

  @Test func noWordsSoFarWhileAFinishedTakeWaits() async throws {
    let t = try await JobBench(), s = t.s
    var parts = 0
    s.hearPart = { _ in
      parts += 1
      return ("two", [])
    }
    try await t.on()
    t.play(1)
    t.speak(0.4)
    try await t.a.until { parts == 1 }
    t.play(1)
    // The first is still with the engine, and the second begins.
    try await Task.sleep(nanoseconds: 400_000_000)
    t.speak()
    #expect(parts == 1)
    t.b.answers = [.success("One.")]
    try await t.a.until { t.told.count >= 5 }
    #expect(t.told == ["hearing", "hearing two", "hearing", "job One.", "hearing"])
    t.speak(0.2)
    try await t.a.until { t.told.last == "hearing two" }
    await t.end()
  }

  @Test func theJobHasTheWordsAsSaidAndHistoryTheRewrite() async throws {
    let t = try await JobBench(), s = t.s
    s.library.preferences.mode = .polished
    s.library.terms = [Term("cube", "Kube")]
    s.hearPart = { _ in ("um the cube", []) }
    try await t.on()
    t.play(1)
    t.speak()
    try await t.a.until { t.told.last == "hearing um the Kube" }
    t.b.answers = [.success("um delete the cube")]
    t.play(1)
    try await t.a.until { t.jobs == ["job um delete the Kube"] }
    // Cleaned, as a take is. Without a model, by the rules alone.
    try await t.b.until { s.library.entries.first?.model.contains(" · ") == true }
    #expect(s.library.entries.map(\.raw) == ["um delete the cube"])
    #expect(s.library.entries.map(\.clean) == ["Delete the Kube"])
    await t.end()
  }

  @Test func aLongSentenceIsNotHeardFromItsStartEveryTime() async throws {
    let t = try await JobBench(), s = t.s
    var long = false
    s.hearPart = { sound in
      if Double(sound.frameLength) / sound.format.sampleRate > Studio.partLongest {
        long = true
        return (
          "one two three", [.init("one", 1, 2), .init("two", 8, 9), .init("three", 15, 16)])
      }
      return (long ? "three four" : "one", [])
    }
    try await t.on()
    t.play(1)
    t.speak(1)
    try await t.a.until { t.told.last == "hearing one" }
    try await Task.sleep(nanoseconds: 400_000_000)
    t.speak(15)
    try await Task.sleep(nanoseconds: 400_000_000)
    t.speak(0.2)
    try await t.a.until { t.told.last == "hearing one two three" }
    try await Task.sleep(nanoseconds: 400_000_000)
    t.speak(0.2)
    try await t.a.until { t.told.last == "hearing one two three four" }
    #expect(t.ear.asked.last! < t.ear.asked.max()! - 8)
    await t.end()
  }

  @Test func whatCameToNothingIsSaidToBeNothing() async throws {
    let t = try await JobBench(), s = t.s
    s.hearPart = { _ in throw NoSpeech() }
    try await t.on()
    // A cough.
    t.sentence()
    t.b.answers = [.failure(NoSpeech())]
    try await t.a.until { t.told == ["hearing", "heard nothing"] }
    #expect(s.message.isEmpty || s.receipt.isEmpty)
    // A hum.
    t.play(3) { _ in -35 }
    try await t.a.until { t.told.suffix(2) == ["hearing", "heard nothing"] }
    #expect(t.told.count == 4)
    // A dictation takes the microphone.
    t.play(2)
    t.speak()
    s.act(.toggle)
    try await t.a.until { t.a.heard.suffix(2) == ["heard nothing", "quiet"] }
    #expect(t.jobs.isEmpty && s.receipt.isEmpty)
    s.discard()
    await t.end()
  }

  @Test func nothingIsHeardSoFarWithoutJobs() async throws {
    let t = try await JobBench(), s = t.s
    var parts = 0
    s.hearPart = { _ in
      parts += 1
      return ("words", [])
    }
    t.speak()
    #expect(parts == 0 && !t.ear.running)
    s.act(.toggle)
    t.speak()
    try t.b.finish()
    t.b.answers = [.success("Plain words.")]
    try await t.b.until { t.b.box.text == "Plain words." && s.phase == .idle }
    #expect(parts == 0 && t.told.isEmpty && t.ear.asked.isEmpty)
    await t.end()
  }

  /// The real recorder, on the test player: it goes on in a new file that begins with the end of
  /// the one before, and says how loud it was.
  @Test func theRecorderRollsIntoANewFileWithTheLastSecond() async throws {
    let folder = temporaryFolder()
    try Files.dir(folder)
    defer { try? Files.fm.removeItem(at: folder) }
    let recorder = Recorder()
    recorder.fixtureInput = DraftTests.speech
    recorder.keepsTail = 1
    #expect(recorder.heard(from: 0) == nil)
    defer { recorder.stop() }
    let first = folder.appendingPathComponent("1.wav"), next = folder.appendingPathComponent("2.wav")
    recorder.start(first) { #expect($0 == nil) }
    for _ in 0..<800 where recorder.elapsed < 1.5 { try await Task.sleep(nanoseconds: 10_000_000) }
    let level = try #require(recorder.takeLevel())
    #expect(level < 0 && level > -100)
    // The sound so far, while it is written.
    let whole = try #require(recorder.heard(from: 0))
    #expect(Double(whole.frameLength) / whole.format.sampleRate >= 1.4)
    let late = try #require(recorder.heard(from: 1))
    let part = Double(late.frameLength) / late.format.sampleRate
    #expect(part >= 0.4 && Double(whole.frameLength) / whole.format.sampleRate - part >= 0.9)
    try recorder.roll(to: next)
    let rolled = try #require(recorder.heard(from: 0))
    #expect(Double(rolled.frameLength) / rolled.format.sampleRate < 1.3)
    recorder.stop()
    #expect(DraftSound.seconds(first) >= 1.4)
    #expect(DraftSound.seconds(next) >= 0.9 && DraftSound.seconds(next) < 1.3)
    #expect(throws: (any Error).self) { try recorder.roll(to: first) }
  }
}
