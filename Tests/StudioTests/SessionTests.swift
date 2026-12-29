import AVFoundation
import AppKit
import DictationCore
import Testing

@testable import Studio

/// A hands-free Magic Capture with pictures and videos in it. Whatever happens, nothing is lost.
@MainActor struct SessionTests {
  private var screen: NSScreen { NSScreen.screens[0] }
  private func bench() throws -> SnapBench {
    let b = SnapBench()
    try Files.dir(b.folder.appendingPathComponent("Temporary"))
    b.s.shelfFolder.root = b.folder.appendingPathComponent("shelf")
    b.s.recorder.fixtureInput = DraftTests.speech
    b.s.ready = true
    b.s.takePicture = { _ in snapImage() }
    b.s.pointerScreen = { NSScreen.screens[0] }
    b.s.pointerWindow = { SnapWindow(id: 7, rect: CGRect(x: 0, y: 0, width: 50, height: 50)) }
    return b
  }
  private func run(
    _ b: SnapBench, _ limit: Double = 12, at place: SourceLocation = #_sourceLocation,
    until done: () -> Bool
  ) async throws {
    let end = b.s.uptime + limit
    while !done(), b.s.uptime < end {
      b.s.tick(interactive: false)
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(done(), "snap \(b.s.snapState), phase \(b.s.phase), \(b.s.elapsed) s, \(b.s.captured.count) captured", sourceLocation: place)
  }
  /// Hands-free and listening.
  private func start(_ b: SnapBench, _ seconds: Double = 0.3) async throws {
    b.s.agentGesture(.lock)
    try await run(b) { b.s.elapsed > seconds }
    #expect(b.s.inSession && WidgetSize.shows(b.s) == .session)
  }
  private func circle(_ b: SnapBench, at x: Double = 300) throws {
    var finder = LoopFinder()
    let loop = try #require((0...40).compactMap { i -> LoopFinder.Loop? in
      let angle = Double(i) / 40 * 2.1 * .pi
      return finder.add(
        CGPoint(x: x + 70 * cos(angle), y: 300 + 45 * sin(angle)), at: Double(i) * 0.02)
    }.first)
    #expect(b.s.circled(loop, screen: CGRect(x: 0, y: 0, width: 800, height: 600), display: 1, scale: 1) != nil)
  }
  private func film(_ b: SnapBench) async throws {
    b.s.capture(.screen, video: true)
    try await run(b) { b.s.snapFilmRunning }
  }
  private func exists(_ url: URL?) -> Bool { url.map { Files.fm.fileExists(atPath: $0.path) } ?? false }
  private func temporary(_ b: SnapBench) throws -> [String] {
    try Files.fm.contentsOfDirectory(atPath: b.folder.appendingPathComponent("Temporary").path)
  }

  // MARK: Capturing

  @Test func manyThingsOneAfterAnotherInOrder() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    var targets = [String]()
    s.snapPicture = { target, _ in
      switch target {
      case .area: targets.append("area")
      case .window(let id, _): targets.append("window \(id)")
      case .screen: targets.append("screen")
      }
      try await Task.sleep(nanoseconds: 60_000_000)
      return snapImage()
    }
    try await start(b)
    // Without waiting for the one before.
    s.capture(.screen)
    s.capture(.window)
    try circle(b)
    s.capture(.area)
    #expect(s.snapState == .picking && WidgetSize.shows(s) == .picking && s.phase == .recording)
    b.picker.choose(SnapChoice(target: b.anywhere))
    #expect(s.captured.map(\.kind) == [.screen, .window, .circle, .area] && s.snapState == .off)
    #expect(s.captured.map(\.number) == [1, 2, 3, 4])
    try await run(b) { s.captured.allSatisfy { $0.url != nil } }
    #expect(targets.sorted() == ["area", "screen", "window 7"])
    // Three are snaps in the Drive already. The circle belongs to the prompt.
    #expect(s.snaps.snaps.count == 3 && s.circles == 1 && s.shownSnap == nil)
    #expect(s.phase == .recording && s.inSession)
    s.discard()
  }
  @Test func escapeGivesUpPickingAndNothingElse() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    s.capture(.area, video: true)
    #expect(s.snapState == .picking && s.pickingVideo)
    s.act(.cancel)
    #expect(s.snapState == .off && s.phase == .recording && !s.cancelling && s.captured.isEmpty)
    // The usual Screen Snap keys work inside a session too.
    s.snap()
    #expect(s.snapState == .picking)
    b.picker.choose(SnapChoice(target: b.anywhere))
    try await run(b) { s.captured.first?.url != nil }
    #expect(s.captured.map(\.kind) == [.area] && s.phase == .recording && !s.showsResult)
    // A button lies under the pointer itself, so its window still has to be pointed at.
    s.capture(.window, byButton: true)
    #expect(s.snapState == .picking)
    s.discard()
    #expect(s.snapState == .off && s.phase == .idle)
  }
  @Test func picturesDuringAVideoThatIsPartOfTheSession() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    try await film(b)
    #expect(s.captured.count == 1 && s.captured[0].video && s.captured[0].url == nil)
    // Written so that a crash leaves a video, and with the person's own sound setting.
    #expect(b.film.safely == 1 && b.film.sound == s.snapSound && s.phase == .recording)
    s.capture(.screen)
    s.capture(.window)
    s.capture(.area)
    #expect(s.snapState == .filming && s.sessionNote == "Finish the video to pick an area")
    try await run(b) { s.captured.count == 3 && s.captured[2].url != nil }
    s.snapStarted = s.uptime - 24
    // The same keys again finish it.
    s.capture(.screen, video: true)
    try await run(b) { s.captured[0].url != nil }
    #expect(s.captured[0].name == "Video, 0:24" && s.snapState == .off && b.film.stopped == 1)
    #expect(s.inSession && s.snaps.snaps.count == 3 && s.shownSnap == nil)
    #expect(s.captured.map(\.number) == [1, 2, 3])
    s.discard()
    try await b.until { !s.agentTake }
    // Throwing the words away leaves the snaps in the Drive.
    try await Task.sleep(nanoseconds: 150_000_000)
    #expect(s.snaps.snaps.count == 3 && s.snaps.snaps.allSatisfy { exists($0.url) })
  }
  @Test func whatCannotBeCapturedIsSaidAndTheSessionGoesOn() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    s.snapPicture = { _, _ in throw Issue("No") }
    s.capture(.screen)
    try await run(b) { s.captured.isEmpty }
    #expect(s.sessionNote != nil && s.phase == .recording && s.snaps.snaps.isEmpty)
    s.sessionNoteUntil = 0
    s.tick(interactive: false)
    #expect(s.sessionNote == nil)
    s.pointerWindow = { nil }
    s.capture(.window)
    #expect(s.snapState == .picking)
    b.picker.choose(nil)
    #expect(s.snapState == .off && s.inSession)
    s.discard()
    // Outside a session these keys do nothing.
    s.capture(.screen)
    #expect(s.captured.isEmpty && s.snapState == .off)
  }

  // MARK: The working space

  @Test func chosenOnesAreCopiedDraggedAndPastedInOrder() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    for number in 1...4 {
      s.capture(.screen)
      try await run(b) { s.captured.count == number && s.captured[number - 1].url != nil }
    }
    let files = s.captured.compactMap(\.url)
    #expect(s.pickedFiles == files)
    s.pick(4)
    s.pick(2)
    s.pick(3)
    s.pick(3)
    #expect(s.pickedFiles == [files[1], files[3]] && s.dragged(2) == [files[1], files[3]])
    #expect(s.dragged(1) == [files[0]])
    #expect(GripView.items(s.dragged(4), at: .zero).count == 2)
    #expect(s.copyCaptured(s.pickedFiles) && s.sessionNote == "Copied 2")
    let copied = b.board.readObjects(forClasses: [NSURL.self]) as? [URL]
    #expect(copied?.map(\.lastPathComponent) == s.pickedFiles.map(\.lastPathComponent))
    // One goes as a picture as well.
    s.copyCaptured([files[0]])
    #expect(b.board.data(forType: .png) != nil)

    let target = FakeTarget("com.anthropic.claudefordesktop", b.board)
    s.promptTarget = { target }
    s.pasteCaptured()
    try await run(b) { !s.sessionPasting }
    #expect(target.got == [files[1], files[3]].map { "file " + $0.lastPathComponent })
    #expect(s.picked.isEmpty && s.phase == .recording && s.sessionNote == "Pasted 2")
    let terminal = FakeTarget("com.apple.Terminal", b.board)
    s.promptTarget = { terminal }
    s.pick(1)
    s.pasteCaptured()
    try await run(b) { !s.sessionPasting }
    #expect(terminal.got.count == 1 && terminal.got[0].contains(files[0].lastPathComponent))
    // A code editor gets the path as words, so no file lands in the project.
    let editor = FakeTarget("com.microsoft.VSCode", b.board)
    s.promptTarget = { editor }
    s.pick(1)
    s.pick(2)
    s.pasteCaptured()
    try await run(b) { !s.sessionPasting }
    #expect(editor.got == [files[0].path + "\n" + files[1].path])
    // An app we do not know gets the picture without a file link.
    let other = FakeTarget("com.example.notes", b.board)
    s.promptTarget = { other }
    s.pick(1)
    s.pick(2)
    s.pasteCaptured()
    try await run(b) { !s.sessionPasting }
    #expect(other.got == ["nothing", "nothing"])
    // In the tour nothing goes into another app.
    s.tour = Tour(s.tourFacts, at: 0, from: nil)
    s.pasteCaptured()
    #expect(!s.sessionPasting && other.got.count == 2)
    s.tour = nil
    s.discard()
  }
  @Test func removedOnesStayOutOfThePrompt() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    s.capture(.screen)
    try circle(b)
    try circle(b, at: 600)
    try await run(b) { s.captured.count == 3 && s.captured.allSatisfy { $0.url != nil } }
    let snap = s.captured[0].url, ring = s.captured[1].url
    s.largeCapture = 1
    s.dropCaptured(1)
    s.dropCaptured(2)
    #expect(s.captured.map(\.number) == [3] && s.largeCapture == nil && s.circles == 1)
    // Both can be taken back from the Trash.
    #expect(!exists(snap) && !exists(ring) && s.snaps.snaps.isEmpty)
    #expect(try Files.fm.contentsOfDirectory(atPath: b.folder.appendingPathComponent("Bin").path).count == 2)
    #expect(await s.collectPictures().map(\.number) == [3])
    s.discard()
  }
  @Test func deleteAllOrTheChosenOnesAndUndoBringsThemBack() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    s.capture(.screen)
    try circle(b)
    try circle(b, at: 600)
    try await run(b) { s.captured.count == 3 && s.captured.allSatisfy { $0.url != nil } }
    let files = s.captured.compactMap(\.url), bin = b.folder.appendingPathComponent("Bin")
    // Nothing happens by itself, and one that is still being saved is never part of it.
    s.captured.append(Captured(number: 9, kind: .screen, start: 1))
    #expect(s.deletable.map(\.number) == [1, 2, 3] && s.deleted == nil && files.allSatisfy(exists))
    s.pick(1)
    s.pick(3)
    #expect(s.deletable.map(\.number) == [1, 3])
    s.deleteCaptured()
    #expect(s.captured.map(\.number) == [2, 9] && s.circles == 1 && s.deleted?.said == "2 moved to Trash")
    #expect(!exists(files[0]) && exists(files[1]) && !exists(files[2]))
    #expect(try Files.fm.contentsOfDirectory(atPath: bin.path).count == 2)
    s.undoDelete()
    #expect(s.captured.map(\.number) == [1, 2, 3, 9] && s.circles == 2 && s.deleted == nil)
    #expect(files.allSatisfy(exists))
    s.picked = []
    s.deleteCaptured()
    #expect(s.captured.map(\.number) == [9] && !files.contains(where: exists) && s.phase == .recording)
    // Undo is there also with nothing left to open, and there is room for it.
    s.captured = []
    let with = WidgetSize.of(s).height
    s.deleted?.until = s.uptime - 1
    s.tick(interactive: false)
    #expect(s.deleted == nil && WidgetSize.of(s).height == with - UndoPill.height - 6)
    #expect(try Files.fm.contentsOfDirectory(atPath: bin.path).count == 3)
    s.discard()
  }
  @Test func nothingIsDeletedFromUnderAPaste() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    try circle(b)
    try await run(b) { s.captured.allSatisfy { $0.url != nil } }
    s.sessionPasting = true
    s.deleteCaptured()
    #expect(s.captured.count == 1 && s.deleted == nil)
    s.sessionPasting = false
    s.discard()
  }
  @Test func thePictureOfTheStripAfterDeleting() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    for x in [150.0, 400, 650] { try circle(b, at: x) }
    try await run(b) { s.captured.count == 3 && s.captured.allSatisfy { $0.url != nil } }
    s.clickStack()
    s.sessionNote = nil
    try drawn(Indicator(s: s), WidgetSize.of(s), "strip-none-picked")
    s.pick(1)
    s.pick(2)
    try drawn(Indicator(s: s), WidgetSize.of(s), "strip-two-picked")
    s.deleteCaptured()
    try drawn(Indicator(s: s), WidgetSize.of(s), "strip-after-deleting")
    s.discard()
  }
  @Test func whatTheTrayWouldSayShowsWhileItIsClosed() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    // Highlighting is on and nothing is circled, so the pill says what to do.
    #expect(!s.showsStack && s.circlePrompt != nil)
    #expect(WidgetSize.of(s).height == 48 + SmallNote.height + 6 + KeysLine.room)
    s.note("Hello")
    #expect(WidgetSize.of(s).height == 86 + KeysLine.room && s.foldedNote == "Hello")
    s.discard()
    #expect(s.sessionNote == nil && s.captured.isEmpty)
  }

  // MARK: Every way it can end

  @Test func cancellingKeepsEverythingInDrafts() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    s.capture(.screen)
    try circle(b)
    try await film(b)
    try await run(b) { s.elapsed > 3.2 && s.captured.prefix(2).allSatisfy { $0.url != nil } }
    s.act(.cancel)
    #expect(s.cancelling && s.snapState == .filming)
    s.saveDraft()
    try await b.until { s.drafts.drafts.first?.pictures.count == 3 }
    let draft = try #require(s.drafts.drafts.first)
    #expect(draft.kind == .magic && draft.shows == "2 pictures, 1 video")
    #expect(draft.pictures.allSatisfy { exists(s.drafts.picture($0.number, draft)) })
    // The snaps stay in the Drive, and stay there when the draft goes.
    #expect(s.snaps.snaps.count == 2 && s.snapState == .off)
    s.drafts.delete(draft)
    #expect(s.snaps.snaps.allSatisfy { exists($0.url) })
    #expect(try temporary(b).isEmpty)
  }
  @Test func picturesOnTheirWayArriveInTheDraft() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    func slow() async throws -> CGImage {
      try await Task.sleep(nanoseconds: 400_000_000)
      return snapImage()
    }
    s.snapPicture = { _, _ in try await slow() }
    s.takePicture = { _ in try await slow() }
    try await start(b, 3.2)
    s.capture(.screen)
    try circle(b)
    s.act(.cancel)
    s.saveDraft()
    // The next one starts at once, with a folder of its own.
    s.agentGesture(.lock)
    try await b.until { s.drafts.drafts.first?.pictures.count == 2 }
    let draft = try #require(s.drafts.drafts.first)
    #expect(draft.pictures.allSatisfy { exists(s.drafts.picture($0.number, draft)) })
    #expect(s.captured.isEmpty && s.snaps.snaps.count == 1)
    s.discard()
  }
  /// Home has buttons for the video too. The session must never wait for one that will not come.
  @Test func cancellingOnlyTheVideoLeavesTheSessionRunning() async throws {
    for draft in [false, true] {
      let b = try bench(), s = b.s
      defer { b.end() }
      try await start(b)
      s.capture(.screen)
      try await film(b)
      if draft {
        s.snapStarted = s.uptime - 9
        s.cancelSnap()
        #expect(s.snapAsks)
        s.saveDraft()
      } else {
        // A video this young is dropped at once. A slow Mac could have aged it past that.
        s.snapStarted = s.uptime
        s.cancelSnap()
      }
      try await run(b) { s.snapState == .off && s.captured.count == 1 }
      #expect(s.sessionFilm == nil && s.inSession && s.sessionNote == nil)
      #expect(s.drafts.drafts.map(\.kind) == (draft ? [.video] : []))
      // It ends as usual, with what is left.
      #expect(await s.collectPictures().map(\.number) == [1])
      try await run(b) { s.elapsed > 3.2 }
      await s.shutdown()
      #expect(s.drafts.drafts.first { $0.kind == .magic }?.pictures.map(\.number) == [1])
    }
  }
  @Test func aNewTakeStartsOnceTheVideoIsSaved() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b, 3.2)
    try await film(b)
    s.act(.cancel)
    s.act(.toggle)
    #expect(s.snapState == .saving && s.phase == .idle)
    try await run(b) { s.phase == .recording }
    #expect(!s.agentTake && s.snaps.snaps.count == 1 && s.snapState == .off)
    try await b.until { s.drafts.drafts.first?.pictures.count == 1 }
    s.discard()
  }
  @Test func quittingInTheMiddleOfAVideoKeepsEverything() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    s.capture(.window)
    try await film(b)
    try await run(b) { s.elapsed > 3.2 && s.captured[0].url != nil }
    await s.shutdown()
    let draft = try #require(s.drafts.drafts.first)
    #expect(s.drafts.drafts.count == 1 && draft.kind == .magic && draft.reason == .leftOpen)
    #expect(draft.pictures.map(\.number) == [1, 2])
    #expect(b.film.stopped == 1)
    #expect(s.snaps.snaps.count == 2 && s.snaps.snaps.allSatisfy { exists($0.url) })
    #expect(try temporary(b).isEmpty)
  }
  /// What a crash leaves is copied while the session runs, and another launch finds it.
  @Test func aCrashKeepsEverything() async throws {
    let b = try bench(), s = b.s
    defer { b.end() }
    try await start(b)
    s.capture(.screen)
    try circle(b)
    try await run(b) { s.captured.count == 2 && s.captured.allSatisfy { $0.url != nil } }
    try await film(b)
    let video = try #require(s.snapFile)
    try await run(b) { s.elapsed > 4 }
    let next = SnapBench()
    defer { next.end() }
    let place = next.folder.appendingPathComponent("Temporary")
    try Files.dir(next.folder)
    try Files.fm.copyItem(at: b.folder.appendingPathComponent("Temporary"), to: place)
    try Data("video".utf8).write(to: video)
    #expect(try Files.fm.contentsOfDirectory(atPath: place.path).count == 2)
    try Data("{}".utf8).write(to: place.appendingPathComponent("alone.json"))
    next.s.shelfFolder.root = b.s.shelfFolder.root
    next.s.rescueLeftovers()
    let draft = try #require(next.s.drafts.drafts.first)
    #expect(draft.kind == .magic && draft.reason == .leftOpen && draft.seconds > 3)
    #expect(draft.pictures.map(\.number) == [1, 2, 3] && draft.shows == "2 pictures, 1 video")
    #expect(draft.pictures.allSatisfy { exists(next.s.drafts.picture($0.number, draft)) })
    #expect(try Files.fm.contentsOfDirectory(atPath: place.path).isEmpty)
    s.discard()
    try await b.until { s.snapState == .off }
  }
  /// The video of a session can be opened although nobody finished it.
  @Test func anUnfinishedVideoCanBeOpened() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("OpenCapture-film-" + UUID().uuidString)
    try Files.dir(folder)
    defer { try? Files.fm.removeItem(at: folder) }
    let url = folder.appendingPathComponent("open.mp4"), copy = folder.appendingPathComponent("crashed.mp4")
    let queue = DispatchQueue(label: "session.film")
    let movie = try FaceMovie(
      url: url, width: 320, height: 180, sound: false, feed: FaceFeed(), queue: queue)
    movie.followsScreen = true
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(
      nil, 320, 180, kCVPixelFormatType_32BGRA,
      [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &buffer)
    let picture = try #require(buffer)
    let start = Date()
    while Date().timeIntervalSince(start) < 5 {
      queue.sync { movie.picture(picture) }
      try await Task.sleep(nanoseconds: 33_000_000)
    }
    try Files.fm.copyItem(at: url, to: copy)
    let length = try await AVURLAsset(url: copy).load(.duration).seconds
    print("UNFINISHED", length)
    #expect(length >= 1.9)
    let maker = AVAssetImageGenerator(asset: AVURLAsset(url: copy))
    #expect(try await maker.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image.width == 320)
    let error: Error? = await withCheckedContinuation { next in
      queue.async { movie.finish { next.resume(returning: $0) } }
    }
    #expect(error == nil, "\(String(describing: error))")
  }

  // MARK: Keys

  @Test func theKeysAreOnlyOursDuringASession() async throws {
    let keys = Keys()
    var log = [String](), on = false
    keys.agentKey = .init(3)
    keys.snapKey = SnapShortcut.standard
    keys.sessionOn = { on }
    keys.phase = { on ? .recording : .idle }
    keys.agentTake = { on }
    keys.onSession = { log.append($0.rawValue + ($1 ? " video" : "")) }
    keys.onSnap = { log.append("snap") }
    func press(_ mods: Int, _ key: Int) -> Bool {
      let taken = keys.route(.down(key, mods, false))
      #expect(keys.route(.up(key)) == taken)
      return taken
    }
    #expect(SessionShortcut.all.map(\.label) == ["⌃⇧A", "⌃⇧⌘A", "⌃⇧W", "⌃⇧⌘W", "⌃⇧S", "⌃⇧⌘S"])
    #expect(!press(5, 0) && !press(13, 1))
    on = true
    #expect(press(5, 0) && press(5, 13) && press(5, 1) && press(13, 1))
    #expect(press(SnapShortcut.standard.mods, SnapShortcut.standard.key!))
    // Other keys go to the app in front, as ever.
    #expect(!press(4, 0) && !press(8, 13))
    // Held down it is one picture.
    #expect(keys.route(.down(1, 5, false)) && keys.route(.down(1, 5, true)) && keys.route(.up(1)))
    try await Task.sleep(nanoseconds: 60_000_000)
    #expect(log == ["area", "window", "screen", "screen video", "snap", "screen"])
    // A shortcut the person chose keeps its meaning.
    log = []
    keys.bindings[.recall] = .init(5, 0)
    _ = press(5, 0)
    try await Task.sleep(nanoseconds: 60_000_000)
    #expect(log.isEmpty)
  }
}
