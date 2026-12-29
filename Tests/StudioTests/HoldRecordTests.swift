import AVFoundation
import AppKit
import DictationCore
import Testing

@testable import Studio

/// Holding a record key: real key routing, with a stand-in for the recorder and the camera.
@MainActor struct HoldRecordTests {
  @MainActor private final class Bench {
    let b = SnapBench(), camera = FakeCamera()
    var clock = 1000.0
    var s: Studio { b.s }
    var keys: Keys { b.s.keys }
    init() {
      s.pointerScreen = { NSScreen.screens[0] }
      s.faceSource = camera
      s.cameraAccess = { .authorized }
      s.askCamera = { false }
      s.onFace = { $0 == nil ? nil : 4242 }
      s.updateAgentKey()
      keys.now = { [unowned self] in clock }
      keys.phase = { [unowned self] in b.s.phase }
      keys.agentTake = { [unowned self] in b.s.agentTake }
      keys.locked = { [unowned self] in b.s.recordingLocked }
      keys.sessionOn = { [unowned self] in b.s.inSession }
      keys.onRecord = { [unowned self] in b.s.recordPressed(face: $0) }
      keys.onRecordHold = { [unowned self] in b.s.recordHeld($0) }
      keys.onAction = { [unowned self] in b.s.act($0) }
    }
    /// Puts the keys down and waits until Studio has heard it.
    func down(_ chord: BindingKey = PressShortcut.record.standard) async {
      _ = keys.route(.flags(chord.mods))
      #expect(keys.route(.down(chord.key!, chord.mods, false)))
      await heard()
    }
    func up(after seconds: Double, _ key: Int = 19) async {
      clock += seconds
      #expect(keys.route(.up(key)))
      _ = keys.route(.flags(0))
      await heard()
    }
    /// What the keys ask for arrives in the next turn of the main queue.
    func heard() async {
      await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }
    func running() async throws { try await b.until { b.s.snapFilmRunning } }
    func saved() async throws {
      try await b.until { b.s.snapState == .off && b.s.shownSnap != nil }
      #expect(b.s.shownSnap?.kind == .video && b.film.stopped == 1)
      b.s.dismissReceipt()
      b.film.stopped = 0
    }
  }

