import AVKit
import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// What was captured stays, can be found, and goes only when the person says so.
@MainActor struct DriveTests {
  private func entry(_ text: String, app: String = "", ago: Double = 0) -> Entry {
    var e = Entry(
      raw: text, clean: text, model: "", mode: .light, profile: .standard, application: app,
      seconds: 4, asrSeconds: 0, cleanSeconds: 0, dictionary: [], instruction: "")
    e.date = Date(timeIntervalSinceNow: -ago)
    return e
  }
  private func shot(_ number: Int, in folder: URL, _ width: Int = 60, _ height: Int = 40) throws -> Shot {
    let url = folder.appendingPathComponent("\(number).png")
    try ScreenPicture.save(snapImage(width, height), to: url)
    return Shot(number: number, url: url, start: Double(number), end: Double(number) + 1)
  }
  /// One Magic Capture with a picture, as it arrives after a recording.
  @discardableResult private func capture(_ b: SnapBench, _ words: String, take: UUID? = nil) throws -> Shelf {
    let folder = try b.s.shelfFolder.make()
    b.s.takeFolder = folder
    b.s.putOnShelf(words, words: [], shots: [try shot(1, in: folder)], take: take)
    b.s.endAgentTake(keepingPictures: true)
    return try #require(b.s.shelf)
  }
  private func exists(_ url: URL?) -> Bool { url.map { Files.fm.fileExists(atPath: $0.path) } ?? false }

