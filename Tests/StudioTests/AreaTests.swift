import AVFoundation
import AppKit
import DictationCore
import Testing

@testable import Studio

@MainActor final class FakeArea: AreaChoosing {
  var done: ((AreaChoice) -> Void)?, asked = [NSScreen](), closed = 0
  var isPressed = false
  let windows: [CGWindowID] = [9001]
  func ask(on screen: NSScreen, still: Bool, done: @escaping @MainActor (AreaChoice) -> Void) {
    asked.append(screen)
    self.done = done
  }
  func replace(on screens: [NSScreen], done: @escaping @MainActor (AreaChoice, NSScreen) -> Void) {
    guard let screen = screens.first else { return }
    ask(on: screen, still: true) { done($0, screen) }
  }
  func close() {
    closed += 1
    done = nil
  }
  func choose(_ choice: AreaChoice) {
    let answer = done
    done = nil
    isPressed = false
    answer?(choice)
  }
  var isOpen: Bool { done != nil }
}

/// The first seconds of a screen recording, in which it can become an area or a window.
@MainActor struct AreaTests {
  @MainActor private final class Bench {
    let b = SnapBench(), area = FakeArea()
    let left = PretendScreen(71, CGRect(x: 0, y: 0, width: 1920, height: 1080))
    let right = PretendScreen(72, CGRect(x: 1920, y: 0, width: 1080, height: 1920))
    var shows = [GlowShows?](), window: CGRect? = CGRect(x: 300, y: 200, width: 800, height: 500)
    var s: Studio { b.s }
    var film: FakeFilm { b.film }
    init() {
      s.areaLayer = area
      s.screens = { [left = self.left] in [left] }
      s.pointerScreen = { [left] in left }
      s.onGlow = { [unowned self] in shows.append($0) }
      s.windowPlace = { [unowned self] _ in window }
      let keys = s.keys
      keys.hidesKeys = { false }
      // What `start` connects in the app.
      keys.phase = { [unowned self] in s.phase }
      keys.choosing = { [unowned self] in s.asksArea }
      keys.onChoosing = { [unowned self] in s.endArea() }
      keys.onRecord = { [unowned self] in s.recordPressed(face: $0) }
      keys.onRecordHold = { [unowned self] in s.recordHeld($0) }
      keys.onAction = { [unowned self] in s.act($0) }
    }
    let part = CGRect(x: 100, y: 540, width: 960, height: 270)
    func tick() { s.tick(interactive: false) }
    /// `waits` keeps the layer for as long as the test needs, also on a busy Mac.
    func running(waits: Bool = true) async throws {
      try await b.until { s.snapFilmRunning }
      // A real recording has its file from the start, so nothing else gets that name.
      if let url = film.url { FileManager.default.createFile(atPath: url.path, contents: nil) }
      tick()
      if waits, s.areaUntil != nil { s.areaUntil = s.uptime + 600 }
    }
    func until(_ what: () -> Bool) async throws {
      try await b.until {
        tick()
        return what()
      }
    }
    func saved() async throws -> Snap {
      s.finishSnap()
      try await b.until { s.shownSnap != nil }
      return try #require(s.shownSnap)
    }
    func heard() async {
      await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
    }
    /// Your voice is recorded, hands-free.
    func speak() async throws {
      try Files.dir(b.folder.appendingPathComponent("Temporary"))
      s.shelfFolder.root = b.folder.appendingPathComponent("shelf")
      s.recorder.fixtureInput = DraftTests.speech
      (s.mic, s.ready) = (true, true)
      s.act(.lock)
      try await until { s.elapsed > 0.2 }
      #expect(s.phase == .recording)
    }
  }
  private func isArea(_ target: SnapTarget?, _ rect: CGRect) -> Bool {
    if case .area(rect, _) = target { return true }
    return false
  }
  private func isWindow(_ target: SnapTarget?, _ id: CGWindowID) -> Bool {
    if case .window(id, _) = target { return true }
    return false
  }

  // MARK: What is chosen

