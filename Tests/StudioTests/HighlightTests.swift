import AppKit
import DictationCore
import Testing

@testable import Studio

/// Highlighting is a switch inside a recording, with a key to hold and a circle to click.
@Suite(.serialized) @MainActor struct HighlightTests {

  // MARK: The key

  /// Real key routing and timing, with a stand-in for the recorder.
  private final class Bench {
    let keys = Keys()
    var phase = Phase.idle, locked = false, agent = false, filming = false, changes = 0
    var log = [String]()
    init() {
      keys.highlightKey = BindingKey(1)
      keys.agentKey = .init(3)
      keys.sendKey = SendShortcut.standard
      keys.now = { 0 }
      keys.phase = { [weak self] in self?.phase ?? .idle }
      keys.locked = { [weak self] in self?.locked ?? false }
      keys.filming = { [weak self] in self?.filming ?? false }
      keys.agentTake = { [weak self] in self?.agent ?? false }
      keys.onHold = { [weak self] in self?.handle("dictate", $0) }
      keys.onAgentHold = { [weak self] in self?.handle("agent", $0) }
      keys.onHoldInterrupted = { [weak self] in self?.log.append("interrupted") }
      keys.onAgentInterrupted = { [weak self] in self?.log.append("interrupted") }
      keys.onAction = { [weak self] in self?.log.append("action \($0)") }
      keys.onSend = { [weak self] in self?.log.append("send") }
      keys.onHighlight = { [weak self] in self?.changes += 1 }
    }
    private func handle(_ name: String, _ effect: HoldEffect) {
      log.append("\(name) \(effect)")
      if effect == .start { (phase, agent) = (.recording, name == "agent") }
      if effect == .lock { (phase, locked) = (.recording, true) }
      if effect == .finish || effect == .cancel { (phase, agent, locked) = (.idle, false, false) }
    }
    func wait(_ what: () -> Bool) async throws {
      for _ in 0..<500 where !what() { try await Task.sleep(nanoseconds: 10_000_000) }
      // And a little longer for what should not come.
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    /// True when the app in front got none of it.
    func press(_ event: KeyEvent) -> Bool { keys.route(event) }
  }