  @Test func aTallOrWidePictureIsShownWhole() {
    let card = CGSize(width: 240, height: 140)
    for (w, h) in [(1600.0, 1000.0), (1920, 1080), (640, 400), (1024, 768)] {
      #expect(DriveImage.fills(CGSize(width: w, height: h), card))
    }
    for (w, h) in [(600.0, 1400.0), (1000, 1000), (2400, 300)] {
      #expect(!DriveImage.fills(CGSize(width: w, height: h), card))
    }
  }
  @Test func aMagicCaptureIsKeptForGood() throws {
    let b = SnapBench()
    defer { b.end() }
    #expect(b.s.shelfFolder.root.path.hasPrefix(b.folder.path))
    let live = try capture(b, "Make this red")
    b.s.editShelf("Make this green")
    // A day later nothing is swept, and another launch finds words and picture.
    b.s.shelfFolder.removeOld(now: Date(timeIntervalSinceNow: 40 * 24 * 3600))
    let again = PromptStore(folder: b.s.shelfFolder).prompts
    #expect(again.count == 1 && again[0].id == live.id && again[0].words == "Make this green")
    #expect(again[0].shots.map(\.number) == [1] && again[0].shots[0].start == 1)
    #expect(exists(again[0].shots[0].url) && again[0].shots[0].thumbnail.size.width == 60)
    let mode = try Files.fm.attributesOfItem(
      atPath: again[0].folder!.appendingPathComponent(ShelfFolder.record).path)[.posixPermissions] as? Int
    #expect(mode == 0o600)

    // One without pictures is kept as well, and an empty one is not.
    b.s.putOnShelf("Only words", words: [], shots: [])
    #expect(b.s.prompts.prompts.map(\.words) == ["Only words", "Make this green"])
    b.s.putOnShelf("", words: [], shots: [], unheard: "")
    #expect(b.s.prompts.prompts.count == 2)
  }
  @Test func clearingThrowsAwayOnlyWhatWasNeverUsed() throws {
    let b = SnapBench()
    defer { b.end() }
    let first = try capture(b, "First")
    b.s.clearShelf()
    #expect(b.s.prompts.prompts.isEmpty && !exists(first.folder))
    let second = try capture(b, "Second")
    #expect(b.s.copyShelf())
    b.s.clearShelf()
    #expect(b.s.prompts.prompts.map(\.id) == [second.id] && exists(second.folder))
  }
  @Test func anOldPromptComesBackAndTheWaitingOneIsNotLost() throws {
    let b = SnapBench()
    defer { b.end() }
    let old = try capture(b, "Old")
    try capture(b, "Middle")
    let new = try capture(b, "New")
    let kept = try #require(b.s.prompts.prompts.first { $0.id == old.id })
    b.s.bringBack(kept)
    #expect(b.s.shelf?.id == old.id && b.s.showsShelf && b.s.pastedShelf?.id == new.id)
    // Clearing what came from the Drive leaves it there, and editing it changes it there.
    b.s.editShelf("Old and better")
    b.s.clearShelf()
    #expect(b.s.prompts.prompts.count == 3 && exists(old.folder))
    #expect(b.s.prompts.prompts.first { $0.id == old.id }?.words == "Old and better")
    #expect(b.s.copyPrompt(try #require(b.s.prompts.prompts.first { $0.id == old.id })))
    #expect(b.board.string(forType: .string)?.contains("/1.png") == true)
  }
  @Test func aDescribedSnapIsKeptWithoutTakingTheSnap() async throws {
    let b = SnapBench()
    defer { b.end() }
    let snap = try await b.snapPicture()
    b.s.addWords()
    b.s.addition = "What is this"
    b.s.submitWords()
    let kept = try #require(PromptStore(folder: b.s.shelfFolder).prompts.first)
    #expect(kept.words == "What is this")
    #expect(kept.shots.map { $0.url.standardizedFileURL.path } == [snap.url.standardizedFileURL.path])
    try await b.until { !b.s.pasting }
    b.s.remove(.prompt(kept.id))
    #expect(b.s.prompts.prompts.isEmpty && !exists(kept.folder) && exists(snap.url))
  }
  @Test func deletingTakesTheWordsAndThePictures() throws {
    let b = SnapBench()
    defer { b.end() }
    try Files.dir(b.folder.appendingPathComponent("Recordings"))
    func said(_ words: String) throws -> (Entry, Shelf) {
      var e = entry(words)
      e.audioFile = e.id.uuidString + ".wav"
      try Data([1]).write(to: #require(b.s.recordingURL(e.audioFile!)))
      b.s.library.entries.insert(e, at: 0)
      return (e, try capture(b, words, take: e.id))
    }
    let (one, first) = try said("One"), (two, second) = try said("Two")
    // From the Drive.
    b.s.remove(.prompt(second.id))
    #expect(b.s.library.entries.map(\.id) == [one.id] && !exists(second.folder) && b.s.shelf == nil)
    #expect(!exists(b.s.recordingURL(two.audioFile!)))
    // From History.
    b.s.remove(.entry(one.id))
    #expect(b.s.library.entries.isEmpty && b.s.prompts.prompts.isEmpty && !exists(first.folder))
    _ = try said("Three")
    b.s.remove(.allEntries)
    #expect(b.s.prompts.prompts.isEmpty && b.s.library.entries.isEmpty)
  }
  @Test func itCanBeTurnedOff() throws {
    let b = SnapBench()
    defer { b.end() }
    let old = try capture(b, "Kept before")
    b.s.library.preferences.forgetsPrompts = true
    let new = try capture(b, "Not kept")
    #expect(b.s.prompts.prompts.map(\.id) == [old.id])
    b.s.shelfFolder.removeOld(now: Date(timeIntervalSinceNow: 25 * 3600))
    #expect(exists(old.folder) && !exists(new.folder))
    // Practice during setup is not worth keeping either.
    b.s.library.preferences.forgetsPrompts = nil
    b.s.setup = .allCases.first
    try capture(b, "Practice")
    #expect(b.s.prompts.prompts.map(\.id) == [old.id])
  }
  @Test func everythingIsInOneListOnce() throws {
    let b = SnapBench()
    defer { b.end() }
    var said = entry("Make this red", app: "Claude", ago: 30)
    said.id = UUID()
    let old = entry("Invoice for the red house", app: "Mail", ago: 3 * 24 * 3600)
    b.s.library.entries = [said, old]
    let prompt = try capture(b, "Make this red", take: said.id)
    b.s.shelf = nil
    let snap = try b.s.snaps.add(snapImage())
    let list = CaptureList.make(
      entries: b.s.library.entries, snaps: b.s.snaps.snaps, held: nil, last: nil,
      kept: b.s.prompts.prompts, limit: .max)
    #expect(Set(list.map(\.id)) == [prompt.id.uuidString, old.id.uuidString, snap.id])
    func found(_ search: String) -> [String] { list.filter { DriveList.fits($0, search) }.map(\.id) }
    #expect(found("").count == 3 && found("red").count == 2)
    #expect(found("house RED mail") == [old.id.uuidString])
    #expect(found("magic capture") == [prompt.id.uuidString] && found("picture") == [snap.id])
    let day = old.date.formatted(.dateTime.weekday(.wide).locale(.current))
    #expect(found("invoice \(day)") == [old.id.uuidString] && found("nonsense").isEmpty)
    let days = DriveList.days(list)
    #expect(days.count == 2 && days[0].title == "Today" && days[1].items.map(\.id) == [old.id.uuidString])
    // More than the menu bar shows.
    let many = (0..<300).map { entry("\($0)", ago: Double($0)) }
    #expect(CaptureList.make(entries: many, snaps: [], held: nil, last: nil, limit: .max).count == 300)
    #expect(CaptureList.make(entries: many, snaps: [], held: nil, last: nil).count == CaptureList.limit)
  }
  @Test func itSaysHowMuchRoomEachKindTakes() throws {
    let b = SnapBench()
    defer { b.end() }
    try Files.dir(b.folder.appendingPathComponent("Recordings"))
    try Data(count: 5000).write(to: b.folder.appendingPathComponent("Recordings/a.wav"))
    let picture = try b.s.snaps.add(snapImage())
    let video = try b.s.snaps.newFile(.video)
    try Data(count: 7000).write(to: video)
    _ = try b.s.snaps.added(video)
    try capture(b, "Hello")
    let usage = DriveUsage.measure(root: b.folder, prompts: b.s.shelfFolder.root, snaps: b.s.snaps.snaps)
    #expect(usage.words == 5000 && usage.videos == 7000 && usage.prompts > 100)
    #expect(usage.pictures == (try picture.url.resourceValues(forKeys: [.fileSizeKey]).fileSize))
    let all = StorageUsage.measure(
      root: b.folder, resources: b.folder, prompts: b.s.shelfFolder.root, snaps: b.s.snaps.snaps.map(\.url))
    #expect(all.prompts == usage.prompts && all.snaps == usage.pictures + usage.videos)
    #expect(usage.line == DriveUsage.size(usage.total) + ", all on this Mac")
    #expect(usage.kinds.split(separator: "\n").count == 4 && DriveUsage().line == "All on this Mac")
  }
  @Test func cardsSayWhatWhereAndWhen() {
    let said = entry("Hello", app: "Mail"), time = said.date.formatted(date: .omitted, time: .shortened)
    #expect(DriveList.caption(.words(said)) == "Words in Mail, \(time)")
    #expect(DriveList.caption(.words(entry("Hello"))).hasPrefix("Words, "))
    // The count is in the caption, so it covers nothing of the picture.
    func shelf(_ files: [String]) -> Capture {
      .prompt(Shelf(text: "Look", shots: files.enumerated().map {
        Shot(number: $0 + 1, url: URL(fileURLWithPath: "/tmp/" + $1), start: 0, end: 1)
      }), held: false)
    }
    #expect(DriveList.caption(shelf(["1.png"])).hasPrefix("Magic Capture, ") && !DriveList.caption(shelf(["1.png"])).contains("picture"))
    #expect(DriveList.caption(shelf(["1.png", "2.png"])).hasPrefix("Magic Capture, 2 pictures, "))
    #expect(DriveList.caption(shelf(["1.png", "2.mp4"])).hasPrefix("Magic Capture, 2 captures, "))
    #expect(DriveList.when(said.date) == "today at \(time)")
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 12))!
    let day = { (count: Double) in DriveList.when(now.addingTimeInterval(-count * 24 * 3600), now: now) }
    #expect(day(1).hasPrefix("yesterday at ") && !day(20).contains("2026") && day(400).contains("2025"))
  }
  @Test func aVideoSaysHowLongItIs() async throws {
    let b = SnapBench()
    defer { b.end() }
    try Files.dir(b.folder)
    let url = b.folder.appendingPathComponent("two seconds.mp4")
    try await film(url, seconds: 2)
    #expect(VideoLength.ready(url) == nil)
    let length = try #require(await VideoLength.load(url))
    #expect(abs(length - 2) < 0.2 && VideoLength.ready(url) == length)
    try Data("not a video".utf8).write(to: b.folder.appendingPathComponent("broken.mp4"))
    #expect(await VideoLength.load(b.folder.appendingPathComponent("broken.mp4")) == nil)
  }
  private func film(_ url: URL, seconds: Int) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 480, AVVideoHeightKey: 300])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
    writer.add(input)
    #expect(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<seconds * 5 {
      var buffer: CVPixelBuffer?
      CVPixelBufferCreate(nil, 480, 300, kCVPixelFormatType_32BGRA, nil, &buffer)
      let made = try #require(buffer)
      CVPixelBufferLockBaseAddress(made, [])
      memset(CVPixelBufferGetBaseAddress(made)!, 90, CVPixelBufferGetDataSize(made))
      CVPixelBufferUnlockBaseAddress(made, [])
      while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
      adaptor.append(made, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 5))
    }
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(seconds), timescale: 1))
    await writer.finishWriting()
    #expect(writer.status == .completed)
  }
  /// A month of heavy use has to stay quick, because the list is made again on every key.
  @Test func aLargeDriveIsStillQuick() {
    let words = String(repeating: "Remind me to check the slow day on the chart. ", count: 12)
    let many = (0..<5000).map { entry(words, app: "Mail", ago: Double($0) * 600) }
    let clock = ContinuousClock()
    let took = clock.measure {
      let list = CaptureList.make(entries: many, snaps: [], held: nil, last: nil, limit: .max)
      #expect(DriveList.days(list.filter { DriveList.fits($0, "chart") }).count > 30)
    }
    #expect(took < .milliseconds(1500), "\(took)")
  }

  @Test func everyKindOpensLarge() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.library.entries = [entry("Hello")]
    let prompt = try capture(b, "Look at this")
    _ = try b.s.snaps.add(snapImage())
    let video = try b.s.snaps.newFile(.video)
    try Data("not a video".utf8).write(to: video)
    _ = try b.s.snaps.added(video)
    let host = NSHostingView(rootView: DrivePage(s: b.s, edit: { _ in }))
    host.frame = NSRect(x: 0, y: 0, width: 600, height: 500)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    func players(_ view: NSView) -> Int {
      (view is AVPlayerView ? 1 : 0) + view.subviews.reduce(0) { $0 + players($1) }
    }
    for item in b.s.snaps.snaps.map(\.id) + [prompt.id.uuidString, b.s.library.entries[0].id.uuidString] {
      b.s.driveItem = item
      try await Task.sleep(nanoseconds: 120_000_000)
      host.layoutSubtreeIfNeeded()
      #expect(players(host) == (item.hasSuffix("mp4") ? 1 : 0), "\(item)")
    }
    // What is open can be deleted, and the list is there again.
    b.s.driveItem = prompt.id.uuidString
    b.s.remove(.prompt(prompt.id))
    try await Task.sleep(nanoseconds: 120_000_000)
    host.layoutSubtreeIfNeeded()
    window.close()
  }

  // MARK: Pictures

  /// The Drive, History and Setup with a day of work in them, in both looks and in the smallest window.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func pictures() async throws {
    let b = SnapBench(), s = b.s, small = NSSize(width: 790, height: 545)
    defer { b.end() }
    try WindowScene.fill(s)
    for (index, seconds) in [2, 3].enumerated() {
      let url = try s.snaps.newFile(.video, now: WindowScene.at(11, 47, day: index))
      try await film(url, seconds: seconds)
      try Files.fm.setAttributes([.creationDate: WindowScene.at(11, 47, day: index)], ofItemAtPath: url.path)
      _ = try s.snaps.added(url)
    }
    s.snaps.pin(try #require(s.snaps.snaps.first { $0.kind == .picture }), true)
    try Files.dir(b.folder.appendingPathComponent("Recordings"))
    let sound = s.library.entries[0].id.uuidString + ".wav"
    try Data(count: 5000).write(to: b.folder.appendingPathComponent("Recordings/" + sound))
    s.library.entries[0].audioFile = sound
    s.library.entries[0].raw = "can you um send me the numbers for thursday i want to look at them uh before the call"
    s.names.read(s.snaps.snaps.map(Capture.snap))
    await s.names.worker?.value
    func save(_ name: String, _ size: NSSize = NSSize(width: 1180, height: 784)) async throws {
      try await WindowScene.save(StudioView(s: s), name, size)
    }
    s.page = .drive
    try await save("50-drive")
    try await save("51-drive-small", small)
    s.library.preferences.appearance = .light
    try await save("50-drive-light")
    s.library.preferences.appearance = nil
    let cards = HStack(alignment: .top, spacing: 16) {
      ForEach([Capture.snap(s.snaps.snaps[0]), .words(s.library.entries[0])]) {
        DriveCard(s: s, names: s.names, item: $0, edit: { _ in }, remove: { _ in }, rename: { _ in }, hovering: true)
      }
    }
    try await WindowScene.save(
      cards.padding(20).background(paper).foregroundStyle(ink).font(.words).environment(\.colorScheme, .dark),
      "50-drive-hover", NSSize(width: 540, height: 240))
    s.driveItem = s.prompts.prompts[0].id.uuidString
    try await save("52-drive-prompt")
    s.driveItem = s.snaps.snaps.first { $0.kind == .picture }?.id
    try await save("53-drive-picture")
    try await save("53-drive-picture-small", small)
    let video = try #require(s.snaps.snaps.first { $0.kind == .video })
    let said = "This button should be on the left. The one beside it, which nobody has pressed since the start of the year, can go to the menu, because it takes the room that the names of the people need when the window is small. The list below it can go. What I want here is one line for each person, with the day they started. The rest stays as it is. Then the color. It should be calm. Not grey. That is all for this page."
    try FilmNote.write(PointerLog().notes(from: 0), speech: true, video.url)
    let file = open(video.url.path, O_RDONLY)
    let words = said.split(separator: " ").enumerated().map { SpokenWord(String($1), Double($0) * 0.4, Double($0) * 0.4 + 0.3) }
    try FilmNote.write(FilmSpeech(words), file)
    close(file)
    s.driveItem = video.id
    try await save("53-drive-video")
    try await save("53-drive-video-small", small)
    s.driveItem = s.library.entries[0].id.uuidString
    try await save("54-drive-words")
    s.driveItem = nil
    s.page = .history
    try await save("60-history")
    try await save("61-history-small", small)
    let first = s.library.entries[0].id
    s.library.preferences.appearance = .light
    try await save("60-history-light")
    s.library.preferences.appearance = nil
    try await WindowScene.save(
      History(s: s, selected: .constant(first), writing: [first: "Can you send me the numbers for Friday?"])
        .background(paper).foregroundStyle(ink).font(.words).environment(\.colorScheme, .dark),
      "62-history-correct", NSSize(width: 1120, height: 736))
    s.page = .drafts
    try await save("63-drafts-small", small)
    s.page = .features
    s.openFeature = "history"
    try await save("64-features")
    (s.mic, s.screen) = (true, false)
    (s.access, s.keysReady) = (false, false)
    for step in SetupStep.allCases {
      s.setup = step
      try await save("70-setup-" + step.rawValue, small)
    }
    (s.screen, s.access, s.keysReady) = (true, true, true)
    s.practiceText = "This is how it sounds when I talk instead of typing."
    s.heldModifiers = 3
    for step in SetupStep.allCases {
      s.setup = step
      try await save("71-setup-" + step.rawValue, NSSize(width: 930, height: 720))
    }
    s.library.preferences.appearance = .light
    try await save("72-setup-light", NSSize(width: 930, height: 720))
    s.setup = nil
    let tray = TrayView(s: s, usage: UsageMonitor(), showsDrafts: true, scrolls: false, close: { _ in })
    try await WindowScene.save(tray, "55-tray-drafts", NSSize(width: 340, height: 720))
  }
}