  @Test func nothingChosenLeavesTheWholeScreen() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.s.record()
    // It is there with the recording, not after it, and it does not hold it up.
    #expect(t.s.snapState == .filming && t.area.asked.map(ObjectIdentifier.init) == [t.left].map(ObjectIdentifier.init) && t.area.isOpen)
    try await t.running(waits: false)
    if case .screen = t.film.target {} else { Issue.record("Not the whole display") }
    #expect(t.film.mayNarrows == 1 && t.s.asksArea)
    let until = try #require(t.s.areaUntil)
    #expect(abs(until - t.s.uptime - Studio.areaTime) < 1)
    t.s.areaUntil = t.s.uptime
    t.tick()
    #expect(!t.area.isOpen && !t.s.asksArea && t.film.settles == 1)
    #expect(t.s.snapState == .filming && t.film.narrowed.isEmpty && t.s.filmNote == nil)
    #expect(try await t.saved().url == t.film.url && t.s.snaps.snaps.count == 1)
  }
  @Test func aDragMakesItThatArea() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.s.screens = { [t.left, t.right] }
    t.s.record()
    try await t.running()
    let before = t.s.snapFile
    t.area.choose(.area(t.part))
    try await t.until { t.s.filmNote == "Recording this area" }
    #expect(t.film.narrowed.count == 1 && isArea(t.film.narrowed.first, t.part) && isArea(t.s.filmed?.target, t.part))
    #expect(t.s.snapFile != before && t.s.snapFile == t.film.url && !t.s.asksArea && t.film.settles == 1)
    // From now on it stays there, wherever the pointer goes.
    #expect(t.s.filmDisplay == nil && t.s.filmed?.follows == false)
    let snap = try await t.saved()
    #expect(snap.url == t.film.url && t.s.snaps.snaps.count == 1)
    // The notes with the video are about the area from its first picture on.
    let shown = try #require(FilmNote.notes(snap.url)).filmed
    #expect(shown.count == 1 && shown[0].at == 0)
    #expect(abs(shown[0].part.minY - 0.25) < 0.001 && abs(shown[0].part.width - 0.5) < 0.001)
  }
  @Test func aClickOnAWindowMakesItThatWindow() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.s.record()
    try await t.running()
    t.area.choose(.window(77))
    try await t.until { t.s.filmNote == "Recording this window" }
    #expect(isWindow(t.film.narrowed.first, 77) && t.s.highlight.oneWindow)
    _ = try await t.saved()
  }
  @Test func aClickOnTheDesktopLeavesTheWholeScreen() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.s.record()
    try await t.running()
    t.area.choose(.whole)
    #expect(!t.s.asksArea && t.s.narrowing == nil && t.film.settles == 1)
    #expect(t.film.narrowed.isEmpty && t.s.snapState == .filming)
    _ = try await t.saved()
  }
  @Test func whenItCannotTheWholeScreenGoesOnAndItSaysSo() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.film.refusesToNarrow = true
    t.s.record()
    try await t.running()
    let file = t.s.snapFile
    t.area.choose(.area(t.part))
    try await t.until { t.s.filmNote == Studio.stillWhole }
    #expect(t.s.snapState == .filming && t.s.snapFile == file && t.s.filmed?.follows == true)
    #expect(try await t.saved().url == file)
  }
  /// Finishing right after choosing. Nobody should get a video of something else than they chose.
  @Test func finishingWaitsForTheChoice() async throws {
    for fails in [false, true] {
      let t = Bench()
      defer { t.b.end() }
      t.film.waits = true
      t.film.narrowWaits = true
      t.film.refusesToNarrow = fails
      t.s.record()
      // The recorder is not even running yet.
      t.area.choose(.area(t.part))
      t.film.waits = false
      try await t.b.until { t.s.snapFilmRunning }
      t.s.finishSnap()
      try await Task.sleep(for: .milliseconds(60))
      #expect(t.film.stopped == 0 && t.s.snapState == .saving)
      t.film.narrowWaits = false
      try await t.b.until { t.s.shownSnap != nil }
      #expect(t.film.stopped == 1 && t.film.narrowed.count == (fails ? 0 : 1) && t.s.shownSnap?.url == t.film.url)
      #expect(t.s.receipt == (fails ? "Copied · the whole screen" : "Copied to clipboard"))
    }
  }
  /// A drag may take longer than the layer would wait.
  @Test func aDragThatHasBegunIsNotCutShort() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.s.record()
    try await t.running()
    t.area.isPressed = true
    t.s.areaUntil = t.s.uptime - 1
    t.tick()
    #expect(t.s.asksArea && t.area.isOpen)
    t.area.choose(.area(t.part))
    try await t.until { t.film.narrowed.count == 1 }
    _ = try await t.saved()
  }
  @Test func theOfferComesAlongToAnotherDisplay() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.s.screens = { [t.left, t.right] }
    t.s.record()
    try await t.running()
    // Not while something is being chosen on this one.
    t.area.isPressed = true
    t.s.pointerScreen = { t.right }
    let end = t.s.uptime + DisplayFollower.settle + 0.15
    while t.s.uptime < end {
      t.tick()
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(t.film.moved.isEmpty)
    t.area.isPressed = false
    try await t.until { t.film.moved == [72] && t.area.asked.map(ObjectIdentifier.init) == [t.left, t.right].map(ObjectIdentifier.init) }
    #expect(t.shows.last == GlowShows(frame: t.right.frame, whole: true))
    _ = try await t.saved()
  }
  @Test func itGoesWithTheRecordingAndIsNotForWhatWasPicked() async throws {
    let t = Bench()
    defer { t.b.end() }
    t.s.record()
    try await t.running()
    t.s.finishSnap()
    #expect(!t.area.isOpen && !t.s.asksArea)
    try await t.b.until { t.s.shownSnap != nil }
    // An area from the picker, and the tour, which has its own words on the screen.
    t.s.snap()
    t.b.picker.choose(SnapChoice(target: t.b.anywhere, video: true))
    try await t.running()
    #expect(t.area.asked.count == 1)
    _ = try await t.saved()
    t.s.dismissReceipt()
    t.s.startTour(from: .snap)
    t.s.record()
    #expect(t.s.snapState == .filming && t.area.asked.count == 1 && t.s.tourHint.hasPrefix("This records a video"))
    try await t.running()
    t.s.finishSnap()
    try await t.b.until { t.s.snapState == .off }
  }

  // MARK: While you speak

  @Test func theEyesOfferItAndRememberItThroughAPause() async throws {
    let t = Bench(), s = t.s
    defer { t.b.end() }
    try await t.speak()
    s.toggleEyes()
    #expect(t.area.asked.map(ObjectIdentifier.init) == [t.left].map(ObjectIdentifier.init) && s.captured.first?.kind == .screen)
    try await t.running()
    t.area.choose(.area(t.part))
    try await t.until { s.captured.first?.kind == .area && s.narrowing == nil }
    #expect(s.sessionNote == "Recording this area" && s.phase == .recording)
    #expect(t.shows.last == GlowShows(frame: t.part, whole: false))
    // A pause rests the screen. The same area goes on after it, without asking again.
    s.snapStarted = s.uptime - 5
    s.act(.pause)
    #expect(s.phase == .paused && t.shows.last == GlowShows(frame: t.part, whole: false, dim: true))
    try await t.until { s.snapState == .off }
    #expect(t.shows.last == GlowShows(frame: t.part, whole: false, dim: true))
    s.act(.pause)
    try await t.until { s.snapFilmRunning }
    #expect(isArea(t.film.target, t.part) && t.area.asked.count == 1)
    #expect(t.shows.last == GlowShows(frame: t.part, whole: false))
    // The eyes close, and with them the glow. The voice goes on.
    s.closeEyes()
    #expect(t.shows.last == .some(nil) && s.phase == .recording)
    try await t.until { s.snapState == .off }
    s.act(.cancel)
    s.saveDraft()
    try await t.b.until { s.phase == .idle }
  }
  @Test func whenItCannotWhileYouSpeakItSaysSoToo() async throws {
    let t = Bench(), s = t.s
    defer { t.b.end() }
    t.film.refusesToNarrow = true
    try await t.speak()
    s.toggleEyes()
    try await t.running()
    t.area.choose(.window(5))
    try await t.until { s.sessionNote == Studio.stillWhole }
    #expect(s.eyesOpen && s.phase == .recording && s.captured.first?.kind == .screen)
    s.act(.cancel)
    s.saveDraft()
    try await t.b.until { s.phase == .idle }
  }

  // MARK: Keys

  private func press(_ keys: Keys, _ key: Int, _ mods: Int = 0) -> (down: Bool, up: Bool) {
    (keys.route(.down(key, mods, false)), keys.route(.up(key)))
  }
  @Test func escapeOnlyTakesTheLayerAway() async throws {
    let t = Bench(), keys = t.s.keys
    defer { t.b.end() }
    t.s.record()
    try await t.running()
    #expect(keys.route(.down(53, 0, false)) && keys.route(.down(53, 0, true)) && keys.route(.up(53)))
    await t.heard()
    #expect(!t.s.asksArea && !t.area.isOpen && t.s.snapState == .filming && !t.s.snapAsks)
    // The next one is for the app in front again.
    let next = press(keys, 53)
    #expect(!next.down && !next.up)
    await t.heard()
    #expect(t.s.snapState == .filming)
    _ = try await t.saved()
  }
  @Test func anyOtherKeyEndsItAndArrives() async throws {
    let t = Bench(), keys = t.s.keys
    defer { t.b.end() }
    for mods in [0, 8] {
      t.s.record()
      try await t.running()
      #expect(t.s.asksArea)
      if mods == 0 {
        let typed = press(keys, 0)
        #expect(!typed.down && !typed.up)
      } else {
        // A click with a modifier is for the app too.
        #expect(!keys.route(.flags(mods)))
      }
      await t.heard()
      #expect(!t.s.asksArea && t.s.snapState == .filming && t.film.narrowed.isEmpty)
      _ = keys.route(.flags(0))
      _ = try await t.saved()
      t.s.dismissReceipt()
    }
  }
  /// The keys that began it stay down, repeat, and end it when they come up. A drag works meanwhile.
  @Test func holdingTheKeysAndDragging() async throws {
    let t = Bench(), keys = t.s.keys
    defer { t.b.end() }
    var clock = 1000.0
    keys.now = { clock }
    t.s.updateAgentKey()
    let chord = PressShortcut.record.standard, key = chord.key!
    _ = keys.route(.flags(chord.mods))
    #expect(keys.route(.down(key, chord.mods, false)))
    await t.heard()
    #expect(t.s.snapState == .filming && t.s.asksArea)
    try await t.running()
    #expect(keys.route(.down(key, chord.mods, true)))
    await t.heard()
    #expect(t.s.asksArea)
    t.area.isPressed = true
    t.area.choose(.area(t.part))
    try await t.until { t.film.narrowed.count == 1 && t.s.narrowing == nil }
    #expect(t.s.snapState == .filming)
    clock += 4
    #expect(keys.route(.up(key)))
    _ = keys.route(.flags(0))
    try await t.b.until { t.s.shownSnap != nil }
    #expect(t.film.stopped == 1 && t.s.shownSnap?.url == t.film.url)
  }
  /// With the keys held, the first Escape is for the layer. The next one cancels, as ever.
  @Test func escapeInAHoldTakesTheLayerFirst() async throws {
    let t = Bench(), keys = t.s.keys
    defer { t.b.end() }
    t.s.updateAgentKey()
    let chord = PressShortcut.record.standard
    _ = keys.route(.flags(chord.mods))
    _ = keys.route(.down(chord.key!, chord.mods, false))
    await t.heard()
    try await t.running()
    #expect(press(keys, 53, chord.mods) == (true, true))
    await t.heard()
    #expect(!t.s.asksArea && t.s.snapState == .filming)
    #expect(press(keys, 53, chord.mods) == (true, true))
    try await t.b.until { t.s.receipt == Studio.tossed }
  }
  /// Letting go after a tap is not a key press, so the layer stays for its three seconds.
  @Test func lettingGoOfATapKeepsTheLayer() async throws {
    let t = Bench(), keys = t.s.keys
    defer { t.b.end() }
    keys.now = { 1000 }
    t.s.updateAgentKey()
    let chord = PressShortcut.record.standard
    _ = keys.route(.flags(chord.mods))
    _ = keys.route(.down(chord.key!, chord.mods, false))
    await t.heard()
    _ = keys.route(.up(chord.key!))
    _ = keys.route(.flags(8))
    _ = keys.route(.flags(0))
    await t.heard()
    #expect(t.s.asksArea && t.s.snapState == .filming)
    try await t.running()
    _ = try await t.saved()
  }

  // MARK: The layer itself

  @Test func theLayerTellsADragFromAClick() throws {
    _ = NSApplication.shared
    let layer = AreaLayer(unseen: true), screen = PretendScreen(71, CGRect(x: 100, y: 50, width: 1200, height: 800))
    layer.list = { [SnapWindow(id: 5, rect: CGRect(x: 300, y: 200, width: 400, height: 300))] }
    var got = [AreaChoice]()
    func ask() throws -> AreaView {
      layer.ask(on: screen, still: true) { got.append($0) }
      return try #require(layer.view)
    }
    var view = try ask()
    let panel = try #require(layer.panel)
    #expect(!panel.canBecomeKey && !panel.canBecomeMain && panel.level < .floating && panel.level > .normal)
    #expect(panel.styleMask.contains(.nonactivatingPanel) && layer.windows.count == 1)
    view.point(at: CGPoint(x: 400, y: 300))
    #expect(view.lit?.id == 5)
    view.press(at: CGPoint(x: 400, y: 300))
    #expect(layer.isPressed)
    view.point(at: CGPoint(x: 900, y: 700))
    #expect(view.lit == nil)
    view.letGo(at: CGPoint(x: 900, y: 700))
    if case .area(let rect) = try #require(got.last) {
      #expect(rect == CGRect(x: 400, y: 300, width: 500, height: 400))
    } else { Issue.record("Not an area") }
    // One press, and it is gone.
    #expect(layer.panel == nil && !layer.isPressed && layer.windows.isEmpty)
    view = try ask()
    view.press(at: CGPoint(x: 400, y: 300))
    view.letGo(at: CGPoint(x: 405, y: 303))
    if case .window(5) = try #require(got.last) {} else { Issue.record("Not the window") }
    view = try ask()
    view.press(at: CGPoint(x: 1000, y: 700))
    view.letGo(at: CGPoint(x: 1000, y: 700))
    if case .whole = try #require(got.last) {} else { Issue.record("Not the whole screen") }
    // A line has nothing in it to record.
    view = try ask()
    view.press(at: CGPoint(x: 200, y: 200))
    view.letGo(at: CGPoint(x: 900, y: 202))
    if case .whole = try #require(got.last) {} else { Issue.record("Not the whole screen") }
    _ = try ask()
    layer.close()
    #expect(got.count == 4 && layer.panel == nil)
  }

  // MARK: The glow

  @Test func theGlowGoesAroundWhatIsRecorded() async throws {
    let t = Bench(), s = t.s
    defer { t.b.end() }
    s.record()
    #expect(t.shows == [GlowShows(frame: t.left.frame, whole: true)])
    try await t.running()
    t.tick()
    // Told once, not at every look.
    #expect(t.shows.count == 1)
    t.area.choose(.window(77))
    let first = try #require(t.window)
    try await t.until { t.shows.last == GlowShows(frame: first, whole: false) }
    // It goes along with the window, and away with it.
    t.window = first.offsetBy(dx: 40, dy: -10)
    t.tick()
    #expect(t.shows.last == GlowShows(frame: first.offsetBy(dx: 40, dy: -10), whole: false))
    t.window = nil
    t.tick()
    #expect(t.shows.last == .some(nil))
    t.window = first
    t.tick()
    // Finished: away at once, not when the file is ready.
    s.finishSnap()
    #expect(s.snapState == .saving && t.shows.last == .some(nil) && s.glow == nil)
    try await t.b.until { s.shownSnap != nil }
  }
  @Test func theGlowCanBeSwitchedOff() async throws {
    let t = Bench(), s = t.s
    defer { t.b.end() }
    s.library.preferences.filmGlow = false
    s.record()
    try await t.running()
    #expect(t.shows.isEmpty)
    s.library.preferences.filmGlow = nil
    t.tick()
    #expect(t.shows.count == 1)
    s.library.preferences.filmGlow = false
    t.tick()
    #expect(t.shows.last == .some(nil))
    _ = try await t.saved()
  }
  /// It is drawn once and left alone, and nothing on it can be clicked.
  @Test func theGlowCostsNothingWhileItIsThere() throws {
    _ = NSApplication.shared
    let glow = RecordingGlow(unseen: true)
    glow.show(GlowShows(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), whole: true), still: true)
    let panel = try #require(glow.panel), view = try #require(glow.view)
    #expect(panel.ignoresMouseEvents && !panel.canBecomeKey && !panel.isOpaque && glow.windows.count == 1)
    #expect(panel.frame == CGRect(x: 0, y: 0, width: 1920, height: 1080))
    view.layoutSubtreeIfNeeded()
    func all(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(all) }
    let layers = all(try #require(view.layer))
    #expect(layers.allSatisfy { ($0.animationKeys() ?? []).isEmpty })
    // Only narrow strips have something in them.
    #expect(view.layer?.sublayers?.allSatisfy { min($0.frame.width, $0.frame.height) <= GlowView.inside } == true)
    let area = CGRect(x: 200, y: 200, width: 600, height: 400)
    glow.show(GlowShows(frame: area, whole: false), still: true)
    #expect(glow.panel === panel && panel.frame == area.insetBy(dx: -GlowView.outside, dy: -GlowView.outside))
    glow.show(GlowShows(frame: area, whole: false, dim: true), still: true)
    #expect(view.layer?.opacity ?? 1 < 0.5 && (view.layer?.animationKeys() ?? []).isEmpty)
    glow.show(nil)
    #expect(glow.panel == nil && glow.windows.isEmpty)
  }

  // MARK: For real

  /// A real display becomes an area of it. Nothing of the picture is kept or looked at.
  @Test(.enabled(if: ScreenPicture.allowed))
  func aRealRecordingBecomesAnArea() async throws {
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("OpenCapture-narrow-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = folder.appendingPathComponent("whole.mp4"), second = folder.appendingPathComponent("part.mp4")
    let film = SnapFilm(), screen = NSScreen.screens[0], scale = screen.backingScaleFactor
    var failures = 0
    film.mayNarrow()
    let called = ProcessInfo.processInfo.systemUptime
    try await film.start(
      .screen(screen), to: first, sound: false, hidden: [], level: { _ in }, failed: { _ in failures += 1 })
    let started = ProcessInfo.processInfo.systemUptime
    try await Task.sleep(for: .seconds(1))
    // What cannot be filmed leaves the recording as it was.
    await #expect(throws: (any Error).self) {
      try await film.narrow(
        to: .window(4_000_000_000, screen), in: folder.appendingPathComponent("none.mp4"), hidden: [])
    }
    let area = CGRect(x: screen.frame.minX + 100, y: screen.frame.minY + 100, width: 600, height: 300)
    let asked = ProcessInfo.processInfo.systemUptime
    try await film.narrow(to: .area(area, screen), in: second, hidden: [])
    let took = ProcessInfo.processInfo.systemUptime - asked
    film.settle()
    try await Task.sleep(for: .seconds(1))
    let stopping = ProcessInfo.processInfo.systemUptime
    try await film.stop()
    let stopped = ProcessInfo.processInfo.systemUptime
    // One file, in the shape of the area, as long as the recording was.
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["part.mp4"])
    let asset = AVURLAsset(url: second)
    let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
    let length = try await asset.load(.duration).seconds, size = try await track.load(.naturalSize)
    print("NARROWED in", took, "s, video", length, "s of", stopping - started, "to", stopped - called, "s, size", size)
    #expect(failures == 0 && size == CGSize(width: 600 * scale, height: 300 * scale))
    #expect(length > stopping - started - 0.6 && length < stopped - called + 0.3)
  }
}
