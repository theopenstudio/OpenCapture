import AppKit
import DictationCore
import Testing

@testable import Studio

/// A text box that notes whether Return was pressed in it.
private final class Box: ReturnAccess {
  var text = "", selection = NSRange(location: 0, length: 0), returns = 0, current = true
  var accepts = true, textAtReturn = ""
  func read() -> FieldState? { current ? FieldState(text, selection) : nil }
  func select(_ range: NSRange) -> Bool {
    selection = range
    return true
  }
  func replaceSelected(_ value: String) -> Bool {
    guard accepts else { return false }
    text = (text as NSString).replacingCharacters(in: selection, with: value)
    selection = NSRange(location: selection.location + (value as NSString).length, length: 0)
    return true
  }
  func isPasteTargetCurrent() -> Bool { current }
  func pressReturn() -> Bool {
    returns += 1
    textAtReturn = text
    return true
  }
}

private final class Board: ClipboardSink {
  var text = ""
  func put(_ value: String) -> Bool {
    text = value
    return true
  }
}

@MainActor struct TalkAndSendTests {
  private let chord = SendShortcut.standard  // ⌃⌥⌘D

  private func deliver(_ box: Box?, finished: Box) throws -> (Destination?, DeliveryResult, Destination) {
    let from = try #require(Destination(finished))
    let target = box.flatMap(Destination.init)
    let result = Delivery().send(
      "Hello.", id: UUID(), to: target, clipboard: Board(), now: 0, countdown: 5)
    return (target, result, from)
  }

  @Test func returnFollowsOnlyWordsThatArrived() throws {
    let box = Box()
    let (target, result, from) = try deliver(box, finished: box)
    #expect(try #require(target).pressReturn(after: result, finishedAt: from))
    #expect(box.returns == 1 && box.textAtReturn == "Hello.")

    // A box that did not take the words, so they were copied instead.
    let refusing = Box()
    refusing.accepts = false
    let failed = try deliver(refusing, finished: refusing)
    #expect(!(try #require(failed.0).pressReturn(after: failed.1, finishedAt: failed.2)))
    // Only sent, not seen to arrive.
    for result in [DeliveryResult.pasteDispatched, .clipboard, .retained, .duplicate] {
      #expect(!(try #require(target).pressReturn(after: result, finishedAt: from)))
    }
    #expect(refusing.returns == 0 && box.returns == 1)
  }
  @Test func returnIsNotPressedOnceFocusHasMoved() throws {
    let first = Box(), second = Box()
    second.current = true
    let (target, result, from) = try deliver(second, finished: first)
    // The caret left the box the take was finished in.
    first.current = false
    #expect(!(try #require(target).pressReturn(after: result, finishedAt: from)))
    // And it left the box the words went to.
    first.current = true
    second.current = false
    #expect(!(try #require(target).pressReturn(after: result, finishedAt: from)))
    #expect(second.returns == 0)
  }

  // MARK: The keys

