import AppKit
import DictationCore
import Testing

@testable import Studio

/// The Snap shortcut, and Magic Capture pasting when it is let go.
@MainActor struct ModeTests {
  private func pause(_ ms: UInt64 = 130) async throws {
    try await Task.sleep(nanoseconds: ms * 1_000_000)
  }
  private let usual = BindingKey(12, 19)

  // MARK: The shortcut
  /// Real key routing and timing, with a stand-in for the recorder and the picker.
  private final class Bench {
    let keys = Keys()
    var phase = Phase.idle, agentTake = false, log = [String](), clock = 0.0
    init(snap: BindingKey) {
      keys.agentKey = .init(3)
      keys.snapKey = snap
      // A busy Mac must not make a quick press look slow.
      keys.now = { [unowned self] in clock }
      keys.phase = { [unowned self] in phase }
      keys.agentTake = { [unowned self] in agentTake }
      keys.onHold = { [unowned self] in handle("dictate", $0) }
      keys.onAgentHold = { [unowned self] in handle("agent", $0) }
      keys.onAgentInterrupted = { [unowned self] in
        log.append("interrupted")
        (phase, agentTake) = (.idle, false)
      }
      keys.onHoldInterrupted = { [unowned self] in
        log.append("hold interrupted")
        phase = .idle
      }
      keys.onAction = { [unowned self] in log.append("action \($0)") }
      keys.onSnap = { [unowned self] in log.append("snap") }
      keys.recordKey = PressShortcut.record.standard
      keys.recordFaceKey = PressShortcut.recordFace.standard
      keys.onRecord = { [unowned self] in log.append($0 ? "record with face" : "record") }
    }
    private func handle(_ name: String, _ effect: HoldEffect) {
      log.append("\(name) \(effect)")
      if effect == .start { (phase, agentTake) = (.recording, name == "agent") }
      if effect == .finish || effect == .cancel { (phase, agentTake) = (.idle, false) }
    }
  }