  @Test func itJoinsTheHeldKeysWithoutEndingTheTake() async throws {
    let b = Bench()
    #expect(!b.press(.flags(10)))
    try await b.wait { b.phase == .recording }
    // ⌃ comes and goes, twice. Nothing is swallowed, sent or finished.
    for _ in 0..<2 {
      #expect(!b.press(.flags(11)) && b.keys.highlighting)
      #expect(!b.press(.flags(10)) && !b.keys.highlighting)
    }
    try await b.wait { b.changes == 4 }
    #expect(b.log == ["dictate start"] && b.phase == .recording && b.changes == 4)
    // Letting go of the keys to talk ends it, with ⌃ still down.
    _ = b.press(.flags(11))
    _ = b.press(.flags(1))
    try await b.wait { b.log.count == 2 }
    #expect(b.log == ["dictate start", "dictate finish"])
    _ = b.press(.flags(0))
    #expect(!b.keys.highlighting)
  }
  /// People press the keys in any order, or all at once. Here with ⇧.
  @Test func itMayGoDownBeforeOrTogetherWithTheKeysToTalk() async throws {
    for order in [[4, 14], [14], [2, 6, 14], [4, 6, 14]] {
      let b = Bench()
      b.keys.highlightKey = .init(4)
      for mods in order { #expect(!b.press(.flags(mods))) }
      try await b.wait { b.phase == .recording }
      #expect(b.log == ["dictate start"] && b.keys.highlighting, "\(order)")
      #expect(!b.press(.flags(10)) && !b.keys.highlighting)
      _ = b.press(.flags(0))
      try await b.wait { b.log.count == 2 }
      #expect(b.log == ["dictate start", "dictate finish"], "\(order)")
    }
    // With another key it is the shortcut of some other app, and nothing records.
    let b = Bench()
    b.keys.highlightKey = .init(4)
    _ = b.press(.flags(14))
    #expect(!b.press(.down(2, 14, false)))
    try await Task.sleep(nanoseconds: 200_000_000)
    #expect(b.log.isEmpty && b.phase == .idle && !b.keys.highlighting)
    // Agent mode is held with ⌃⌥, so with ⌃ to highlight those three together stay nothing.
    let c = Bench()
    _ = c.press(.flags(11))
    try await Task.sleep(nanoseconds: 200_000_000)
    #expect(c.log.isEmpty && !c.keys.highlighting)
  }
  @Test func spaceStillGoesHandsFreeWhileHighlighting() async throws {
    let b = Bench()
    _ = b.press(.flags(10))
    try await b.wait { b.phase == .recording }
    _ = b.press(.flags(11))
    #expect(b.press(.down(49, 11, false)) && b.press(.up(49)))
    #expect(b.keys.highlighting)
    try await b.wait { b.locked }
    _ = b.press(.flags(0))
    try await b.wait { b.log.count > 1 }
    #expect(b.log == ["dictate start", "dictate lock"] && b.phase == .recording)
    #expect(!b.keys.highlighting)
  }
  @Test func handsFreeItWatchesAndLeavesTheAppItsOwnShortcuts() async throws {
    let b = Bench()
    (b.phase, b.locked) = (.recording, true)
    #expect(!b.press(.flags(1)) && b.keys.highlighting)
    // Scrolling on goes with circling. ⌃C and ⌃click are for the app in front.
    #expect(!b.keys.route(.pointer, scroll: true) && b.keys.highlighting)
    #expect(!b.press(.down(8, 1, false)) && !b.press(.up(8)) && !b.keys.highlighting)
    _ = b.press(.flags(0))
    #expect(!b.press(.flags(1)) && b.keys.highlighting)
    #expect(!b.press(.pointer) && !b.keys.highlighting)
    _ = b.press(.flags(0))
    try await b.wait { b.changes == 4 }
    #expect(b.log.isEmpty && b.phase == .recording)
  }
  @Test func outsideARecordingAndInTalkAndSendItIsNothing() async throws {
    let b = Bench()
    _ = b.press(.flags(1))
    #expect(!b.keys.highlighting)
    _ = b.press(.flags(0))
    for mods in [1, 3, 11] { _ = b.press(.flags(mods)) }
    #expect(b.press(.down(2, 11, false)) && b.press(.up(2)))
    b.phase = .recording
    #expect(!b.keys.highlighting)
    _ = b.press(.flags(0))
    try await b.wait { b.log.contains("send") }
    #expect(b.log.filter { $0 == "send" }.count == 1 && b.changes == 0)
  }
  @Test func itWorksInAVideoAndEndsWhenKeysCanNoLongerBeSeen() {
    let b = Bench()
    b.filming = true
    _ = b.press(.flags(1))
    #expect(b.keys.highlighting)
    b.keys.endLearn()
    #expect(!b.keys.highlighting)
  }

  // MARK: Choosing the key

  @Test func aKeyThatClashesIsRefusedAndAChosenOneIsKept() throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    s.keysReady = true
    s.updateAgentKey()
    #expect(s.highlightShortcut == BindingKey(4) && s.keys.highlightKey == BindingKey(4))
    func learn(_ chord: BindingKey) throws {
      s.message = ""
      s.learnHighlight()
      #expect(s.learningHighlight)
      let keys = try #require(s.keys.learn)
      s.keys.endLearn()
      keys(chord)
      #expect(!s.learningHighlight)
    }
    for refused in [BindingKey(8), BindingKey(2), BindingKey(10), BindingKey(3), BindingKey(0, 8), BindingKey(1, 8)] {
      try learn(refused)
      #expect(!s.message.isEmpty && s.library.preferences.highlightBinding == nil, "\(refused.label)")
    }
    try learn(BindingKey(1))
    #expect(s.message.isEmpty && s.highlightShortcut == BindingKey(1) && s.keys.highlightKey == BindingKey(1))
    #expect(s.featureKeys["highlight"] == BindingKey(1).label)
    // It is kept, and the keys to record cannot take it.
    let data = try JSONEncoder().encode(s.library.preferences)
    #expect(try JSONDecoder().decode(Preferences.self, from: data).highlightBinding == BindingKey(1))
    s.learn(.toggle)
    let keys = try #require(s.keys.learn)
    s.keys.endLearn()
    keys(BindingKey(9))
    #expect(s.message.contains("highlights") && s.keys.bindings[.toggle] == BindingKey(10))
  }
  @Test func withoutAChoiceItMakesRoomForTheRecordingKeys() {
    var bindings = BindingKey.defaults
    #expect(HighlightShortcut.resolve(chosen: nil, bindings: bindings) == BindingKey(4))
    bindings[.toggle] = BindingKey(6)
    bindings[.lock] = BindingKey(6, 49)
    #expect(HighlightShortcut.resolve(chosen: nil, bindings: bindings) == BindingKey(1))
    #expect(HighlightShortcut.resolve(chosen: BindingKey(4), bindings: bindings) == BindingKey(1))
  }
  @Test func shiftHighlightsAndATypedCapitalDoesNot() async throws {
    let b = Bench()
    b.keys.highlightKey = HighlightShortcut.standard
    (b.phase, b.locked) = (.recording, true)
    #expect(!b.press(.flags(4)) && b.keys.highlighting)
    // The letter goes to the app in front, and the line is gone with it.
    #expect(!b.press(.down(0, 4, false)) && !b.press(.up(0)) && !b.keys.highlighting)
    _ = b.press(.flags(0))
    // ⌃⌥ with ⇧ added is not the highlight key alone.
    for mods in [1, 3, 7] { _ = b.press(.flags(mods)) }
    #expect(!b.keys.highlighting)
    _ = b.press(.flags(0))
    try await b.wait { b.changes == 2 }
    #expect(b.log.isEmpty && b.phase == .recording)
  }

