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
    #expect(WidgetSize.shows(s) == .recording && WidgetSize.of(s).height == 48 + KeysLine.room)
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
      #expect(!s.showsStack && !s.trayShown && WidgetSize.of(s).height == 48 + KeysLine.room)
      s.quickPicture()
      #expect(s.showsStack && !s.trayShown && WidgetSize.of(s).height == 48 + KeysLine.room)
      #expect(CaptureStack.height <= WidgetSize.pill && CaptureStack.width <= 60)
      s.clickStack()
      #expect(s.trayShown && WidgetSize.of(s).height > SpaceBox.height)
      s.discard()
      #expect(!s.trayShown && !s.trayOpen)
    }
  }
  @Test func onlyAClickOpensTheStripAndAnotherOrOneElsewhereClosesIt() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await dictate(b)
    s.quickPicture()
    try await run(b) { s.captured.first?.url != nil }
    s.clickStack()
    #expect(s.trayShown && s.trayMonitors.count == 2)
    s.clickStack()
    #expect(!s.trayShown && s.trayMonitors.isEmpty)
    s.clickStack()
    // Chosen ones stay chosen, for when it is opened again.
    s.pick(1)
    s.largeCapture = 1
    s.clickedOutside()
    #expect(!s.trayShown && s.largeCapture == nil && s.picked == [1] && s.trayMonitors.isEmpty)
    s.discard()
  }
  @Test func theStripIsAsWideAsItNeeds() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await dictate(b)
    var widths = [CGFloat]()
    for count in 1...9 {
      s.captured.append(Captured(number: count, kind: .screen, start: 0))
      widths.append(SpaceBox.fit(s).width)
    }
    // Two need no more than the buttons, and seven tiles are as wide as it gets.
    #expect(widths[0] == widths[1] && widths[1] < 520)
    #expect(widths[6] == SpaceBox.most && widths[8] == SpaceBox.most && widths == widths.sorted())
    #expect(!SpaceBox.fit(s).hint)
    s.captured = Array(s.captured.prefix(2))
    #expect(!SpaceBox.fit(s).names)
    s.clickStack()
    #expect(WidgetSize.of(s).width < SpaceBox.most)
    // What it has to say still fits.
    let usual = SpaceBox.fit(s).width
    s.note("Pictures and videos need Screen Recording")
    #expect(SpaceBox.fit(s).width > usual)
    s.discard()
  }

  // MARK: With ⌃⌥ to talk and ⇧ to highlight

  @Test func shiftHeldHighlightsAndTwoTapsOnlyTakeAPicture() async throws {
    let keys = Keys()
    keys.bindings[.toggle] = BindingKey(3)
    keys.bindings[.lock] = BindingKey(3, 49)
    keys.highlightKey = BindingKey(4)
    keys.hidesKeys = { false }
    var pictures = 0, highlighted = false
    keys.phase = { .recording }
    keys.locked = { true }
    keys.onPicture = { pictures += 1 }
    keys.onHighlight = { highlighted = highlighted || keys.highlighting }
    _ = keys.route(.flags(4))
    #expect(keys.highlighting)
    try await Task.sleep(nanoseconds: 500_000_000)
    _ = keys.route(.flags(0))
    try await pause()
    #expect(pictures == 0 && highlighted && !keys.highlighting)
    taps(keys)
    try await pause()
    #expect(pictures == 1 && !keys.highlighting)
  }
  @Test func twoTapsDoNotSwitchHighlighting() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await dictate(b)
    for on in [false, true] {
      if on { s.clickHighlight() }
      (s.keys.highlightKey, s.keys.hidesKeys) = (BindingKey(4), { false })
      taps(s.keys)
      try await pause()
      s.followHighlight()
      #expect(s.highlightOn == on && !s.highlightHeld && s.highlights == on)
    }
    s.discard()
  }

  // MARK: The pill

  @Test func afterAClickAtRestThePillSaysWhatToDoUntilTheFirstCircle() async throws {
    let b = try TakeBench(), s = b.s
    s.clickHighlight()
    #expect(s.circlePrompt == "Draw a circle around something")
    #expect(WidgetSize.of(s).height == 48 + SmallNote.height + 6 + KeysLine.room)
    #expect(try b.circle() == 1)
    #expect(s.circlePrompt == nil)
    s.discard()
    // Not without highlighting.
    s.act(.lock)
    #expect(s.circlePrompt == nil && WidgetSize.of(s).height == 48 + KeysLine.room)
    s.discard()
    await b.end()
  }
  @Test func withEverythingOnThePillStaysNarrowAndClearOfTheStack() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await dictate(b)
    s.clickHighlight()
    s.quickPicture()
    #expect(s.showsStack && s.takesPictures)
    let pill = RecordingPill.width(s), room = RecordingPill.room(s)
    #expect(pill <= room && room < 420)
    // The stack ends one gap before the pill begins.
    #expect(WidgetSize.of(s).width >= room + 2 * (HighlightCircle.gap + CaptureStack.width))
    s.discard()
  }

  // MARK: Pictures, a video and speech

  @Test func aPictureInAVideoThatGoesOnAsSpeechIsOnTheShelfAtTheEnd() async throws {
    let seen = Seen()
    let b = try bench(seen), s = b.s
    defer { b.end() }
    s.mic = true
    s.record()
    try await run(b) { s.snapFilmRunning && s.recorder.elapsed > 0.2 }
    // What launching the app sets up.
    (s.keys.highlightKey, s.keys.hidesKeys) = (BindingKey(4), { false })
    s.keys.filming = { s.snapState == .filming }
    s.keys.onPicture = { s.quickPicture() }
    taps(s.keys)
    try await run(b) { s.captured.first?.url != nil }
    s.snapStarted = s.uptime - 5
    s.toggleEyes()
    try await run(b) { s.phase == .recording && s.captured.allSatisfy { $0.url != nil } }
    #expect(s.captured.count == 2 && s.showsStack)
    // Eyes opened and closed again, with the stack there.
    s.toggleEyes()
    try await run(b) { s.snapFilmRunning }
    s.snapStarted = s.uptime - 5
    s.toggleEyes()
    try await run(b) { s.snapState == .off && s.captured.allSatisfy { $0.url != nil } }
    #expect(s.phase == .recording && s.captured.count == 3 && s.showsStack)
    s.discard()
    // Three were saved: they stay over the bar, and the shelf does not drop as well.
    try await run(b) { s.kept != nil }
    #expect(s.lastTake.count == 3 && s.kept?.snaps.count == 3 && seen.drops == 0)
  }
  @Test func theStacksPicturesPasteAsPictures() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    let target = FakeTarget("com.anthropic.claudefordesktop", b.board)
    s.promptTarget = { target }
    try await dictate(b)
    s.quickPicture()
    s.quickPicture()
    try await run(b) { s.captured.count == 2 && s.captured.allSatisfy { $0.url != nil } }
    s.clickStack()
    let files = s.captured.compactMap(\.url)
    s.pasteCaptured()
    try await run(b) { !s.sessionPasting }
    #expect(target.got == files.map { "file " + $0.lastPathComponent })
    s.discard()
  }

  // MARK: A key pressed while the words are written

  @Test func aPictureKeyPressedWhileWritingOpensThePickerAfterwardsOnce() async throws {
    let b = try TakeBench(), s = b.s
    let picker = FakePicker()
    s.snapPicker = picker
    s.screenAllowed = { true }
    s.act(.lock)
    try b.finish()
    #expect(s.phase == .transcribing)
    s.startSnap()
    s.startSnap()
    #expect(s.snapState == .off && s.afterWriting != nil)
    b.answers = [.success("Done.")]
    try await b.until { s.snapState == .picking }
    try await Task.sleep(nanoseconds: 100_000_000)
    #expect(s.afterWriting == nil && picker.offers == 1)
    await b.end()
  }
  @Test func aCancelOrANewRecordingOrALongWaitDropsThePress() async throws {
    let b = try TakeBench(), s = b.s
    let picker = FakePicker()
    s.snapPicker = picker
    s.screenAllowed = { true }
    for drop in 0..<3 {
      s.act(.lock)
      try b.finish()
      s.startSnap()
      #expect(s.afterWriting != nil)
      switch drop {
      case 0: s.act(.cancel)
      case 1: s.act(.toggle)
      default: s.afterWriting?.at -= Studio.writingWait
      }
      if drop == 1 { s.begin() }
      b.answers.append(.success("Done."))
      try await b.until { s.jobs.isEmpty }
      try await Task.sleep(nanoseconds: 100_000_000)
      #expect(s.afterWriting == nil && s.snapState == .off && picker.offers == 0, "case \(drop)")
      if s.phase != .idle { s.discard() }
    }
    await b.end()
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
    try await run(b) { s.kept != nil }
    #expect(s.lastTake.count == 2 && seen.drops == 0)
    // A video counts, with the pictures taken while it ran, and comes first.
    s.record()
    try await run(b) { s.snapFilmRunning }
    #expect(s.lastTake.isEmpty && !s.showsStack)
    s.quickPicture()
    try await run(b) { s.captured.first?.url != nil }
    #expect(s.showsStack)
    s.finishSnap()
    try await run(b) { s.kept != nil }
    #expect(s.lastTake.map(\.kind) == [.video, .picture] && s.captured.isEmpty && seen.drops == 0)
  }
  /// Two or more stay over the resting bar, to be kept or thrown away in one go.
  @Test func whatWasSavedCanBeDeletedAfterwardsAndBroughtBack() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    func record(_ count: Int) async throws {
      try await dictate(b)
      for _ in 0..<count { s.quickPicture() }
      try await run(b) { s.captured.count == count && s.captured.allSatisfy { $0.url != nil } }
      s.discard()
    }
    func shows() -> Bool { WidgetSize.shows(s) == .kept }
    // One is not worth asking about.
    try await record(1)
    try await run(b) { s.lastTake.count == 1 }
    #expect(s.kept == nil)
    try await record(3)
    try await run(b) { s.kept != nil }
    s.dismissReceipt()
    let files = s.kept!.snaps.map(\.url)
    func there() -> [Bool] { files.map { FileManager.default.fileExists(atPath: $0.path) } }
    #expect(shows() && there() == [true, true, true])
    try drawn(Indicator(s: s), WidgetSize.of(s), "after-the-end")
    // It stays under the pointer, and leaves by itself without it, with everything kept.
    s.keptPointer(inside: true)
    s.kept?.until = s.uptime - 1
    s.tick(interactive: false)
    #expect(shows())
    s.keptPointer(inside: false)
    #expect(s.kept!.until > s.uptime + 7)
    s.kept?.until = s.uptime - 1
    s.tick(interactive: false)
    #expect(s.kept == nil && there() == [true, true, true])
    // Two picked go, one stays, and Undo brings both back.
    #expect(s.offerKept(s.lastTake, of: s.recordings))
    s.pickKept(files[0].path)
    s.pickKept(files[2].path)
    try drawn(Indicator(s: s), WidgetSize.of(s), "after-the-end-two-picked")
    s.deleteKept()
    #expect(there() == [false, true, false] && s.kept?.gone.count == 2 && s.lastTake.count == 1 && shows())
    try drawn(Indicator(s: s), WidgetSize.of(s), "after-deleting")
    s.undoKept()
    #expect(there() == [true, true, true] && s.kept == nil && s.snaps.snaps.count == 4)
    // All of them.
    #expect(s.offerKept(files.compactMap(s.snap(at:)), of: s.recordings))
    s.deleteKept()
    #expect(there() == [false, false, false])
    s.kept?.until = s.uptime - 1
    s.tick(interactive: false)
    #expect(s.kept == nil && there() == [false, false, false])
    // Keep folds it at once, and so does the next recording.
    try await record(2)
    try await run(b) { s.kept != nil }
    s.keepAll()
    #expect(s.kept == nil)
    try await record(2)
    try await run(b) { s.kept != nil }
    let saved = s.kept!.snaps.map(\.url)
    try await dictate(b)
    #expect(s.kept == nil && saved.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    s.discard()
  }
  @Test func escapeKeepsThemAndDoesNothingElse() async throws {
    let keys = Keys()
    var offered = true, kept = 0, actions = 0
    keys.offersKeep = { offered }
    keys.onKeep = { kept += 1 }
    keys.onAction = { _ in actions += 1 }
    #expect(keys.route(.down(53, 0, false)) && keys.route(.up(53)))
    try await pause()
    #expect(kept == 1 && actions == 0)
    offered = false
    #expect(!keys.route(.down(53, 0, false)) && !keys.route(.up(53)))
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