  @Test func theSnapChordFiresOnceAndIsSwallowedWhole() async throws {
    let b = Bench(snap: usual), keys = b.keys
    #expect(!keys.route(.flags(8)))
    #expect(!keys.route(.flags(12)))
    #expect(keys.route(.down(19, 12, false)))
    #expect(keys.route(.down(19, 12, true)) && keys.route(.down(19, 8, true)))
    #expect(keys.route(.up(19)))
    _ = keys.route(.flags(8))
    _ = keys.route(.flags(0))
    try await pause()
    #expect(b.log == ["snap"])
    // The key alone, or with other modifiers, belongs to the app in front.
    #expect(!keys.route(.down(19, 8, false)) && !keys.route(.up(19)))
  }
  /// ⌥⌘S starts with the dictation keys. Pressed slowly, dictation has begun by then.
  @Test func aSnapChordWithTheDictationKeysTakesOver() async throws {
    let b = Bench(snap: BindingKey(10, 1)), keys = b.keys
    _ = keys.route(.flags(10))
    for _ in 0..<300 where b.phase == .idle { try await pause(10) }
    #expect(b.phase == .recording)
    b.clock = 0.4
    #expect(keys.route(.down(1, 10, false)) && keys.route(.up(1)))
    _ = keys.route(.flags(0))
    for _ in 0..<300 where !b.log.contains("snap") { try await pause(10) }
    #expect(Array(b.log.prefix(3)) == ["dictate start", "hold interrupted", "snap"])
    #expect(b.phase == .idle && b.log.filter { $0 == "snap" }.count == 1)
  }
  @Test func theSnapChordDoesNothingWhileAShortcutIsLearned() async throws {
    let b = Bench(snap: usual)
    b.keys.learn = { _ in }
    #expect(!b.keys.route(.down(19, 12, false)))
    _ = b.keys.route(.up(19))
    try await pause(30)
    #expect(b.log.isEmpty)
  }
  @Test func theSnapChordLeavesTheHoldsAlone() async throws {
    let b = Bench(snap: usual), keys = b.keys
    func snap(_ chord: BindingKey) {
      #expect(keys.route(.down(chord.key!, chord.mods, false)))
      #expect(keys.route(.up(chord.key!)))
    }
    func release() async throws {
      _ = keys.route(.flags(0))
      try await pause(30)
    }
    snap(usual)
    try await release()
    for (mods, name) in [(10, "dictate"), (3, "agent")] {
      b.log = []
      _ = keys.route(.flags(mods))
      try await pause()
      // Swallowed during a take, and the take goes on until the keys are let go.
      b.keys.snapKey = .init(mods, 1)
      b.clock += 1.1
      snap(.init(mods, 1))
      try await release()
      #expect(b.log == ["\(name) start", "\(name) finish"])
      b.keys.snapKey = usual
    }
    // Pressed before a hold had started, it disarms that hold.
    for mods in [10, 3] {
      b.log = []
      b.keys.snapKey = .init(mods, 19)
      _ = keys.route(.flags(mods))
      snap(.init(mods, 19))
      try await pause()
      try await release()
      #expect(b.log == ["snap"])
    }
    // Agent keys that turn out to start the snap chord give way to it.
    b.log = []
    b.keys.snapKey = .init(3, 19)
    _ = keys.route(.flags(3))
    try await pause()
    snap(.init(3, 19))
    try await release()
    // The release reports a finish, which Studio ignores once the take is gone.
    #expect(b.log.prefix(3) == ["agent start", "interrupted", "snap"], "\(b.log)")
  }
  @Test func secureInputStillHearsTheSnapChord() {
    for phase in [Phase.idle, .recording] {
      #expect(
        SecureInputChords.needed(
          phase: phase, holding: true, bindings: BindingKey.defaults, snap: usual
        ).contains(usual))
    }
  }

  // MARK: The record keys
  private let records = [(BindingKey(10, 19), "record"), (BindingKey(14, 19), "record with face")]

  @Test func theRecordChordsFireOnceAndAreSwallowedWhole() async throws {
    for (chord, said) in records {
      let b = Bench(snap: usual), keys = b.keys
      // Pressed at once, before the hold on the same keys has begun.
      _ = keys.route(.flags(chord.mods))
      #expect(keys.route(.down(19, chord.mods, false)))
      #expect(keys.route(.down(19, chord.mods, true)) && keys.route(.up(19)))
      _ = keys.route(.flags(0))
      try await pause()
      #expect(b.log == [said], "\(b.log)")
    }
  }
  /// ⌥⌘2 starts with the dictation keys, and the face one passes them on the way.
  @Test func aRecordChordPressedSlowlyTakesOverFromAHold() async throws {
    for (chord, said) in records {
      for dictation in [true, false] {
        let b = Bench(snap: usual), keys = b.keys
        // Magic Capture uses ⌥⌘ when dictation has the other pair.
        if !dictation {
          keys.bindings[.toggle] = .init(3)
          keys.bindings[.lock] = .init(3, 49)
          keys.agentKey = .init(10)
        }
        _ = keys.route(.flags(10))
        for _ in 0..<300 where b.phase == .idle { try await pause(10) }
        b.clock = 0.4
        if chord.mods != 10 { _ = keys.route(.flags(chord.mods)) }
        #expect(keys.route(.down(19, chord.mods, false)) && keys.route(.up(19)))
        _ = keys.route(.flags(0))
        for _ in 0..<300 where !b.log.contains(said) { try await pause(10) }
        let gave = dictation ? "hold interrupted" : "interrupted"
        #expect(Array(b.log.filter { $0 != "dictate finish" && $0 != "agent finish" }.suffix(2)) == [gave, said], "\(b.log)")
      }
    }
  }
  @Test func aRecordChordIsHeardDuringADictationAndInASession() async throws {
    for (chord, said) in records {
      let b = Bench(snap: usual), keys = b.keys
      b.phase = .recording
      keys.locked = { true }
      // It adds the screen and takes it away. The dictation is not interrupted.
      #expect(keys.route(.down(19, chord.mods, false)) && keys.route(.up(19)))
      for _ in 0..<300 where b.log.isEmpty { try await pause(10) }
      #expect(b.log == [said], "\(b.log)")
      b.log = []
      // Snap and other keys that do nothing now still never reach the app in front.
      #expect(keys.route(.down(usual.key!, usual.mods, false)) && keys.route(.up(usual.key!)))
      try await pause(30)
      #expect(b.log.isEmpty, "\(b.log)")
      b.agentTake = true
      keys.sessionOn = { true }
      #expect(keys.route(.down(19, chord.mods, false)) && keys.route(.up(19)))
      for _ in 0..<300 where b.log.isEmpty { try await pause(10) }
      #expect(b.log == [said])
    }
    let b = Bench(snap: usual)
    b.keys.learn = { _ in }
    #expect(!b.keys.route(.down(19, 10, false)))
  }
  @Test func secureInputStillHearsTheRecordChords() {
    let wanted = records.map(\.0)
    let needed = SecureInputChords.needed(
      phase: .idle, holding: true, bindings: BindingKey.defaults, record: wanted)
    #expect(wanted.allSatisfy(needed.contains))
  }
  @Test func theRecordShortcutsGiveWayAndNeverMatch() throws {
    let b = try learner()
    defer { b.end() }
    let s = b.s, record = BindingKey(10, 19), face = BindingKey(14, 19)
    func press(_ which: PressShortcut, _ chord: BindingKey) {
      s.message = ""
      s.learnPress(which)
      #expect(s.learningPress == which)
      s.keys.learn?(chord)
      #expect(s.learningPress == nil)
    }
    s.updateAgentKey()
    #expect(s.keys.snapKey == usual && s.keys.recordKey == record && s.keys.recordFaceKey == face)
    // Snap takes the usual record keys, so that one simply has none.
    press(.snap, record)
    #expect(s.snapShortcut == record && s.keys.recordKey == nil && s.keys.recordFaceKey == face)
    #expect(s.message == Studio.needsKeys(.record))
    // Keys somebody picked cannot be picked again, or taken by another shortcut.
    press(.record, record)
    #expect(s.message.contains("overlaps") && s.library.preferences.recordBinding == nil)
    s.message = ""
    s.learn(.recall)
    s.keys.learn?(record)
    #expect(s.message.contains("Screen Snap") && s.keys.bindings[.recall] == .init(9, 9))
    press(.recordFace, .init(12, 21))
    s.message = ""
    s.learnAgent()
    s.keys.learn?(.init(12, 21))
    #expect(s.message.contains("Record with your face") && s.library.preferences.agentBinding == nil)
    // Dictation, Magic Capture and lone modifiers are refused.
    for taken in [BindingKey(9, 9), .init(10, 49), .init(3, 49), .init(10)] {
      press(.record, taken)
      #expect(!s.message.isEmpty && s.library.preferences.recordBinding == nil, "\(taken)")
    }
    // Another action on a usual record shortcut takes it over.
    for which in PressShortcut.allCases { s.library.preferences[keysOf: which] = nil }
    s.updateAgentKey()
    s.message = ""
    s.learn(.recall)
    s.keys.learn?(face)
    #expect(s.message == Studio.needsKeys(.recordFace) && s.keys.recordFaceKey == nil)
    s.keys.bindings = BindingKey.defaults
    s.setSnap(false)
    #expect(s.pressShortcuts.isEmpty && s.keys.recordKey == nil && s.keys.recordFaceKey == nil)
    s.setSnap(true)
    #expect(s.keys.recordKey == record && s.keys.recordFaceKey == face)
    s.learnPress(.record)
    s.stopLearning()
    #expect(s.learningPress == nil && s.keys.learn == nil)
    #expect(SettingPlace.find(["record", "face"]).map(\.section).contains(.shortcuts))
  }

  // MARK: Clashes
  @Test func aSnapShortcutStaysClearOfTheOthers() {
    let bindings = BindingKey.defaults, agent = BindingKey(3)
    #expect(SnapShortcut.isFree(usual, bindings, agent: agent))
    for taken in [
      BindingKey(12), .init(0, 19), .init(10, 49), .init(9, 9), .init(10, 53), .init(3, 49),
      .init(3, 53),
    ] { #expect(!SnapShortcut.isFree(taken, bindings, agent: agent), "\(taken)") }
    let b = SnapBench()
    defer { b.end() }
    #expect(b.s.snapShortcut == usual)
    b.s.library.preferences.snapBinding = .init(12, 20)
    #expect(b.s.snapShortcut == .init(12, 20))
    // A library whose choice now equals another shortcut falls back to the usual keys.
    b.s.keys.bindings[.recall] = .init(12, 20)
    #expect(b.s.snapShortcut == usual)
    b.s.keys.bindings[.recall] = usual
    b.s.library.preferences.snapBinding = nil
    #expect(b.s.snapShortcut == nil)
    b.s.keys.bindings = BindingKey.defaults
    b.s.setSnap(false)
    #expect(b.s.snapShortcut == nil && b.s.keys.snapKey == nil)
    b.s.setSnap(true)
    #expect(b.s.snapShortcut == usual && b.s.keys.snapKey == usual)
  }
  private func learner() throws -> SnapBench {
    let b = SnapBench()
    try FileManager.default.createDirectory(at: b.folder, withIntermediateDirectories: true)
    b.s.keysReady = true
    return b
  }
  @Test func learningSnapRefusesClashesAndLoneModifiers() throws {
    let b = try learner()
    defer { b.end() }
    func press(_ chord: BindingKey) {
      b.s.message = ""
      b.s.learnSnap()
      #expect(b.s.learningSnap)
      b.s.keys.learn?(chord)
      #expect(!b.s.learningSnap)
    }
    press(.init(12))
    #expect(b.s.message == "Add a letter or number to the modifiers.")
    press(.init(9, 9))
    #expect(b.s.message.contains("overlaps") && b.s.library.preferences.snapBinding == nil)
    press(.init(12, 20))
    #expect(b.s.message.isEmpty && b.s.snapShortcut == .init(12, 20))
    #expect(b.s.keys.snapKey == .init(12, 20))
    b.s.learnSnap()
    b.s.stopLearning()
    #expect(!b.s.learningSnap && b.s.keys.learn == nil)
  }
  @Test func otherShortcutsCannotTakeChosenSnapKeys() throws {
    let b = try learner()
    defer { b.end() }
    let chosen = BindingKey(12, 20)
    b.s.library.preferences.snapBinding = chosen
    b.s.updateAgentKey()
    b.s.learn(.recall)
    b.s.keys.learn?(chosen)
    #expect(b.s.message.contains("Screen Snap") && b.s.keys.bindings[.recall] == .init(9, 9))
    b.s.message = ""
    b.s.learnAgent()
    b.s.keys.learn?(chosen)
    #expect(b.s.message.contains("Screen Snap") && b.s.library.preferences.agentBinding == nil)
    #expect(b.s.snapShortcut == chosen)
  }
  @Test func theUsualSnapKeysMoveAside() throws {
    for agent in [false, true] {
      let b = try learner()
      defer { b.end() }
      b.s.updateAgentKey()
      if agent { b.s.learnAgent() } else { b.s.learn(.recall) }
      b.s.keys.learn?(usual)
      #expect(b.s.message == Studio.snapNeedsKeys)
      #expect(b.s.snapShortcut == nil && b.s.keys.snapKey == nil)
    }
  }

  // MARK: Libraries
  /// Preferences as 1.9.1 wrote and read them.
  private struct OldPreferences: Codable {
    var showMenuBarIcon: Bool?
    var diagnosticLogging: Bool?
    var holdToTalk: Bool?
    var mode = Mode.light
    var model = ""
    var undoSeconds = 5
    var keepAudio = false
    var useProfiles = false
    var profiles = [String: Profile]()
    var bindings = BindingKey.defaults
    var agentBinding: BindingKey?
    var agentOff: Bool?
  }
  private struct OldLibrary: Codable {
    var feedback: [FeedbackNote]?
    var entries = [Entry]()
    var terms = [Term]()
    var preferences = OldPreferences()
  }
  @Test func librariesOpenBothWays() throws {
    var old = OldLibrary()
    old.preferences.undoSeconds = 9
    let read = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(old))
    #expect(read.preferences.undoSeconds == 9 && read.preferences.snapBinding == nil)
    #expect(read.preferences.recordBinding == nil && read.preferences.snapVideo == nil)
    var new = Library()
    new.preferences.undoSeconds = 7
    new.preferences.magicPaste = false
    new.preferences.snapBinding = .init(12, 20)
    new.preferences.snapOff = true
    new.preferences.snapPaste = .path
    new.preferences.snapSound = false
    new.preferences.cameraShelf = false
    new.preferences.recordBinding = .init(12, 21)
    new.preferences.recordFaceBinding = .init(12, 22)
    new.preferences.snapVideo = true
    let again = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(new))
    #expect(
      again.preferences.recordBinding == .init(12, 21) && again.preferences.snapVideo == true
        && again.preferences.recordFaceBinding == .init(12, 22))
    let back = try JSONDecoder().decode(OldLibrary.self, from: JSONEncoder().encode(new))
    #expect(back.preferences.undoSeconds == 7 && back.preferences.bindings == BindingKey.defaults)
  }

  // MARK: Pasting on release
  private func settle(_ s: Studio) async throws {
    for _ in 0..<300 where s.pasting { try await pause(10) }
    #expect(!s.pasting)
  }
  private func waiting() -> Shelf { Shelf(text: "Make this bigger") }

  @Test func magicCapturePastesWhenLetGo() async throws {
    let b = SnapBench()
    defer { b.end() }
    let target = FakeTarget("com.apple.Notes", b.board)
    b.s.promptTarget = { target }
    b.s.shelf = waiting()
    b.s.shelfOpen = true
    b.s.deliverPrompt()
    try await settle(b.s)
    #expect(target.got == ["Make this bigger"] && b.s.shelf == nil)
    #expect(b.s.receipt == Studio.promptPasted && b.s.pastedShelf?.text == "Make this bigger")
  }
  @Test func magicCaptureHoldsWhatNeedsALookFirst() async throws {
    let held: [(String, (Studio) -> Void)] = [
      ("setting off", { $0.library.preferences.magicPaste = false }),
      ("setup", { $0.setup = .permissions }),
      ("words to add", { $0.keepsPrompt = true }),
      ("no words heard", { $0.shelf?.unheard = "" }),
      ("circles missed", { $0.shelf?.missed = true }),
    ]
    for (why, arrange) in held {
      let b = SnapBench()
      defer { b.end() }
      let target = FakeTarget("com.apple.Notes", b.board)
      b.s.promptTarget = { target }
      b.s.shelf = waiting()
      b.s.shelfOpen = true
      arrange(b.s)
      b.s.deliverPrompt()
      #expect(!b.s.pasting, "\(why)")
      try await pause(30)
      #expect(target.got.isEmpty && b.s.showsShelf, "\(why)")
    }
  }
  @Test func withNowhereToPasteThePromptOpens() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.shelf = waiting()
    b.s.deliverPrompt()
    try await settle(b.s)
    #expect(b.s.showsShelf && b.s.shelf?.text == "Make this bigger")
  }
  @Test func addingToMagicOpensThePromptOnce() async throws {
    let b = SnapBench()
    defer { b.end() }
    let target = FakeTarget("com.apple.Notes", b.board)
    b.s.promptTarget = { target }
    b.s.addToMagic()  // Nothing is recording.
    #expect(!b.s.keepsPrompt)
    b.s.agentTake = true
    b.s.phase = .recording
    b.s.addToMagic()  // Nothing is circled yet, so there is no prompt to open.
    #expect(!b.s.keepsPrompt && b.s.phase == .recording)
    b.s.captured = [Captured(number: 1, kind: .circle, start: 0)]
    b.s.addToMagic()
    #expect(b.s.keepsPrompt)
    (b.s.captured, b.s.agentTake, b.s.phase) = ([], false, .idle)
    b.s.putOnShelf("Make this bigger", words: [], shots: [])
    b.s.deliverPrompt()
    #expect(b.s.showsShelf && !b.s.keepsPrompt)
    try await pause(30)
    #expect(target.got.isEmpty)
  }
}