  // MARK: The circle

  @Test func atRestOneClickSpeaksAndHighlights() async throws {
    let b = try TakeBench(), s = b.s
    s.clickHighlight()
    #expect(s.phase == .recording && s.recordingLocked && s.highlightOn)
    #expect(try b.circle() == 1 && s.agentTake)
    try b.finish()
    #expect(!s.highlightOn && !s.highlights)
    // Never green while nothing records.
    b.answers = [.success("Make this bigger.")]
    try await b.until { s.phase == .idle && s.shelf != nil }
    await b.end()
  }
  @Test func duringARecordingItSwitchesForThatRecordingOnly() async throws {
    let b = try TakeBench(), s = b.s
    s.act(.lock)
    #expect(!s.highlightOn)
    for on in [true, false, true] {
      s.clickHighlight()
      #expect(s.highlightOn == on && s.phase == .recording)
    }
    try b.finish()
    #expect(!s.highlightOn && s.jobs.first?.agent == false)
    b.answers = [.success("One.")]
    try await b.until { s.phase == .idle && s.jobs.isEmpty }
    // The next one starts without it, and so does one that was cancelled with it on.
    s.act(.lock)
    #expect(s.phase == .recording && !s.highlights)
    s.clickHighlight()
    s.act(.cancel)
    #expect(!s.highlightOn)
    await b.end()
  }
  @Test func aVideoStartsWithoutItAndSwitchesItOffAtTheEnd() async throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    s.record()
    try await b.until { s.snapFilmRunning }
    #expect(!s.highlightOn)
    s.clickHighlight()
    #expect(s.highlightOn && s.phase == .idle && s.snapState == .filming)
    s.finishSnap()
    #expect(!s.highlightOn)
    try await b.until { s.shownSnap != nil }
  }
  @Test func aCircleThatWasKeptOnBeforeTheUpdateStaysOff() {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    s.defaults.set(true, forKey: "highlightOn")
    s.setUpHighlight()
    #expect(!s.highlightOn && !s.highlights)
  }
  @Test func theCircleSaysWhatAClickDoes() {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    #expect(s.highlightClick == "Speak and highlight")
    s.phase = .recording
    #expect(s.highlightClick == "Highlight")
    s.highlightOn = true
    #expect(s.highlightClick == "Stop highlighting")
    (s.phase, s.highlightOn, s.snapState) = (.idle, false, .filming)
    #expect(s.highlightClick == "Highlight")
  }
  @Test func theLineIsThereOnlyInARecordingThatHighlights() {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    s.highlightOn = true
    #expect(s.pointerLine == .gone)
    s.phase = .recording
    #expect(s.pointerLine == .drawn)
    s.highlightOn = false
    #expect(s.pointerLine == .gone)
    s.highlightHeld = true
    #expect(s.pointerLine == .drawn)
    for phase in [Phase.paused, .transcribing, .cleaning] {
      s.phase = phase
      #expect(s.pointerLine == .gone)
    }
  }
  @Test func theNoteNamesTheKeyOnlyWhileItIsOfUse() {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    #expect(s.hintedKey == nil)
    s.phase = .recording
    #expect(s.hintedKey == BindingKey(4).label)
    s.library.preferences.highlightBinding = BindingKey(1)
    #expect(s.hintedKey == BindingKey(1).label)
    s.highlightHeld = true
    #expect(s.hintedKey == nil)
    s.highlightHeld = false
    s.highlightOn = true
    #expect(s.hintedKey == nil)
    s.highlightOn = false
    s.setHighlightHint(false)
    #expect(s.hintedKey == nil && s.library.preferences.highlightHint == false)
    s.setHighlightHint(true)
    #expect(s.hintedKey != nil && s.library.preferences.highlightHint == nil)
    s.phase = .idle
    #expect(s.hintedKey == nil)
  }
  @Test func theNoteIsASmallTipThatLetsClicksThrough() {
    let panel = PointerHint.make(BindingKey(4).label)
    defer { panel.close() }
    #expect(panel.ignoresMouseEvents && !panel.canBecomeKey && !panel.isVisible)
    #expect(panel.frame.height <= 26 && panel.frame.width < 180 && panel.frame.width > 80)
    #expect(HighlightHint.text(BindingKey(4).label) == "⇧ highlight · ⇧⇧ picture")
    let two = BindingKey(3).label
    #expect(HighlightHint.text(two) == "\(two) highlight · \(two) twice picture")
  }

