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

  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENSPEECH_VIEW_CAPTURES"] != nil))
  func pictures() async throws {
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OPENSPEECH_VIEW_CAPTURES"]!)
    try Files.fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let b = SnapBench(), s = b.s
    defer { b.end() }
    s.library.entries = [
      entry("Can you send me the numbers for Thursday? I want to look at them before the call.", app: "Mail", ago: 200),
      entry("Let’s move the call to three.", app: "Messages", ago: 4000),
      entry("Remind me to check why Tuesday was so slow, and whether the new prices had anything to do with it.", app: "Notes", ago: 26 * 3600),
    ]
    for (index, size) in [(400, 260), (300, 300), (640, 200)].enumerated() {
      let url = try s.snaps.newFile(.picture, now: Date(timeIntervalSinceNow: Double(-index * 90)))
      try ScreenPicture.save(snapImage(size.0, size.1), to: url)
      _ = try s.snaps.added(url)
    }
    s.snaps.pin(s.snaps.snaps[0], true)
    let place = try s.shelfFolder.make()
    s.takeFolder = place
    s.putOnShelf(
      "Why is this bar so much lower than the others?", words: [],
      shots: [try shot(1, in: place, 420, 240), try shot(2, in: place, 420, 240)])
    s.endAgentTake(keepingPictures: true)
    let prompt = try #require(s.shelf)
    s.shelf = nil
    // Text to name a picture from, and a name the person chose.
    let titled = try s.snaps.newFile(.picture)
    try ScreenPicture.save(titledPage("Quarterly revenue"), to: titled)
    _ = try s.snaps.added(titled)
    s.rename(.words(s.library.entries[1]), to: "The three o’clock call")
    s.names.read(s.snaps.snaps.map(Capture.snap))
    await s.names.worker?.value
    s.page = .drive
    func save(
      _ name: String, _ size: NSSize = NSSize(width: 930, height: 720), view: AnyView? = nil
    ) async throws {
      let host = NSHostingView(rootView: view ?? AnyView(StudioView(s: s)))
      host.frame = NSRect(origin: .zero, size: size)
      let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.appearance = NSAppearance(named: .aqua)
      window.contentView = host
      try await Task.sleep(nanoseconds: 500_000_000)
      host.layoutSubtreeIfNeeded()
      let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: image)
      try #require(image.representation(using: .png, properties: [:]))
        .write(to: folder.appendingPathComponent(name + ".png"))
      window.close()
    }
    try await save("50-drive")
    try await save("51-drive-small", NSSize(width: 790, height: 545))
    s.driveItem = prompt.id.uuidString
    try await save("52-drive-prompt")
    s.driveItem = s.snaps.snaps[0].id
    try await save("53-drive-picture")
    s.driveItem = s.library.entries[0].id.uuidString
    try await save("54-drive-words")
    s.driveItem = nil
    let tray = TrayView(s: s, usage: UsageMonitor(), scrolls: false, close: { _ in })
    try await save("55-tray", NSSize(width: 340, height: 720), view: AnyView(tray))
  }
}
