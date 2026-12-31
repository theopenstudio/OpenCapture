import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

@MainActor struct TrayTests {
  @Test func theHousingLiesBetweenTheTwoFreeAreas() throws {
    // A display left of and below the first one.
    let screen = NSRect(x: -1512, y: -300, width: 1512, height: 982)
    let side = NSRect(x: 0, y: 950, width: 656, height: 32)
    let housing = try #require(CameraPlace.housing(screen: screen, top: 32, left: side, right: side))
    #expect(housing == NSRect(x: -856, y: 650, width: 200, height: 32))
    #expect(CameraPlace.closed(screen: screen, housing: housing, count: 0) == housing)
    let open = CameraPlace.open(screen: screen, housing: housing, height: 180)
    #expect(open == NSRect(x: -966, y: 502, width: 420, height: 180))
    #expect(open.midX == housing.midX && open.maxY == screen.maxY)
    #expect(CameraPlace.housing(screen: screen, top: 0, left: side, right: side) == nil)
    #expect(CameraPlace.housing(screen: screen, top: 32, left: nil, right: side) == nil)
  }
  @Test func otherDisplaysGetASmallPillAtTheTopCentre() {
    let screen = NSRect(x: -1920, y: 200, width: 1920, height: 1080)
    let tab = CameraPlace.closed(screen: screen, housing: nil, count: 3)
    #expect(tab == NSRect(x: -989, y: 1258, width: 58, height: 22))
    let open = CameraPlace.open(screen: screen, housing: nil, height: 100)
    #expect(open == NSRect(x: -1170, y: 1180, width: 420, height: 100))
  }
  @Test func theShelfShowsOnlyWhenItHasAPurpose() {
    #expect(CameraPlace.shows(enabled: true, snapping: false, housing: true, snaps: false))
    #expect(CameraPlace.shows(enabled: true, snapping: false, housing: false, snaps: true))
    #expect(!CameraPlace.shows(enabled: true, snapping: false, housing: false, snaps: false))
    #expect(!CameraPlace.shows(enabled: false, snapping: false, housing: true, snaps: true))
    #expect(!CameraPlace.shows(enabled: true, snapping: true, housing: true, snaps: true))
  }
  private let open = NSRect(x: 100, y: 100, width: 420, height: 180)
  private let within = NSPoint(x: 300, y: 200), below = NSPoint(x: 300, y: 60)