  // MARK: What a take becomes

  @Test func aFirstCircleHalfwayMakesAllOfItAPrompt() async throws {
    let b = try TakeBench(), s = b.s
    s.act(.lock)
    #expect(s.phase == .recording && !s.agentTake && !s.inSession)
    // With highlighting off nothing is found.
    #expect(try b.circle() == nil && s.captured.isEmpty)
    _ = s.keys.route(.flags(4))
    try await b.until { s.highlightHeld }
    // Holding the key alone is not a prompt yet.
    #expect(!s.agentTake)
    #expect(try b.circle() == 1 && s.agentTake && s.inSession)
    _ = s.keys.route(.flags(0))
    try await b.until { !s.highlightHeld }
    #expect(s.agentTake && s.inSession && !s.highlightOn)
    try b.finish()
    b.answers = [.success("Said before. Make this bigger.")]
    try await b.until { s.phase == .idle && s.shelf != nil }
    #expect(s.shelf?.words == "Said before. Make this bigger." && s.shelf?.shots.count == 1)
    #expect(b.box.text.isEmpty)
    await b.end()
  }
  @Test func withNothingCircledItIsAnOrdinaryDictation() async throws {
    let b = try TakeBench(), s = b.s
    // With the circle on, hands-free or not, and with the keys Magic Capture had.
    let starts: [(String, () -> Void)] = [
      ("Click.", { s.act(.toggle) }), ("Free.", { s.act(.lock) }),
      ("Old.", { s.agentGesture(.start) }), ("Older.", { s.agentGesture(.lock) }),
    ]
    for (name, start) in starts {
      start()
      if name == "Click." || name == "Free." { s.clickHighlight() }
      #expect(s.phase == .recording && s.highlights, "\(name)")
      try b.finish()
      #expect(s.jobs.first?.agent == false, "\(name)")
      b.answers.append(.success(name))
      try await b.until { s.phase == .idle && s.jobs.isEmpty }
      #expect(s.shelf == nil && b.box.text.hasSuffix(name), "\(b.box.text)")
      #expect(!s.agentTake && !s.highlight.byAgent && !s.highlightHeld)
    }
    #expect(s.library.entries.count == 4)
    await b.end()
  }
  @Test func turningItOffHalfwayKeepsWhatWasCircled() async throws {
    let b = try TakeBench(), s = b.s
    s.agentGesture(.lock)
    #expect(s.highlights && !s.highlightOn)
    // The circle shows on, so a click turns it off, also with the old keys.
    s.clickHighlight()
    #expect(!s.highlights && !s.agentTake)
    s.clickHighlight()
    #expect(try b.circle() == 1)
    s.clickHighlight()
    #expect(!s.highlights && s.agentTake)
    #expect(try b.circle() == nil)
    try b.finish()
    b.answers = [.success("This.")]
    try await b.until { s.phase == .idle && s.shelf != nil }
    #expect(s.shelf?.shots.map(\.number) == [1])
    await b.end()
  }
  @Test func talkAndSendPressesReturnOnlyForPlainWords() async throws {
    let b = try TakeBench(), s = b.s
    s.act(.toggle)
    s.clickHighlight()
    #expect(try b.circle() == 1)
    try b.finish(sending: true)
    b.answers = [.success("Look at this.")]
    try await b.until { s.phase == .idle && s.shelf != nil }
    #expect(b.box.returns.isEmpty && s.shelf?.words == "Look at this.")
    await b.end()
  }
  // MARK: In a video

