import AppKit
import DictationCore
import Testing

@testable import Studio

@MainActor final class FakePicker: SnapPicking {
  var done: ((SnapChoice?) -> Void)?
  func pick(done: @escaping @MainActor (SnapChoice?) -> Void) { self.done = done }
  func cancel() { choose(nil) }
  /// What the bar was asked to open on.
  var offered: (video: Bool, camera: Bool)?
  var offers = 0
  func offer(video: Bool, camera: Bool, changed: @escaping @MainActor (Bool, Bool) -> Void) {
    offered = (video, camera)
    offers += 1
  }
  func choose(_ choice: SnapChoice?) {
    let answer = done
    done = nil
    answer?(choice)
  }
}
@MainActor final class FakeFilm: SnapFilming {
  var url: URL?, stopped = 0, slow = false, failed: ((Error) -> Void)?, sound = false
  var target: SnapTarget?, hidden = [CGWindowID]()
  func start(
    _ target: SnapTarget, to url: URL, sound: Bool, hidden: [CGWindowID],
    level: @escaping @MainActor (Double) -> Void, failed: @escaping @MainActor (Error) -> Void
  ) async throws {
    if slow { try await Task.sleep(nanoseconds: 60_000_000) }
    while waits { try await Task.sleep(nanoseconds: 5_000_000) }
    starts += 1
    if refusesToStart { throw Issue("No") }
    self.url = url
    self.target = target
    self.hidden = hidden
    self.failed = failed
    self.sound = sound
  }
  /// How often one was asked for, and whether macOS says no to it, at the start or at the end.
  var starts = 0, refusesToStart = false, breaks = false
  /// Comes up only when a test says so.
  var waits = false
  var timing: (@MainActor (FilmTiming) -> Void)?
  func timed(_ tell: @escaping @MainActor (FilmTiming) -> Void) { timing = tell }
  var mayMoves = 0, moved = [CGDirectDisplayID](), refuses = false
  func mayMove() { mayMoves += 1 }
  func move(to screen: NSScreen, hidden: [CGWindowID]) async throws {
    if refuses { throw Issue("No") }
    moved.append(screen.number!)
  }
  /// Whether it may become an area or a window, what it became, and whether macOS says no to that.
  var mayNarrows = 0, settles = 0, narrowed = [SnapTarget](), refusesToNarrow = false, narrowWaits = false
  /// The file of before the last narrowing.
  var before: URL?
  func mayNarrow() { mayNarrows += 1 }
  func settle() { settles += 1 }
  func narrow(to target: SnapTarget, in url: URL, hidden: [CGWindowID]) async throws {
    while narrowWaits { try await Task.sleep(nanoseconds: 5_000_000) }
    if refusesToNarrow { throw Issue("No") }
    narrowed.append(target)
    // The file before goes, as it does in a real one.
    if let old = self.url { try? FileManager.default.removeItem(at: old) }
    (before, self.url) = (self.url, url)
  }
  var looks: (@MainActor (CGImage) -> Void)?
  var lookEvery = 0.0
  func look(_ show: (@MainActor (CGImage) -> Void)?, every: Double) { (looks, lookEvery) = (show, every) }
  var safely = 0
  func writeSafely() { safely += 1 }
  var face: FaceOverlay?
  func use(_ face: FaceOverlay?) { self.face = face }
  /// What the running recording was told about you, and whether it cannot draw you in.
  var later: FaceFeed?, shows = [Bool](), faceless = false
  func mayShowFace(_ feed: FaceFeed) { later = feed }
  func showFace(_ on: Bool) async throws {
    if faceless { throw Issue("No") }
    shows.append(on)
  }
  func stop() async throws {
    stopped += 1
    if breaks { throw Issue("No") }
    if let real { return try FileManager.default.copyItem(at: real, to: url!) }
    try Data("video".utf8).write(to: url!)
  }
  /// What the recording turns out to be, when the test needs a video that plays.
  var real: URL?
}
@MainActor final class FakeTarget: PromptTarget {
  let bundle: String?, board: NSPasteboard
  var got = [String]()
  init(_ bundle: String?, _ board: NSPasteboard) { (self.bundle, self.board) = (bundle, board) }
  func isCurrent() -> Bool { true }
  func paste() {
    got.append(
      board.string(forType: .fileURL).map { "file " + URL(string: $0)!.lastPathComponent }
        ?? board.string(forType: .string) ?? "nothing")
  }
}
func snapImage(_ width: Int = 60, _ height: Int = 40) -> CGImage {
  let c = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.4, alpha: 1))
  c.fill(CGRect(x: 0, y: 0, width: width, height: height))
  return c.makeImage()!
}
/// A Studio in its own folder, with nothing real behind it: no screen, no Trash, no clipboard.
@MainActor final class SnapBench {
  let folder = FileManager.default.temporaryDirectory
    .appendingPathComponent("OpenCapture-snap-" + UUID().uuidString)
  let board = NSPasteboard(name: .init("OpenCapture-snap-" + UUID().uuidString))
  let picker = FakePicker(), film = FakeFilm(), s: Studio
  init() {
    s = Studio(root: folder)
    s.snapPicker = picker
    s.snapFilm = film
    s.snapPicture = { _, _ in snapImage() }
    s.screenAllowed = { true }
    // Never the real System Settings.
    s.askPermission = { _ in }
    s.promptBoard = board
    s.promptTarget = { nil }
    s.keysReleased = {}
    s.clipboard = Clipboard(board)
    s.defaults = UserDefaults(suiteName: folder.lastPathComponent)!
    let bin = folder.appendingPathComponent("Bin")
    s.snaps.trash = { url in
      try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
      let place = bin.appendingPathComponent(url.lastPathComponent)
      try FileManager.default.moveItem(at: url, to: place)
      return place
    }
  }
  func end() {
    board.releaseGlobally()
    UserDefaults.standard.removePersistentDomain(forName: folder.lastPathComponent)
    try? FileManager.default.removeItem(at: folder)
  }
  var anywhere: SnapTarget { .area(CGRect(x: 0, y: 0, width: 60, height: 40), NSScreen.screens[0]) }
  func until(_ what: () -> Bool) async throws {
    for _ in 0..<300 where !what() { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(what())
  }
  func snapPicture() async throws -> Snap {
    s.snap()
    picker.choose(SnapChoice(target: anywhere))
    try await until { s.shownSnap != nil }
    return try #require(s.shownSnap)
  }
}

@MainActor struct SnapTests {
  @Test func aReadOffTheMainThreadListsWhatIsThereAndNeverUndoesANewerOne() async throws {
    let b = SnapBench()
    defer { b.end() }
    let first = try b.s.snaps.add(snapImage())
    // A file that arrived some other way, as one copied in Finder does.
    try ScreenPicture.save(snapImage(), to: b.s.snaps.root.appendingPathComponent("copied.png"))
    #expect(b.s.snaps.snaps.count == 1)
    await b.s.snaps.refresh()
    #expect(b.s.snaps.snaps.count == 2)

    // Pinned while the folder was being read: the read started too early to know.
    b.s.snaps.whileReading = { b.s.snaps.pin(first, true) }
    await b.s.snaps.refresh()
    #expect(b.s.snaps.pinned.map(\.id) == [first.id])
  }

