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
    (elapsed, running) = (0, true)
    try? write(path)
  }
  func stop() { running = false }
  func roll(to path: URL) throws { try write(path) }
  func takeLevel() -> Double? {
    defer { level = nil }
    return level
  }
}

@MainActor private struct JobBench {
  let b: TakeBench, a: AddOnBench, ear = FakeEar()
  var s: Studio { b.s }
  init(wait: Double = 10) async throws {
    (b, a) = (try TakeBench(), try await AddOnBench(wait: wait))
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
  func end() async {
    a.end()
    await b.end()
  }
}

@Suite(.serialized) @MainActor struct JobTests {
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

  /// The real recorder, on the test player: it goes on in a new file that begins with the end of
  /// the one before, and says how loud it was.
  @Test func theRecorderRollsIntoANewFileWithTheLastSecond() async throws {
    let folder = temporaryFolder()
    try Files.dir(folder)
    defer { try? Files.fm.removeItem(at: folder) }
    let recorder = Recorder()
    recorder.fixtureInput = DraftTests.speech
    recorder.keepsTail = 1
    defer { recorder.stop() }
    let first = folder.appendingPathComponent("1.wav"), next = folder.appendingPathComponent("2.wav")
    recorder.start(first) { #expect($0 == nil) }
    for _ in 0..<800 where recorder.elapsed < 1.5 { try await Task.sleep(nanoseconds: 10_000_000) }
    let level = try #require(recorder.takeLevel())
    #expect(level < 0 && level > -100)
    try recorder.roll(to: next)
    recorder.stop()
    #expect(DraftSound.seconds(first) >= 1.4)
    #expect(DraftSound.seconds(next) >= 0.9 && DraftSound.seconds(next) < 1.3)
    #expect(throws: (any Error).self) { try recorder.roll(to: first) }
  }
}
