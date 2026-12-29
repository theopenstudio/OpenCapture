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
    await t.down()
    try await t.b.until { s.snapState == .off && s.captured[0].url != nil }
    await t.up(after: 1)
    await t.down()
    try await t.running()
    await t.up(after: 1)
    try await t.b.until { s.snapState == .off && s.captured.count == 2 && s.captured[1].url != nil }
    #expect(s.inSession && s.phase == .recording)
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