  @Test func theLineIsInAVideoAndNotInOneOfASession() async throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    s.ownWindows = { [77] }
    s.trail.show(.ready)
    defer { s.trail.stop() }
    let line = Set(s.trail.windows)
    #expect(!line.isEmpty)
    s.record()
    try await b.until { s.snapFilmRunning }
    // It is let into the video from the start, and drawn when highlighting begins.
    #expect(s.pointerLine == .ready && s.hintedKey != nil && b.film.hidden == [77])
    s.clickHighlight()
    #expect(s.pointerLine == .drawn && s.hintedKey == nil && s.snapState == .filming)
    s.finishSnap()
    try await b.until { s.shownSnap != nil }
    #expect(s.pointerLine == .gone)

    // While words are recorded the circles become pictures, and the video stays clean.
    (s.phase, s.recordingLocked, s.agentTake) = (.recording, true, true)
    b.film.hidden = []
    s.capture(.screen, video: true)
    try await b.until { s.snapFilmRunning }
    #expect(line.isSubset(of: Set(b.film.hidden)))
    s.finishSnap()
    try await b.until { s.snapState == .off }
    s.phase = .idle
  }
  @Test func aTypedCapitalInAVideoOfOneWindowSaysNothing() async throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    s.setUpHighlight()
    s.keys.highlightKey = HighlightShortcut.standard
    s.keys.filming = { true }
    s.film(.window(5, NSScreen.screens[0]))
    try await b.until { s.snapFilmRunning }
    _ = s.keys.route(.flags(4))
    _ = s.keys.route(.down(0, 4, false))
    _ = s.keys.route(.flags(0))
    try await Task.sleep(nanoseconds: 600_000_000)
    #expect(s.filmNote == nil)
    // Held on its own it is meant, and gets the answer.
    _ = s.keys.route(.flags(4))
    try await b.until { s.filmNote?.contains("window") == true }
    _ = s.keys.route(.flags(0))
    s.finishSnap()
    try await b.until { s.shownSnap != nil }
  }
  @Test func aVideoOfOneWindowSaysItCannotHaveTheLine() async throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    s.film(.window(5, NSScreen.screens[0]))
    try await b.until { s.snapFilmRunning }
    #expect(s.pointerLine == .gone && s.hintedKey == nil && s.filmNote == nil)
    s.clickHighlight()
    #expect(s.pointerLine == .gone && s.filmNote?.contains("window") == true)
    s.finishSnap()
    try await b.until { s.shownSnap != nil }
  }
}