  @Test func theShelfClosesOnTheFirstLookAfterThePointerLeft() {
    var leave = ShelfLeave()
    leave.grows(to: open, pointer: within)
    #expect(leave.look(pointer: within, pressed: false, now: 1) == .stay)
    #expect(leave.look(pointer: below, pressed: false, now: 1) == .close)
  }
  @Test func aFewPointsAroundTheShelfStillCount() {
    var leave = ShelfLeave()
    leave.grows(to: open, pointer: within)
    #expect(leave.look(pointer: NSPoint(x: 97, y: 281), pressed: false, now: 1) == .stay)
    #expect(leave.look(pointer: NSPoint(x: 95, y: 200), pressed: false, now: 1) == .close)
  }
  @Test func theShelfDoesNotCloseWhileItIsStillASliver() {
    var leave = ShelfLeave()
    #expect(leave.look(pointer: below, pressed: false, now: 1) == .stay)
    leave.grows(to: open, pointer: within)
    #expect(leave.look(pointer: within, pressed: false, now: 2) == .stay)
  }
  @Test func aDragTakesTheShelfOutOfSightAtOnceAndClosesItAfterTheDrop() {
    var leave = ShelfLeave()
    leave.grows(to: open, pointer: within)
    #expect(leave.look(pointer: within, pressed: true, now: 1) == .stay)
    #expect(leave.look(pointer: below, pressed: true, now: 1.1) == .hide)
    // Dragging back over where it was does not bring it back, and the button held keeps it.
    #expect(leave.look(pointer: within, pressed: true, now: 9) == .stay)
    #expect(leave.look(pointer: below, pressed: false, now: 10) == .stay)
    #expect(leave.look(pointer: below, pressed: false, now: 10.4) == .stay)
    #expect(leave.look(pointer: below, pressed: false, now: 10.5) == .close)
  }
  @Test func aShelfThatShrinksFromUnderThePointerStays() {
    var leave = ShelfLeave()
    let low = NSPoint(x: 300, y: 120)
    leave.grows(to: open, pointer: within)
    #expect(leave.look(pointer: low, pressed: false, now: 1) == .stay)
    // Its last picture was tossed.
    leave.grows(to: NSRect(x: 100, y: 190, width: 420, height: 90), pointer: low)
    #expect(leave.look(pointer: low, pressed: false, now: 2) == .stay)
    #expect(leave.look(pointer: below, pressed: false, now: 3) == .close)
  }
  @Test func aShelfOpenedWithoutThePointerWaitsForItOrForAClick() {
    var leave = ShelfLeave(visited: false)
    leave.grows(to: open, pointer: below)
    #expect(leave.look(pointer: below, pressed: false, now: 1) == .stay)
    #expect(leave.look(pointer: below, pressed: false, now: 60) == .stay)
    var clicked = leave
    #expect(clicked.look(pointer: below, pressed: true, now: 61) == .close)
    #expect(leave.look(pointer: within, pressed: false, now: 61) == .stay)
    #expect(leave.look(pointer: below, pressed: false, now: 62) == .close)
  }
  @Test func voiceOverCanOpenTheShelfWithThePointerElsewhere() async throws {
    let b = SnapBench()
    defer { b.end() }
    _ = try b.s.snaps.add(snapImage())
    let screen = NSRect(x: -5000, y: -5000, width: 1000, height: 700)
    let shelf = ScreenShelf(
      studio: b.s, screen: screen, housing: nil,
      pointer: { NSPoint(x: screen.midX, y: screen.minY) }, pressed: { false }, show: { _ in })
    defer { shelf.remove() }
    shelf.update()
    shelf.open()
    try await b.until { shelf.place != nil }
    shelf.check()
    #expect(shelf.isOpen)
  }
  /// The shelf of a display, with a pointer the test moves. Its panel is never put on screen.
  @Test func aShelfDraggedOutOfCanBeOpenedAgain() async throws {
    let b = SnapBench()
    defer { b.end() }
    _ = try b.s.snaps.add(snapImage())
    let screen = NSRect(x: -5000, y: -5000, width: 1000, height: 700)
    let inside = NSPoint(x: screen.midX, y: screen.maxY - 3)
    let outside = NSPoint(x: screen.midX, y: screen.minY)
    var pointer = inside, pressed = false
    let shelf = ScreenShelf(
      studio: b.s, screen: screen, housing: nil, pointer: { pointer }, pressed: { pressed },
      show: { _ in })
    defer { shelf.remove() }
    for _ in 1...2 {
      shelf.open()
      #expect(shelf.isOpen && shelf.panel.alphaValue == 1 && !shelf.panel.ignoresMouseEvents)
      // Until it has said how tall it is, leaving does nothing.
      pointer = outside
      shelf.check()
      #expect(shelf.isOpen)
      pointer = inside
      try await b.until { shelf.place != nil }
      (pointer, pressed) = (outside, true)
      shelf.check()
      // Still open, so the view the drag came from is still there.
      #expect(shelf.isOpen && shelf.panel.alphaValue == 0 && shelf.panel.ignoresMouseEvents)
      pressed = false
      let now = ProcessInfo.processInfo.systemUptime
      shelf.check(now: now + 1)
      shelf.check(now: now + 2)
      #expect(!shelf.isOpen && shelf.panel.alphaValue == 1 && !shelf.panel.ignoresMouseEvents)
    }
    // And without a button it is gone on the first look.
    pointer = inside
    shelf.open()
    try await b.until { shelf.place != nil }
    pointer = outside
    shelf.check()
    #expect(!shelf.isOpen)
    // It was still dropping. The drop must not go on and stretch the closed tab.
    try await Task.sleep(nanoseconds: 400_000_000)
    #expect(shelf.panel.frame == CameraPlace.closed(screen: screen, housing: nil, count: 1))
  }

  private func snap(_ name: String, ago: Double = 0, pinned: Bool = false, now: Date) -> Snap {
    Snap(
      url: URL(fileURLWithPath: "/tmp/\(name).png"), kind: .picture,
      made: now.addingTimeInterval(-ago), pinned: pinned)
  }
  @Test func listsPutPinsFirstAndHoldAll() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let now = Date(timeIntervalSince1970: 1_800_000_000 / 86_400 * 86_400 + 43_200)
    var snaps = (0..<40).map { snap("new\($0)", ago: Double($0), now: now) }
    snaps.append(snap("yesterday", ago: 86_400, now: now))
    snaps.append(snap("kept", ago: 900_000, pinned: true, now: now))
    let shelf = SnapList.shelf(snaps)
    #expect(shelf.count == 42 && shelf.first?.name == "kept.png" && shelf[1].name == "new0.png")