  /// Real routing and timing, with a stand-in for the recorder.
  private final class Bench {
    let keys = Keys()
    var phase = Phase.idle, agentTake = false, locked = false, log = [String]()
    init(hold: Bool = true) {
      keys.usesHold = hold
      // A busy Mac must not make a quick press look slow.
      keys.now = { 0 }
      keys.agentKey = .init(3)
      keys.sendKey = SendShortcut.standard
      keys.phase = { [unowned self] in phase }
      keys.agentTake = { [unowned self] in agentTake }
      keys.locked = { [unowned self] in locked }
      keys.onHold = { [unowned self] in handle("dictate", $0) }
      keys.onAgentHold = { [unowned self] in handle("agent", $0) }
      keys.onAgentInterrupted = { [unowned self] in
        log.append("agent interrupted")
        (phase, agentTake) = (.idle, false)
      }
      keys.onHoldInterrupted = { [unowned self] in
        log.append("hold interrupted")
        phase = .idle
      }
      keys.onAction = { [unowned self] in log.append("action \($0)") }
      keys.onSend = { [unowned self] in
        log.append("send")
        if phase == .idle { (phase, locked) = (.recording, true) } else { (phase, locked) = (.idle, false) }
      }
    }
    private func handle(_ name: String, _ effect: HoldEffect) {
      log.append("\(name) \(effect)")
      if effect == .start { (phase, agentTake) = (.recording, name == "agent") }
      if effect == .finish || effect == .cancel { (phase, agentTake) = (.idle, false) }
    }
    /// Longer than the hold waits before it starts.
    func settle(_ ms: UInt64 = 130) async throws { try await Task.sleep(nanoseconds: ms * 1_000_000) }
    /// A busy Mac delivers late, so wait for what is expected, then a little for what is not.
    func wait(_ count: Int) async throws {
      for _ in 0..<500 where log.count < count { try await settle(10) }
      try await settle()
    }
    /// A mouse button as Logi Options+ posts it: the modifiers one by one, the key, then up.
    func button(_ order: [Int]) {
      var mods = 0
      for bit in order {
        mods |= bit
        _ = keys.route(.flags(mods))
      }
      #expect(keys.route(.down(2, mods, false)))
      #expect(keys.route(.up(2)))
      for bit in order.reversed() {
        mods &= ~bit
        _ = keys.route(.flags(mods))
      }
    }
    /// The same with no report of the modifiers at all.
    func bareButton() {
      #expect(keys.route(.down(2, 11, false)))
      #expect(keys.route(.up(2)))
    }
    func holdDictation() async throws {
      _ = keys.route(.flags(2))
      _ = keys.route(.flags(10))
      try await wait(1)
    }
    func release() async throws {
      _ = keys.route(.flags(2))
      _ = keys.route(.flags(0))
      try await wait(2)
    }
  }
  private let orders = [[1, 2, 8], [1, 8, 2], [2, 1, 8], [2, 8, 1], [8, 1, 2], [8, 2, 1]]

  @Test func aMouseButtonNeverLeavesAHoldArmedOrStarted() async throws {
    for hold in [true, false] {
      let b = Bench(hold: hold)
      for order in orders {
        for press in 1...2 {
          b.button(order)
          try await b.wait(press)
        }
        #expect(b.log == ["send", "send"], "\(order) hold \(hold)")
        #expect(b.phase == .idle)
        b.log = []
      }
    }
  }
  @Test func aButtonThatReportsNoModifiersLeavesTheHoldsReady() async throws {
    let b = Bench()
    b.bareButton()
    try await b.wait(1)
    b.bareButton()
    try await b.wait(2)
    #expect(b.log == ["send", "send"])
    b.log = []
    // The very next hold must not be ignored.
    try await b.holdDictation()
    try await b.release()
    #expect(b.log == ["dictate start", "dictate finish"])
    b.log = []
    b.bareButton()
    try await b.wait(1)
    b.bareButton()
    try await b.wait(2)
    _ = b.keys.route(.flags(1))
    _ = b.keys.route(.flags(3))
    try await b.wait(3)
    _ = b.keys.route(.flags(0))
    try await b.wait(4)
    #expect(b.log == ["send", "send", "agent start", "agent finish"])
  }
  @Test func itFinishesATakeStartedByTheKeyboard() async throws {
    let b = Bench()
    // Hands-free, with the dictation modifiers passing by on the way.
    (b.phase, b.locked) = (.recording, true)
    b.button([8, 2, 1])
    try await b.wait(1)
    #expect(b.log == ["send"] && b.phase == .idle)
  }
  @Test func aChordTypedSlowlyTakesOverFromTheHoldItBegan() async throws {
    let b = Bench()
    try await b.holdDictation()
    #expect(b.phase == .recording)
    _ = b.keys.route(.flags(11))
    #expect(b.keys.route(.down(2, 11, false)) && b.keys.route(.up(2)))
    try await b.wait(3)
    _ = b.keys.route(.flags(0))
    try await b.wait(3)
    #expect(b.log == ["dictate start", "hold interrupted", "send"] && b.phase == .recording)
  }
  private func holdBench() -> (Bench, () -> [String]) {
    let b = Bench()
    b.keys.onSendUp = { [unowned b] held, started in
      b.log.append("up \(held.map { $0 >= Studio.sendTap ? "hold" : "tap" } ?? "lost") \(started)")
    }
    return (b, { b.log.filter { $0 != "send" } })
  }
  @Test func aHoldAndATapAreToldApart() async throws {
    // The key comes up first, the modifiers first, or no modifiers are reported at all.
    for (held, word) in [(0.1, "tap"), (0.9, "hold")] {
      for ending in 0..<3 {
        let (b, ups) = holdBench()
        if ending < 2 { _ = b.keys.route(.flags(11)) }
        #expect(b.keys.route(.down(2, 11, false), at: 10))
        // Autorepeat changes nothing.
        #expect(b.keys.route(.down(2, 11, true), at: 10.5))
        if ending == 1 {
          _ = b.keys.route(.flags(3), at: 10 + held)
          #expect(b.keys.route(.down(2, 3, true), at: 11))
        }
        #expect(b.keys.route(.up(2), at: 10 + held + (ending == 1 ? 0.6 : 0)))
        _ = b.keys.route(.flags(0))
        try await b.wait(2)
        #expect(b.log == ["send", "up \(word) true"] && ups().count == 1, "\(word) \(ending)")
      }
    }
  }
  @Test func aLostReleaseIsNoticed() async throws {
    let (b, _) = holdBench()
    #expect(b.keys.route(.down(2, 11, false), at: 10))
    b.keys.isKeyDown = { _ in true }
    b.keys.checkSendHold()
    try await b.wait(1)
    #expect(b.log == ["send"])
    b.keys.isKeyDown = { _ in false }
    b.keys.checkSendHold()
    try await b.wait(2)
    #expect(b.log == ["send", "up lost true"])
  }
  private let top = MouseButton(2, software: true)