  @Test func aPictureIsSavedCopiedAndShown() async throws {
    let b = SnapBench()
    defer { b.end() }
    let snap = try await b.snapPicture()
    #expect(b.s.snapState == .off && b.s.showsResult && b.s.receipt == "Copied to clipboard")
    #expect(FileManager.default.fileExists(atPath: snap.url.path) && !snap.url.path.contains(" "))
    #expect(b.board.string(forType: .fileURL) == snap.url.absoluteString)
    #expect(b.board.data(forType: .png) != nil)
    b.s.copyPath(snap)
    #expect(b.board.string(forType: .string) == snap.url.path && b.s.receipt == "Path copied")
    #expect(b.s.snaps.thumbnail(snap) != nil)
  }
  @Test func givingUpLeavesNothingBehind() {
    let b = SnapBench()
    defer { b.end() }
    b.s.snap()
    #expect(b.s.snapState == .picking)
    b.s.begin()
    #expect(b.s.phase == .idle)
    b.s.snap()
    #expect(b.s.snapState == .off && b.s.snaps.snaps.isEmpty && !b.s.showsResult)
  }
  @Test func aVideoCanBeFinishedAtAnyMoment() async throws {
    for slow in [false, true] {
      let b = SnapBench()
      defer { b.end() }
      b.film.slow = slow
      b.s.snap()
      b.picker.choose(SnapChoice(target: b.anywhere, video: true))
      if !slow { try await b.until { b.s.snapFilmRunning } }
      b.s.record()
      try await b.until { b.s.shownSnap != nil }
      #expect(b.film.stopped == 1 && b.s.shownSnap?.kind == .video && b.s.snapState == .off)
    }
  }
  @Test func aCancelledVideoGoesToTheTrashAndComesBack() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    b.s.cancelSnap()
    try await b.until { b.s.receipt == Studio.tossed }
    #expect(b.s.snaps.snaps.isEmpty && b.s.shownSnap == nil)
    b.s.undoToss()
    #expect(b.s.snaps.snaps.count == 1 && b.s.shownSnap?.kind == .video)
  }
  @Test func aVideoThatMacOSStopsIsKept() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    b.film.failed?(Issue("The display went away."))
    try await b.until { b.s.shownSnap != nil }
    #expect(b.s.snaps.snaps.count == 1)
  }
  @Test func aFailedPictureSaysSo() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.snapPicture = { _, _ in throw Issue("No") }
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere))
    try await b.until { b.s.receipt == "Couldn't snap the screen" }
    #expect(b.s.snapState == .off)
  }
  /// macOS can keep a request for the screen forever. That must not lock the widget.
  @Test func aPictureThatNeverComesGivesTheWidgetBack() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.screenLimit = 0.05
    b.s.snapPicture = { _, _ in
      await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in }
      return snapImage()
    }
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere))
    #expect(b.s.snapState == .taking)
    try await b.until { b.s.receipt == "Couldn't snap the screen" }
    #expect(b.s.snapState == .off && b.s.snaps.snaps.isEmpty)
    b.s.screenLimit = 10  // The next one does come, and a busy Mac needs a moment.
    b.s.snapPicture = { _, _ in snapImage() }
    _ = try await b.snapPicture()
  }
  /// Quitting in the middle of a video still leaves a complete file.
  @Test func quittingFinishesTheVideo() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.film.slow = true
    b.s.library.preferences.snapPaste = .snap
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    #expect(b.s.snapState == .filming)
    await b.s.shutdown()
    #expect(b.film.stopped == 1 && b.s.snapState == .off)
    #expect(b.s.snaps.snaps.map(\.kind) == [.video])
  }
  @Test func aPromptThatWasWaitingStillWaitsAfterTheNextOnePastes() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.putOnShelf("First", words: [], shots: [])
    b.s.foldShelf()
    let target = FakeTarget("com.example.chat", b.board)
    b.s.promptTarget = { target }
    b.s.putOnShelf("Second", words: [], shots: [])
    b.s.deliverPrompt()
    try await b.until { b.s.shownPrompt != nil }
    #expect(target.got == ["Second"] && b.s.pastedShelf?.text == "Second")
    #expect(b.s.shelf?.text == "First" && !b.s.shelfOpen)
    // Once it has been pasted too, nothing waits.
    b.s.pasteShelf()
    try await b.until { target.got.count == 2 && !b.s.pasting }
    #expect(target.got.last == "First" && b.s.shelf == nil)
  }
  @Test func aCircleWithoutItsPictureOpensThePrompt() async throws {
    let b = SnapBench()
    defer { b.end() }
    let target = FakeTarget("com.example.chat", b.board)
    b.s.promptTarget = { target }
    b.s.screenLimit = 0.05
    b.s.takePicture = { _ in throw Issue("No") }
    b.s.highlightOn = true
    b.s.phase = .recording
    var finder = LoopFinder(), found: LoopFinder.Loop?
    for i in 0...60 where found == nil {
      let a = Double(i) / 40 * 2.1 * .pi
      found = finder.add(CGPoint(x: 300 + 70 * cos(a), y: 300 + 45 * sin(a)), at: Double(i) * 0.02)
    }
    let loop = try #require(found)
    #expect(
      b.s.circled(
        loop, screen: CGRect(x: 0, y: 0, width: 800, height: 600), display: 1, scale: 1) == 1)
    let shots = await b.s.collectPictures()
    b.s.phase = .idle
    b.s.putOnShelf("Make this red", words: [], shots: shots)
    b.s.endAgentTake(keepingPictures: true)
    b.s.deliverPrompt()
    #expect(b.s.shelf?.lost == true && b.s.showsShelf && !b.s.pasting && target.got.isEmpty)
    b.s.putOnShelf("Next", words: [], shots: [])
    #expect(b.s.shelf?.lost == false)
  }
  /// Keys held during a paste start the take when it is done, and not if they came up.
  @Test func holdingTheKeysDuringAPasteIsRemembered() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.pasting = true
    b.s.gesture(.start)
    #expect(b.s.afterPaste == .speech && b.s.phase == .idle)
    b.s.gesture(.finish)
    #expect(b.s.afterPaste == nil)
    b.s.agentGesture(.start)
    #expect(b.s.afterPaste == .magic)
    b.s.pasteEnded()
    #expect(b.s.afterPaste == nil && !b.s.pasting)
  }
  @Test func tossingAnotherSnapKeepsTheCardAndItsWords() async throws {
    let b = SnapBench()
    defer { b.end() }
    let first = try await b.snapPicture()
    b.s.dismissReceipt()
    let second = try await b.snapPicture()
    b.s.addWords()
    b.s.addition = "Make it blue"
    b.s.tossSnap(first)
    #expect(b.s.snaps.snaps.map(\.id) == [second.id])
    #expect(b.s.shownSnap?.id == second.id && b.s.adding && b.s.addition == "Make it blue")
  }
  /// The model can be stopped under a change, for example when a dictation ends.
  @Test func aModelThatIsGoneIsAnErrorNotACrash() async {
    let engine = CleanupEngine()
    await #expect(throws: (any Error).self) {
      _ = try await engine.reshape("Hello", request: "Shorter")
    }
  }
  @Test func pinsSurviveARestartAndTossUndoes() async throws {
    let b = SnapBench()
    defer { b.end() }
    let snap = try await b.snapPicture()
    b.s.pinSnap(snap, true)
    #expect(b.s.shownSnap?.pinned == true)
    let again = Studio(root: b.folder)
    #expect(again.snaps.pinned.map(\.id) == [snap.id])
    b.s.tossSnap(snap)
    #expect(b.s.snaps.snaps.isEmpty && b.s.receipt == Studio.tossed && b.s.shownSnap == nil)
    b.s.undoToss()
    #expect(b.s.snaps.pinned.map(\.id) == [snap.id] && b.s.shownSnap != nil)
  }
  @Test func theFolderIsTheTruth() async throws {
    let b = SnapBench()
    defer { b.end() }
    let first = try b.s.snaps.newFile(.picture), now = Date()
    try ScreenPicture.save(snapImage(), to: first)
    #expect(try b.s.snaps.newFile(.picture, now: now) != first)
    try Data().write(to: b.s.snaps.root.appendingPathComponent("notes.txt"))
    b.s.snaps.reload()
    #expect(b.s.snaps.snaps.map(\.url.lastPathComponent) == [first.lastPathComponent])
    try FileManager.default.removeItem(at: first)
    b.s.snaps.reload()
    #expect(b.s.snaps.snaps.isEmpty)
  }
  @Test func pastingASnapFollowsTheSettingAndTheApp() async throws {
    for (choice, bundle, wants) in [
      (SnapPaste.off, "com.apple.Notes", nil), (.snap, "com.apple.Notes", "file"),
      (.snap, "com.apple.Terminal", "path"), (.path, "com.apple.Notes", "path"),
    ] as [(SnapPaste, String, String?)] {
      let b = SnapBench()
      defer { b.end() }
      b.s.library.preferences.snapPaste = choice
      b.s.snapRead = {}
      b.board.clearContents()
      b.board.setString("mine", forType: .string)
      let target = FakeTarget(bundle, b.board)
      b.s.promptTarget = { target }
      let snap = try await b.snapPicture()
      if wants == nil { try await Task.sleep(nanoseconds: 50_000_000) } else {
        try await b.until { b.s.receipt == "Pasted" }
      }
      #expect(target.got == (wants == nil ? [] : wants == "file" ? ["file " + snap.name] : [snap.url.path]))
      // Only one that was not pasted stays on the clipboard.
      if wants == nil {
        #expect(b.board.string(forType: .fileURL) == snap.url.absoluteString)
      } else {
        try await b.until { b.board.string(forType: .string) == "mine" }
        #expect(b.board.string(forType: .fileURL) == nil)
      }
    }
  }
  @Test func aSnapWithNowhereToGoStaysOnTheClipboard() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.library.preferences.snapPaste = .snap
    b.s.snapRead = {}
    b.board.clearContents()
    b.board.setString("mine", forType: .string)
    b.s.promptTarget = { nil }
    let snap = try await b.snapPicture()
    try await Task.sleep(nanoseconds: 600_000_000)
    #expect(b.board.string(forType: .fileURL) == snap.url.absoluteString && b.s.receipt != "Pasted")
  }
  @Test func wordsTurnASnapIntoAPrompt() async throws {
    let b = SnapBench()
    defer { b.end() }
    let snap = try await b.snapPicture()
    b.s.addWords()
    #expect(b.s.adding)
    b.s.addition = "Why is Thursday low?"
    b.s.submitWords()
    // Nowhere to paste, so it waits as an open prompt.
    try await b.until { b.s.shelfOpen }
    #expect(b.s.shelf?.text == "Why is Thursday low? [image 1]" && b.s.shelf?.shots.count == 1)
    b.s.clearShelf()
    #expect(FileManager.default.fileExists(atPath: snap.url.path))
  }
  @Test func theResultWaitsWhileItIsUsed() async throws {
    let b = SnapBench()
    defer { b.end() }
    _ = try await b.snapPicture()
    b.s.receiptUntil = b.s.uptime + 0.01
    b.s.previewFraction = 0.5
    b.s.widgetHovered = true
    try await Task.sleep(nanoseconds: 30_000_000)
    b.s.tick(interactive: false)
    #expect(b.s.showsResult)
    b.s.widgetHovered = false
    b.s.receiptUntil = b.s.uptime - 1
    b.s.tick(interactive: false)
    #expect(!b.s.showsResult && b.s.receipt.isEmpty)
  }
}
