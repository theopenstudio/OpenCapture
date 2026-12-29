import AppKit
import DictationCore
import Testing

@testable import Studio

/// One key for a picture, a small stack while recording, and the shelf that says where it went.
@Suite(.serialized) @MainActor struct CaptureStackTests {
  private final class Seen: @unchecked Sendable {
    var hidden = [[CGWindowID]](), drops = 0
  }
  private func bench(_ seen: Seen? = nil) throws -> SnapBench {
    let b = SnapBench()
    try Files.dir(b.folder.appendingPathComponent("Temporary"))
    b.s.shelfFolder.root = b.folder.appendingPathComponent("shelf")
    b.s.recorder.fixtureInput = DraftTests.speech
    b.s.ready = true
    b.s.takePicture = { _ in snapImage() }
    b.s.pointerScreen = { NSScreen.screens[0] }
    if let seen {
      b.s.ownWindows = { [77] }
      b.s.snapPicture = { _, hidden in
        await MainActor.run { seen.hidden.append(hidden) }
        return snapImage()
      }
      b.s.onLastTake = { seen.drops += 1 }
    }
    return b
  }
  private func run(_ b: SnapBench, _ limit: Double = 12, until done: () -> Bool) async throws {
    let end = b.s.uptime + limit
    while !done(), b.s.uptime < end {
      b.s.tick(interactive: false)
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(done())
  }
  private func dictate(_ b: SnapBench, handsFree: Bool = true) async throws {
    if handsFree { b.s.act(.lock) } else { b.s.begin() }
    try await run(b) { b.s.elapsed > 0.2 }
    #expect(b.s.phase == .recording)
  }
  private func taps(_ keys: Keys, held: Int = 0) {
    for _ in 0..<2 {
      _ = keys.route(.flags(held | 4))
      _ = keys.route(.flags(held))
    }
  }
  private func pause() async throws { try await Task.sleep(nanoseconds: 120_000_000) }

  // MARK: One key

  @Test func twoTapsAskForAPictureOnlyInARecordingAndNeverWhileTyping() async throws {
    let keys = Keys()
    var pictures = 0, phase = Phase.idle, filming = false, secure = false
    keys.highlightKey = BindingKey(4)
    keys.phase = { phase }
    keys.filming = { filming }
    keys.hidesKeys = { secure }
    keys.onPicture = { pictures += 1 }
    taps(keys)
    try await pause()
    #expect(pictures == 0)
    for recording in [Phase.recording, .paused] {
      phase = recording
      taps(keys)
    }
    (phase, filming) = (.idle, true)
    taps(keys)
    try await pause()
    #expect(pictures == 3)
    // A capital letter, ⇧ with an arrow and a ⇧ click, twice each.
    (phase, filming) = (.recording, false)
    for _ in 0..<2 {
      _ = keys.route(.flags(4))
      #expect(!keys.route(.down(0, 4, false)) && !keys.route(.up(0)))
      _ = keys.route(.flags(0))
    }
    for _ in 0..<2 {
      _ = keys.route(.flags(4))
      _ = keys.route(.down(123, 4, false))
      _ = keys.route(.flags(0))
    }
    for scroll in [false, true] {
      for _ in 0..<2 {
        _ = keys.route(.flags(4))
        _ = keys.route(.pointer, scroll: scroll)
        _ = keys.route(.flags(0))
      }
    }
    // With Secure Input the letters cannot be seen, so nothing is taken.
    secure = true
    taps(keys)
    try await pause()
    #expect(pictures == 3)
  }
  @Test func inAHeldDictationThePictureJoinsTheWords() async throws {
    let b = try TakeBench(), s = b.s
    s.screenAllowed = { true }
    s.snapPicture = { _, _ in snapImage() }
    s.pointerScreen = { NSScreen.screens[0] }
    var drops = 0
    s.onLastTake = { drops += 1 }
    s.begin()
    #expect(s.phase == .recording && !s.recordingLocked && !s.showsStack)
    s.quickPicture()
    #expect(s.captured.map(\.kind) == [.screen] && s.agentTake && s.showsStack)
    #expect(WidgetSize.shows(s) == .recording && WidgetSize.of(s).height == 48)
    try await b.until { s.captured.first?.url != nil }
    try b.finish()
    b.answers = [.success("Make this bigger.")]
    try await b.until { s.phase == .idle && s.shelf != nil && drops == 1 }
    #expect(s.shelf?.shots.count == 1 && s.lastTake.count == 1)
    await b.end()
  }
  @Test func thePictureKeysAreOnFromTheStartOfAHandsFreeDictation() async throws {
    let b = try TakeBench(), s = b.s
    #expect(!s.keys.sessionOn())
    // Held, those keys stay with the app in front. The camera and the taps still work.
    s.begin()
    #expect(s.takesPictures && !s.recordingLocked && !s.keys.sessionOn())
    s.discard()
    s.act(.lock)
    #expect(s.keys.sessionOn() && !s.agentTake)
    s.discard()
    #expect(!s.keys.sessionOn())
    await b.end()
  }
  @Test func aPictureAndAVideoStartAHandsFreeDictationsCaptures() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await dictate(b)
    s.capture(.screen)
    #expect(s.agentTake && s.inSession && s.captured.count == 1)
    s.capture(.screen, video: true)
    try await run(b) { s.snapFilmRunning }
    #expect(s.captured.map(\.video) == [false, true])
    s.finishSnap()
    try await run(b) { s.captured.last?.url != nil }
    s.discard()
    #expect(!s.showsStack)
  }
  @Test func aPictureThatFailsLeavesAnOrdinaryDictation() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    s.snapPicture = { _, _ in throw Issue("No") }
    try await dictate(b)
    s.quickPicture()
    #expect(s.agentTake)
    try await run(b) { s.captured.isEmpty }
    #expect(!s.agentTake && !s.showsStack && s.foldedNote != nil && s.phase == .recording)
    s.discard()
  }

  // MARK: The stack and the tray

  @Test func itIsSmallAtTheStartOfEveryTakeAndOpensOnAClick() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    for _ in 0..<2 {
      try await dictate(b)
      #expect(!s.showsStack && !s.trayShown && WidgetSize.of(s).height == 48)
      s.quickPicture()
      #expect(s.showsStack && !s.trayShown && WidgetSize.of(s).height == 48)
      #expect(CaptureStack.height <= WidgetSize.pill && CaptureStack.width <= 60)
      s.clickStack()
      #expect(s.trayShown && WidgetSize.of(s).height > SpaceBox.height)
      s.discard()
      #expect(!s.trayShown && !s.trayOpen)
    }
  }
  @Test func thePointerRestingOnTheStackOpensTheTrayAndLeavingClosesIt() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await dictate(b)
    s.quickPicture()
    try await run(b) { s.captured.first?.url != nil }
    s.trayPointer(.stack, inside: true)
    #expect(!s.trayShown)
    try await run(b) { s.trayShown }
    // From the stack to the tray.
    s.trayPointer(.stack, inside: false)
    s.trayPointer(.tray, inside: true)
    s.pick(1)
    s.trayPointer(.tray, inside: false)
    try await Task.sleep(nanoseconds: 500_000_000)
    #expect(s.trayShown)
    s.pick(1)
    try await run(b) { !s.trayShown }
    s.trayPointer(.stack, inside: true)
    try await run(b) { s.trayShown }
    s.trayPointer(.stack, inside: false)
    s.trayDragging = true
    try await Task.sleep(nanoseconds: 500_000_000)
    #expect(s.trayShown)
    s.trayDragging = false
    try await run(b) { !s.trayShown }
    s.discard()
  }

  // MARK: Never in a picture

  @Test func everyPictureLeavesOurWindowsOut() async throws {
    let seen = Seen()
    let b = try bench(seen), s = b.s
    defer { b.end() }
    try await dictate(b)
    s.quickPicture()
    try await run(b) { seen.hidden.count == 1 }
    s.discard()
    s.record()
    try await run(b) { s.snapFilmRunning }
    s.quickPicture()
    try await run(b) { seen.hidden.count == 2 }
    s.finishSnap()
    #expect(seen.hidden.allSatisfy { $0.contains(77) })
  }

  // MARK: The shelf

  @Test func theShelfHearsWhatARecordingSaved() async throws {
    let seen = Seen()
    let b = try bench(seen), s = b.s
    defer { b.end() }
    // Nothing captured, so it stays away.
    try await dictate(b)
    s.discard()
    try await pause()
    #expect(seen.drops == 0 && s.lastTake.isEmpty)
    // Thrown away, the pictures are still saved.
    try await dictate(b)
    s.quickPicture()
    s.quickPicture()
    try await run(b) { s.captured.allSatisfy { $0.url != nil } }
    s.discard()
    try await run(b) { seen.drops == 1 }
    #expect(s.lastTake.count == 2)
    // A video counts, with the pictures taken while it ran, and comes first.
    s.record()
    try await run(b) { s.snapFilmRunning }
    #expect(s.lastTake.isEmpty && !s.showsStack)
    s.quickPicture()
    try await run(b) { s.captured.first?.url != nil }
    #expect(s.showsStack)
    s.finishSnap()
    try await run(b) { seen.drops == 2 }
    #expect(s.lastTake.map(\.kind) == [.video, .picture] && s.captured.isEmpty)
  }
  @Test func itDoesNotDropWithTheSettingOffOrOverTheNextRecording() async throws {
    let seen = Seen()
    let b = try bench(seen), s = b.s
    defer { b.end() }
    s.library.preferences.shelfDrops = false
    try await dictate(b)
    s.quickPicture()
    try await run(b) { s.captured.first?.url != nil }
    s.discard()
    try await run(b) { s.lastTake.count == 1 }
    #expect(seen.drops == 0)
    s.library.preferences.shelfDrops = nil
    // The next one begins before the picture is there.
    s.snapPicture = { _, _ in
      try await Task.sleep(nanoseconds: 300_000_000)
      return snapImage()
    }
    try await dictate(b)
    s.quickPicture()
    s.discard()
    try await dictate(b)
    try await Task.sleep(nanoseconds: 500_000_000)
    #expect(seen.drops == 0 && s.lastTake.isEmpty)
    s.discard()
  }
  @Test func theSwitchOpensOnTheLastRecordingOrOnAll() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    #expect(ShelfDrop.opens(s, byItself: false) == .all)
    let mine = try s.snaps.add(snapImage())
    s.lastTake = [mine]
    // Nothing newer than the last recording, so by hand it is the same.
    #expect(ShelfDrop.opens(s, byItself: true) == .last && ShelfDrop.opens(s, byItself: false) == .last)
    try await Task.sleep(nanoseconds: 20_000_000)
    let newer = try s.snaps.add(snapImage())
    #expect(ShelfDrop.opens(s, byItself: true) == .last && ShelfDrop.opens(s, byItself: false) == .all)
    #expect(ShelfDrop.recent(s).map(\.id) == [mine.id])
    // While recording it is this recording's captures.
    try await dictate(b)
    #expect(ShelfDrop.opens(s, byItself: false) == .all)
    s.quickPicture()
    try await run(b) { s.captured.first?.url != nil }
    #expect(ShelfDrop.opens(s, byItself: false) == .last)
    #expect(ShelfDrop.recent(s).map(\.id) == [s.captured[0].url?.path].compactMap { $0 })
    #expect(ShelfDrop.recent(s).first?.id != newer.id)
    s.discard()
  }
  @Test func oneThatDroppedByItselfWaitsFourSecondsForThePointer() {
    let open = NSRect(x: 100, y: 100, width: 420, height: 180)
    let away = NSPoint(x: 300, y: 20), over = NSPoint(x: 300, y: 200)
    var leave = ShelfLeave(visited: false, until: 4)
    leave.grows(to: open, pointer: away)
    #expect(leave.look(pointer: away, pressed: false, now: 3.9) == .stay)
    #expect(leave.look(pointer: away, pressed: false, now: 4) == .close)
    // The pointer on it keeps it, and then leaving closes it as ever.
    leave = ShelfLeave(visited: false, until: 4)
    leave.grows(to: open, pointer: away)
    #expect(leave.look(pointer: over, pressed: false, now: 1) == .stay)
    #expect(leave.look(pointer: over, pressed: false, now: 60) == .stay)
    #expect(leave.look(pointer: away, pressed: false, now: 61) == .close)
  }
  @Test func theNextRecordingClosesTheShelfThatDroppedAndOneCanBeOpenedDuringIt() throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    s.lastTake = [try s.snaps.add(snapImage())]
    let screen = NSRect(x: -5000, y: -5000, width: 1000, height: 700)
    let shelf = ScreenShelf(
      studio: s, screen: screen, housing: nil,
      pointer: { NSPoint(x: screen.midX, y: screen.minY) }, pressed: { false }, show: { _ in })
    defer { shelf.remove() }
    shelf.drop()
    #expect(shelf.isOpen && shelf.byItself && !shelf.panel.canBecomeKey)
    s.phase = .recording
    shelf.giveWay()
    #expect(!shelf.isOpen)
    // Not by itself while recording, but by hand.
    shelf.drop()
    #expect(!shelf.isOpen)
    shelf.open()
    shelf.giveWay()
    #expect(shelf.isOpen && !shelf.byItself)
  }
}