  @Test func lettingGoOfAHoldSavesIt() async throws {
    for which in [PressShortcut.record, .recordFace] {
      let t = Bench()
      defer { t.b.end() }
      await t.down(which.standard)
      // It records from the press on.
      #expect(t.s.snapState == .filming && t.s.filmsFace == (which == .recordFace))
      try await t.running()
      #expect(t.keys.route(.down(19, which.standard.mods, true)))
      await t.up(after: 5)
      try await t.saved()
      #expect(!t.camera.on)
    }
  }
  @Test func aTapKeepsRecordingAndTheNextPressFinishes() async throws {
    let t = Bench()
    defer { t.b.end() }
    await t.down()
    await t.up(after: 0.12)
    try await t.running()
    #expect(t.s.snapState == .filming && t.b.film.stopped == 0)
    t.clock += 60
    await t.down()
    // On the press, as before. How long this one is held says nothing.
    #expect(t.s.snapState == .saving || t.s.snapState == .off)
    await t.up(after: 4)
    try await t.saved()
    #expect(t.b.s.snaps.snaps.count == 1)
  }
  @Test func spaceLocksIt() async throws {
    let t = Bench()
    defer { t.b.end() }
    await t.down()
    try await t.running()
    t.clock += 2
    #expect(t.keys.route(.down(49, 10, false)) && t.keys.route(.up(49)))
    await t.up(after: 3)
    #expect(t.s.snapState == .filming && t.b.film.stopped == 0 && t.s.phase == .idle)
    #expect(t.s.filmNote?.hasPrefix("Locked") == true)
    // Space is typed again as soon as the record keys are up.
    #expect(!t.keys.route(.down(49, 0, false)) && !t.keys.route(.up(49)))
    await t.down()
    try await t.saved()
  }
  /// The recorder is still coming up when the keys are let go. Nothing may stay on.
  @Test func lettingGoWhileItStartsLeavesNothingRunning() async throws {
    for which in [PressShortcut.record, .recordFace] {
      let t = Bench()
      defer { t.b.end() }
      t.b.film.waits = true
      t.camera.slow = true
      await t.down(which.standard)
      #expect(!t.s.snapFilmRunning)
      await t.up(after: 0.4)
      #expect(t.s.snapState == .saving && t.b.film.stopped == 0)
      t.b.film.waits = false
      try await t.saved()
      #expect(!t.camera.on && t.s.faceRun == nil && t.s.heldFilm == nil)
    }
  }
  @Test func escapeAsksOrDrops() async throws {
    let t = Bench()
    defer { t.b.end() }
    await t.down()
    try await t.running()
    #expect(t.keys.route(.down(53, 10, false)) && t.keys.route(.up(53)))
    await t.up(after: 1)
    try await t.b.until { t.s.receipt == Studio.tossed }
    #expect(t.s.shownSnap == nil)
    // From three seconds on it asks, and letting go does not answer.
    t.b.film.stopped = 0
    await t.down()
    try await t.running()
    t.s.snapStarted = t.s.uptime - 30
    #expect(t.keys.route(.down(53, 10, false)) && t.keys.route(.up(53)))
    await t.up(after: 1)
    #expect(t.s.snapAsks && t.s.snapState == .filming && t.b.film.stopped == 0)
    t.s.draftSnap()
    try await t.b.until { t.s.drafts.drafts.count == 1 }
  }
  @Test func anOpenPickerClosesAndTheHoldWorks() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.s.snap()
    #expect(t.s.snapState == .picking)
    await t.down()
    #expect(t.s.snapState == .filming && t.b.picker.done == nil)
    try await t.running()
    await t.up(after: 1)
    try await t.saved()
  }
  @Test func theOtherRecordKeyFinishesAndItsReleaseDoesNothing() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.s.library.preferences.recordFaceBinding = .init(9, 21)
    t.s.updateAgentKey()
    await t.down()
    try await t.running()
    await t.down(.init(9, 21))
    try await t.saved()
    await t.up(after: 2, 21)
    #expect(t.s.snapState == .off && t.s.snaps.snaps.count == 1)
  }
  /// A hold that began one video must not end another that came after it.
  @Test func aHoldOnlyEndsItsOwnVideo() async throws {
    let t = Bench()
    defer { t.b.end() }
    await t.down()
    try await t.running()
    t.s.finishSnap()
    try await t.saved()
    t.s.film(t.b.anywhere)
    try await t.running()
    await t.up(after: 6)
    #expect(t.s.snapState == .filming && t.b.film.stopped == 0)
    t.s.finishSnap()
    try await t.saved()
  }
  /// Talk and send is a press, however long the button stays down.
  @Test func holdingAnotherShortcutIsNotARecording() async throws {
    let t = Bench(), send = SendShortcut.standard
    defer { t.b.end() }
    var sent = 0, effects = [RecordHold.Effect]()
    t.keys.sendKey = send
    t.keys.onSend = { sent += 1 }
    t.keys.onRecordHold = { effects.append($0) }
    for session in [false, true] {
      t.keys.sessionOn = { session }
      await t.down(send)
      await t.up(after: 2, send.key!)
    }
    #expect(sent == 2 && effects.isEmpty && t.s.snapState == .off)
  }
  /// Both can be held. Each lets go of its own, also when they are down at the same time.
  @Test func itAndTalkAndSendKeepToTheirOwnKeys() async throws {
    let record = PressShortcut.record.standard, send = SendShortcut.standard
    let all = record.mods | send.mods
    func bench() -> (Bench, () -> [String]) {
      let t = Bench()
      var log = [String]()
      t.keys.sendKey = send
      t.keys.onRecord = { _ in log.append("record") }
      t.keys.onSend = { log.append("send") }
      t.keys.onRecordHold = { log.append("record \($0)") }
      t.keys.onSendUp = { held, _ in
        log.append(held.map { $0 >= Studio.sendTap ? "send let go" : "send tap" } ?? "send lost")
      }
      return (t, { log })
    }
    // One after the other.
    do {
      let (t, log) = bench()
      defer { t.b.end() }
      await t.down(send)
      await t.up(after: 2, send.key!)
      await t.down(record)
      await t.up(after: 2)
      #expect(log() == ["send", "send let go", "record", "record finish"])
    }
    // Both down, let go in either order.
    for first in [record, send] {
      let (t, log) = bench(), other = first == record ? send : record
      defer { t.b.end() }
      _ = t.keys.route(.flags(all))
      for chord in [first, other] { _ = t.keys.route(.down(chord.key!, chord.mods, false)) }
      t.clock += 2
      _ = t.keys.route(.up(first.key!))
      await t.heard()
      let ends = first == record ? ["record finish", "send let go"] : ["send let go", "record finish"]
      #expect(log().count == 3 && log().last == ends[0])
      _ = t.keys.route(.up(other.key!))
      _ = t.keys.route(.flags(0))
      await t.heard()
      #expect(Array(log().dropFirst(2)) == ends)
    }
    // The releases were missed: only what is really up ends.
    do {
      let (t, log) = bench()
      defer { t.b.end() }
      _ = t.keys.route(.flags(all))
      for chord in [record, send] { _ = t.keys.route(.down(chord.key!, chord.mods, false)) }
      t.clock += 2
      t.keys.isKeyDown = { $0 == record.key }
      t.keys.checkSendHold()
      t.keys.checkRecordHold()
      await t.heard()
      #expect(Array(log().dropFirst(2)) == ["send lost"])
      t.keys.isKeyDown = { _ in false }
      t.keys.checkRecordHold()
      await t.heard()
      #expect(Array(log().dropFirst(2)) == ["send lost", "record finish"])
    }
  }
  @Test func chosenKeysCanBeHeldToo() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.s.library.preferences.recordBinding = .init(1, 15)
    t.s.updateAgentKey()
    await t.down(.init(1, 15))
    try await t.running()
    await t.up(after: 2, 15)
    try await t.saved()
  }
  @Test func inASessionItAddsAVideoAndTheSessionGoesOn() async throws {
    let t = Bench()
    defer { t.b.end() }
    let s = t.s
    try Files.dir(t.b.folder.appendingPathComponent("Temporary"))
    s.shelfFolder.root = t.b.folder.appendingPathComponent("shelf")
    s.recorder.fixtureInput = DraftTests.speech
    s.ready = true
    s.agentGesture(.lock)
    try await t.b.until { s.inSession }
    await t.down()
    try await t.running()
    #expect(s.captured.map(\.video) == [true])
    // Space locks the video, not something else, and Escape is not the session's while held.
    #expect(t.keys.route(.down(49, 10, false)) && t.keys.route(.up(49)))
    await t.up(after: 1)
    #expect(s.snapState == .filming && s.sessionNote?.hasPrefix("Locked") == true)
    // Long enough to be meant: a part of less than a second is left out.
    s.snapStarted = s.uptime - 3
    // Only the eyes in the pill stop the screen and leave the session going.
    s.clickEyes()
    try await t.b.until { s.snapState == .off && s.captured.first?.url != nil }
    #expect(s.inSession && s.phase == .recording)
    await t.down()
    try await t.running()
    await t.up(after: 1)
    #expect(s.inSession && s.phase == .recording && s.captured.count == 2)
    s.discard()
  }
  /// macOS asks for the camera while the keys are down. Its answer may come long after.
  @Test func lettingGoDuringTheCameraQuestionStartsNothing() async throws {
    for (held, starts) in [(0.1, true), (1, false)] {
      let t = Bench()
      defer { t.b.end() }
      var access = AVAuthorizationStatus.notDetermined, answer: CheckedContinuation<Bool, Never>?
      t.s.cameraAccess = { access }
      t.s.askCamera = { await withCheckedContinuation { answer = $0 } }
      await t.down(PressShortcut.recordFace.standard)
      try await t.b.until { answer != nil }
      await t.up(after: held)
      access = .authorized
      answer?.resume(returning: true)
      if starts {
        try await t.running()
      } else {
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(t.s.snapState == .off && !t.camera.on)
      }
      #expect(!t.s.askingToRecord)
    }
  }
}