    #expect(SnapList.caption(snaps[40].made, now: now, calendar: calendar) == "Yesterday")
    #expect(SnapList.heading(pinned: 2, snaps: 5) == "2 pinned, then newest")
  }
  @Test func theTrayMixesEveryCaptureNewestFirst() throws {
    let now = Date()
    var words = [entry("newest words"), entry("spoken for the prompt"), entry("old words")]
    for (index, ago) in [10.0, 21, 400].enumerated() {
      words[index].date = now.addingTimeInterval(-ago)
    }
    var video = snap("film", ago: 5, now: now)
    video = Snap(url: video.url, kind: .video, made: video.made)
    let snaps = [video, snap("shot", ago: 15, now: now), snap("kept", ago: 900, pinned: true, now: now)]
    var held = Shelf(text: "spoken for the prompt")
    (held.made, held.take) = (now.addingTimeInterval(-20), words[1].id)
    let list = { (filter: CaptureFilter?) in
      CaptureList.make(entries: words, snaps: snaps, held: held, last: Shelf(), filter: filter)
        .map { ($0.id as NSString).lastPathComponent }
    }
    // The prompt's words are not listed a second time, and an empty prompt not at all.
    let all = ["film.png", words[0].id.uuidString, "shot.png", held.id.uuidString,
      words[2].id.uuidString, "kept.png"]
    #expect(list(nil) == all)
    #expect(list(.words) == [all[1], all[4]])
    #expect(list(.pictures) == ["shot.png", "kept.png"])
    #expect(list(.videos) == ["film.png"])
    #expect(list(.prompts) == [all[3]])
    #expect(list(.pinned) == ["kept.png"])
  }
  @Test func recordingHistoryGroupsFilesAndKeepsWordsOnlyTakes() throws {
    let now = Date()
    let photo = snap("point", ago: 5, pinned: true, now: now)
    let film = Snap(url: URL(fileURLWithPath: "/tmp/film.mp4"), kind: .video, made: now)
    let loose = snap("separate", now: now)
    var words = entry("Just speech")
    words.date = now.addingTimeInterval(-90)
    let take = entry("Move this here")
    var prompt = Shelf(take: take.id, text: "Move this [image 1] here [image 2]", shots: [
      Shot(number: 1, url: photo.url, start: 1, end: 2),
      Shot(number: 2, url: film.url, start: 3, end: 4),
    ])
    prompt.made = now.addingTimeInterval(-10)
    func history(_ filter: CaptureFilter? = nil) -> [Capture] {
      RecordingHistory.make(entries: [take, words], snaps: [loose, film, photo], held: prompt,
                            last: nil, kept: [prompt], filter: filter)
    }
    #expect(history().map(\.id) == [loose.id, prompt.id.uuidString, words.id.uuidString])
    #expect(RecordingHistory.lastPrompt(history())?.id == prompt.id.uuidString)
    #expect(history(.videos).map(\.id) == [prompt.id.uuidString])
    #expect(history(.pinned).map(\.id) == [prompt.id.uuidString])
    #expect(history(.words).map(\.id) == [prompt.id.uuidString, words.id.uuidString])
    #expect(history(.pictures).map(\.id) == [loose.id, prompt.id.uuidString])
    let only = RecordingHistory.make(entries: [words], snaps: [], held: nil, last: nil, kept: [])
    #expect(RecordingHistory.lastPrompt(only)?.id == words.id.uuidString)
    let run = (0...CaptureList.limit).map { snap("snap-\($0)", now: now) }
    let busy = RecordingHistory.make(entries: [words], snaps: run, held: nil, last: nil, kept: [])
    #expect(RecordingHistory.lastPrompt(busy)?.id == words.id.uuidString)
  }
  @Test func aFilterReachesPastTheNewestHundred() {
    let now = Date()
    let snaps = (0..<150).map { snap("new\($0)", ago: Double($0), now: now) }
      + [snap("kept", ago: 9_000, pinned: true, now: now)]
    let list = { CaptureList.make(entries: [], snaps: snaps, held: nil, last: nil, filter: $0) }
    #expect(list(nil).count == 100 && list(nil).first?.id == "/tmp/new0.png")
    #expect(list(.pinned).map(\.id) == ["/tmp/kept.png"])
  }
  private func entry(_ text: String) -> Entry {
    Entry(
      raw: text, clean: text, model: "fixture", mode: .light, profile: .standard,
      application: "Notes", seconds: 2, asrSeconds: 0.1, cleanSeconds: 0.1, dictionary: [],
      instruction: "")
  }

  @Test func theIconOpensTheTrayTheMenuOrFinishesAVideo() {
    #expect(AppDelegate.click(secondary: false, filming: false) == .tray)
    #expect(AppDelegate.click(secondary: true, filming: false) == .menu)
    #expect(AppDelegate.click(secondary: true, filming: true) == .menu)
    #expect(AppDelegate.click(secondary: false, filming: true) == .finishVideo)
  }
  @Test func theMenuSnapsAndOpensTheFolder() async throws {
    let b = SnapBench()
    defer { b.end() }
    let delegate = AppDelegate(studio: b.s)
    let menu = delegate.makeStatusMenu()
    delegate.statusMenu = menu
    b.s.onMenu = { delegate.updateStatus() }
    // Speech and Screen, and a picture of anything. Magic Capture is not a thing to start.
    #expect(menu.items.map(\.title).filter { ["Speech", "Screen", "Take a Picture…"].contains($0) }.count == 3)
    #expect(!menu.items.contains { $0.title.contains("Magic") })
    let screen = try #require(menu.item(withTitle: "Screen")), speech = try #require(menu.item(withTitle: "Speech"))
    #expect(screen.action == #selector(AppDelegate.recordScreen) && speech.action == #selector(AppDelegate.toggle))
    #expect(menu.item(withTitle: "Take a Picture…")?.action == #selector(AppDelegate.snap))
    #expect(menu.item(withTitle: "Show Snaps in Finder")?.action == #selector(AppDelegate.showSnaps))

    delegate.snap()
    #expect(b.s.snapState == .picking)
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    #expect(screen.title == "Finish Video")
    delegate.recordScreen()
    try await b.until { b.s.shownSnap != nil }
    #expect(screen.title == "Screen" && b.film.stopped == 1)

    // Screen starts at once, with the whole display.
    b.s.shownSnap = nil
    b.film.target = nil
    delegate.recordScreen()
    try await b.until { b.s.snapFilmRunning }
    if case .screen = try #require(b.film.target) {} else { Issue.record("Not a whole display") }
    delegate.recordScreen()
    try await b.until { b.s.shownSnap != nil }
    b.s.phase = .recording
    delegate.updateStatus()
    #expect(speech.title == "Finish Speech")
    b.s.phase = .idle
    delegate.updateStatus()
    #expect(speech.title == "Speech")
  }

  /// A window that is never ordered in, so views lay out and load as they would on screen.
  private func window(_ view: some View, _ size: NSSize) -> (NSWindow, NSView) {
    let host = NSHostingView(rootView: view)
    host.sizingOptions = []
    let window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    return (window, host)
  }
  @Test func theShelfAsksForItsHeightAndTheTrayListHasOne() async throws {
    let b = SnapBench()
    defer { b.end() }
    _ = try b.s.snaps.add(snapImage())
    // The shelf starts as a sliver and has to say how far to drop.
    var height: CGFloat = 0
    let drop = ShelfDrop(s: b.s, store: b.s.snaps, lip: 0, close: {})
    let (sliver, _) = window(drop.measured { height = $0 }, NSSize(width: 420, height: 5))
    defer { sliver.close() }
    // The selected capture now opens with its attachment strip and large preview.
    try await b.until { height > 400 && height < 500 }

    // A scrolling list has no height of its own.
    let usage = UsageMonitor()
    var size = CGSize.zero
    let view = TrayView(s: b.s, usage: usage, close: { _ in }).fixedSize()
      .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
    let (tray, _) = window(view, NSSize(width: 340, height: 100))
    defer { tray.close() }
    try await b.until { size.width == 340 && size.height > 320 }
  }

  /// Set OPENCAPTURE_VIEW_CAPTURES to a folder to save pictures. Nothing appears on screen.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func captures() async throws {
    let folder = URL(
      fileURLWithPath: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"]!)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let b = SnapBench()
    defer { b.end() }
    /// A window that is never ordered in, so views load their pictures as they would on screen.
    func save(_ view: some View, _ name: String) async throws {
      let host = NSHostingView(rootView: view)
      let window = NSWindow(
        contentRect: NSRect(x: -5000, y: -5000, width: 10, height: 10), styleMask: .borderless,
        backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.appearance = NSAppearance(named: .darkAqua)
      window.alphaValue = 0
      window.contentView = host
      window.setContentSize(host.fittingSize)
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(nanoseconds: 250_000_000)
      window.setContentSize(host.fittingSize)
      host.layoutSubtreeIfNeeded()
      let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: image)
      try image.representation(using: .png, properties: [:])?.write(
        to: folder.appendingPathComponent(name + ".png"))
      window.close()
    }
    let desk = { (view: AnyView) in
      view.padding([.horizontal, .bottom], 24).background(Color(red: 0.55, green: 0.65, blue: 0.66))
    }
    let shelf = { (lip: CGFloat, picked: String?) in
      desk(
        AnyView(
          ShelfDrop(
            s: b.s, store: b.s.snaps, lip: lip, scrolls: false, picked: picked, close: {})))
    }
    try await save(
      desk(AnyView(ShelfTab(count: 4, housing: nil, open: {}).frame(width: 58, height: 22))), "shelf-tab")
    try await save(shelf(0, nil), "shelf-empty")

    let usage = UsageMonitor()
    let tray = { (filter: CaptureFilter?, picked: String?) in
      TrayView(
        s: b.s, usage: usage, filter: filter, picked: picked, scrolls: false, close: { _ in })
    }
    try await save(tray(nil, nil), "tray-empty")
    try await save(tray(.videos, nil), "tray-videos-empty")
    for (index, text) in ["Finish", "Copy where the file is", String(repeating: "Long words ", count: 9)]
      .enumerated()
    { try await save(desk(AnyView(TipView(tip: Tip(text)).padding(.top, 24))), "tip-\(index)") }

    let colors: [(Int, Int)] = [(240, 150), (150, 200), (300, 120), (200, 130), (160, 100), (120, 90)]
    var made = [Snap]()
    for (index, size) in colors.enumerated() {
      let url = try b.s.snaps.newFile(
        index == 1 ? .video : .picture, now: Date().addingTimeInterval(Double(-index * 60)))
      if index == 1 {
        try Data("not a video".utf8).write(to: url)
      } else {
        try ScreenPicture.save(snapImage(size.0, size.1), to: url)
      }
      made.append(try b.s.snaps.added(url))
    }
    b.s.snaps.pin(made[2], true)
    try b.s.snaps.toss(made[5])
    b.s.lastTake = Array(made.prefix(3))
    for (filter, name) in [(ShelfFilter.last, "shelf-after-take"), (.all, "shelf-all")] {
      try await save(
        desk(
          AnyView(
            ShelfDrop(
              s: b.s, store: b.s.snaps, lip: 32, scrolls: false, filter: filter,
              picked: made[0].id, close: {}))), name)
    }
    b.s.lastTake = []
    try await save(shelf(0, nil), "shelf-open")
    try await save(shelf(32, made[0].id), "shelf-open-housing-picked")

    b.s.library.entries = [
      entry("Can you send me the numbers for Thursday?"), entry("Let’s move the call to three."),
      entry(String(repeating: "Remind me to check the slow day. ", count: 6)),
    ]
    let shots = (1...2).map {
      Shot(
        number: $0, url: b.folder, start: 0, end: 0,
        thumbnail: NSImage(cgImage: snapImage(400, 260), size: .zero))
    }
    b.s.shelf = Shelf(
      text: "Why is this bar [image 1] so much lower than the others [image 2]?", shots: shots)
    b.s.pastedShelf = Shelf(
      text: "Make this button [image 1] match the one above.", shots: [shots[0]])
    try await save(tray(nil, made[0].id), "tray-prompt-newest")
    try await save(tray(.pictures, made[2].id), "tray-pictures")
    try await save(tray(.pinned, nil), "tray-pinned")
    b.s.shelf?.made = Date().addingTimeInterval(-90)
    try await save(tray(nil, b.s.shelf?.id.uuidString), "tray-words-newest")
  }
}