  @Test func aMouseButtonIsHeldOrClicked() async throws {
    for (held, word) in [(0.1, "tap"), (0.9, "hold")] {
      let (b, _) = holdBench()
      b.keys.sendButton = top
      #expect(b.keys.mouseDown(top, at: 10))
      #expect(b.keys.mouse(top, up: false, at: 10.05))
      #expect(b.keys.mouse(top, up: true, at: 10 + held))
      try await b.wait(2)
      #expect(b.log == ["send", "up \(word) true"])
    }
  }
  @Test func otherButtonsAreLeftAlone() async throws {
    let (b, _) = holdBench()
    #expect(!b.keys.mouseDown(top, at: 1))
    b.keys.sendButton = top
    // The real wheel click has the same number but no software behind it.
    for other in [MouseButton(2, software: false), MouseButton(3, software: true)] {
      #expect(!b.keys.mouseDown(other, at: 1) && !b.keys.mouse(other, up: true, at: 2))
    }
    try await b.settle()
    #expect(b.log.isEmpty)
  }
  @Test func aMissedButtonReleaseIsNoticed() async throws {
    let (b, _) = holdBench()
    b.keys.sendButton = top
    #expect(b.keys.mouseDown(top, at: 1))
    b.keys.isButtonDown = { _ in false }
    b.keys.checkSendHold()
    try await b.wait(2)
    #expect(b.log == ["send", "up lost true"])
  }
  @Test func theButtonIsChosenByPressingIt() async throws {
    let bench = SnapBench()
    defer { bench.end() }
    let s = bench.s, side = MouseButton(3, software: false)
    var got: MouseButton?
    s.keys.learnButton = { got = $0 }
    // Left and right stay what they are.
    #expect(!s.keys.mouseDown(MouseButton(0, software: false), at: 1))
    #expect(s.keys.mouseDown(side, at: 1) && s.keys.mouse(side, up: true, at: 1.1))
    for _ in 0..<300 where got == nil { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(got == side && s.keys.learnButton == nil && side.label == "Mouse button 4")
    s.setSendButton(side)
    #expect(s.keys.sendButton == side && s.library.preferences.sendButton == side)
    s.setSendButton(nil)
    #expect(s.keys.sendButton == nil)
  }
  @Test func itReachesTheAppDuringSecureInputLikeTheOtherShortcuts() {
    for phase in [Phase.idle, .recording] {
      let chords = SecureInputChords.needed(
        phase: phase, holding: true, bindings: BindingKey.defaults, send: chord)
      #expect(chords.contains(chord))
    }
  }

  // MARK: Settings

  @Test func theKeysGiveWayToWhatThePersonChose() {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    #expect(s.sendShortcut == BindingKey(11, 2) && s.library.preferences.sendReturn == nil)
    s.updateAgentKey()
    #expect(s.keys.sendKey == chord)
    // Another action has the usual keys.
    s.keys.bindings[.recall] = chord
    #expect(s.sendShortcut == nil)
    s.library.preferences.sendBinding = BindingKey(11, 3)
    #expect(s.sendShortcut == BindingKey(11, 3) && s.chosenSendKeys == BindingKey(11, 3))
    #expect(s.pressClash(BindingKey(11, 3), [.recall: BindingKey(11, 3)], agent: nil) != nil)
    s.keys.bindings = BindingKey.defaults
    s.library.preferences.sendBinding = nil
    s.library.preferences.snapBinding = chord
    #expect(s.snapShortcut == chord && s.sendShortcut == nil)
  }
  @Test func oldLibrariesOpenWithReturnOn() throws {
    let old = try JSONEncoder().encode(Preferences())
    let read = try JSONDecoder().decode(Preferences.self, from: old)
    #expect(read.sendBinding == nil && read.sendReturn == nil)
  }
}

extension DesktopTests {
  /// Muted fixtures through the real local models, into a stand-in text box.
  /// Needs OPENCAPTURE_TEST_APP.
  @MainActor struct TalkAndSendTakeTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_TEST_APP"] != nil))
    func onlyThisShortcutSends() async throws {
      _ = NSApplication.shared
      let resources = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OPENCAPTURE_TEST_APP"]!)
        .appendingPathComponent("Contents/Resources")
      let audio = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Verification/Audio/dictation-1.wav")
      let directory = temporaryFolder()
      defer { try? FileManager.default.removeItem(at: directory) }
      let s = Studio(root: directory, resources: resources)
      s.keysReleased = {}
      s.clipboard = Board()
      var box = Box()
      s.destinationProvider = { box.current ? Destination(box) : nil }
      s.launch(interactive: false)
      defer { Task { await s.shutdown() } }
      func waitFor(_ predicate: () -> Bool, _ seconds: Double = 90) async throws {
        let until = s.uptime + seconds
        while !predicate() {
          if s.uptime > until { throw Issue("Timed out. " + s.message) }
          try await Task.sleep(nanoseconds: 30_000_000)
        }
      }
      try await waitFor({ s.ready })
      s.recorder.fixtureInput = audio
      func take(_ start: () -> Void, _ finish: () -> Void) async throws {
        box = Box()
        start()
        #expect(s.phase == .recording)
        try await Task.sleep(nanoseconds: 3_500_000_000)
        finish()
        try await waitFor({ s.phase == .idle })
        try await Task.sleep(nanoseconds: 400_000_000)
      }
      // Started and finished by the shortcut.
      try await take(s.talkAndSend, s.talkAndSend)
      #expect(!box.text.isEmpty && box.returns == 1 && box.textAtReturn == box.text)
      // Started by the keyboard, finished by the shortcut.
      try await take({ s.gesture(.start) }, s.talkAndSend)
      #expect(!box.text.isEmpty && box.returns == 1)
      // Started by the shortcut, finished by the checkmark.
      try await take(s.talkAndSend, { s.act(.toggle) })
      #expect(!box.text.isEmpty && box.returns == 0)
      // Keyboard dictation.
      try await take({ s.gesture(.start) }, { s.gesture(.finish) })
      #expect(!box.text.isEmpty && box.returns == 0)
      // Focus moved away while it was being written down.
      let first = Box()
      try await take(s.talkAndSend, {
        let last = box
        box = first
        s.talkAndSend()
        first.current = false
        box = last
      })
      #expect(!box.text.isEmpty && box.returns == 0 && first.returns == 0)
      // Cancelled and then kept.
      try await take(s.talkAndSend, {
        s.talkAndSend()
        s.act(.cancel)
        s.keep()
      })
      #expect(box.returns == 0)
      // Held: letting go sends. A tap leaves it recording.
      try await take(s.talkAndSend, { s.sendKeysUp(after: 3, started: true) })
      #expect(!box.text.isEmpty && box.returns == 1)
      try await take(s.talkAndSend, {
        s.sendKeysUp(after: 0.1, started: true)
        #expect(s.phase == .recording)
        s.talkAndSend()
      })
      #expect(box.returns == 1)
      // A lost release keeps the words and sends nothing.
      try await take(s.talkAndSend, { s.sendKeysUp(after: nil, started: true) })
      #expect(!box.text.isEmpty && box.returns == 0)
      // Turned off.
      s.library.preferences.sendReturn = false
      try await take(s.talkAndSend, s.talkAndSend)
      #expect(!box.text.isEmpty && box.returns == 0)
    }
  }
}
