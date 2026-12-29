import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// Clearing many in a row on the shelf that drops from the top.
@Suite(.serialized) @MainActor struct QuickClearTests {
  /// Newest first, as the shelf lists them. The shelf goes by the file's own date.
  private func snaps(_ b: SnapBench, _ count: Int) throws -> [Snap] {
    try (0..<count).reversed().map { index in
      let url = try b.s.snaps.newFile(.picture, now: Date().addingTimeInterval(Double(-index * 60)))
      try ScreenPicture.save(snapImage(), to: url)
      return try b.s.snaps.added(url)
    }.reversed()
  }
  private func there(_ snap: Snap) -> Bool { FileManager.default.fileExists(atPath: snap.url.path) }

  /// The open shelf in a window that is never shown, clicked where a person would.
  @MainActor private final class Open {
    let panel = ShelfPanel(
      contentRect: NSRect(x: -5000, y: -5000, width: 420, height: 600),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    var height: CGFloat = 0
    init(_ b: SnapBench, filter: ShelfFilter = .all, picked: String?, over: String? = nil) async throws {
      var told: (CGFloat) -> Void = { _ in }
      let drop = ShelfDrop(
        s: b.s, store: b.s.snaps, lip: 0, filter: filter, picked: picked, over: over, close: {})
      panel.isReleasedWhenClosed = false
      panel.alphaValue = 0
      panel.contentView = WidgetHost(rootView: AnyView(drop.measured { told($0) }))
      told = { [weak self] in self?.height = $0 }
      // Clicks only reach a window that is ordered in. This one is off every display and clear.
      panel.orderFrontRegardless()
      try await settle()
      // The panel is as high as the shelf, as on screen.
      panel.setContentSize(NSSize(width: 420, height: height))
      try await settle()
    }
    func settle() async throws {
      panel.contentView?.layoutSubtreeIfNeeded()
      try await Task.sleep(nanoseconds: 120_000_000)
    }
    /// Counted from the bottom left of the shelf.
    func click(_ point: NSPoint) async throws {
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(
          NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        panel.sendEvent(event)
      }
      try await settle()
    }
    /// The last two buttons under the big preview.
    static let trash = NSPoint(x: 393, y: 24), archive = NSPoint(x: 364, y: 24)
    /// Archive on the first thumbnail, with the big preview under the strip.
    static let thumbnail = NSPoint(x: 98.5, y: 268)
  }

  @Test func theNextIsTheOneThatMovesIntoItsPlace() {
    #expect(ShelfNext(removing: "b", from: ["a", "b", "c"]) == ShelfNext(removing: "a", from: ["a", "c"]))
    #expect(ShelfNext(removing: "b", from: ["a", "b", "c"]).id == "c")
    #expect(!ShelfNext(removing: "b", from: ["a", "b", "c"]).wasLast)
    let last = ShelfNext(removing: "c", from: ["a", "b", "c"])
    #expect(last.id == "b" && last.wasLast)
    #expect(ShelfNext(removing: "a", from: ["a"]).id == nil)
    #expect(ShelfNext(removing: "x", from: ["a"]).id == nil)
  }

  @Test func tenClicksOnTrashInOnePlaceTakeTenAndOneUndoBringsThemBack() async throws {
    let b = SnapBench()
    defer { b.end() }
    let made = try snaps(b, 12)
    let shelf = try await Open(b, picked: made[0].id)
    defer { shelf.panel.close() }
    let height = shelf.height
    for count in 1...10 {
      try await shelf.click(Open.trash)
      #expect(b.s.snaps.shelved.map(\.id) == made.dropFirst(count).map(\.id))
      // Nothing under the pointer moves.
      #expect(shelf.height == height)
    }
    await b.s.snaps.moved()
    #expect(made.prefix(10).allSatisfy { !there($0) } && made.suffix(2).allSatisfy(there))
    #expect(b.s.snaps.tossedRun.count == 10 && b.s.receipt == Studio.tossed)
    b.s.undoShelf()
    try await shelf.settle()
    #expect(made.allSatisfy(there) && b.s.snaps.shelved.count == 12)
    #expect(b.s.snaps.tossedRun.isEmpty && b.s.receipt.isEmpty && shelf.height == height)
  }

  @Test func archiveUnderThePreviewRunsDownTheListAndIsUndoneTogether() async throws {
    let b = SnapBench()
    defer { b.end() }
    let made = try snaps(b, 5)
    // From the middle: the one after it each time, then the one before.
    let shelf = try await Open(b, picked: made[2].id)
    defer { shelf.panel.close() }
    let height = shelf.height
    for gone in [[2], [2, 3], [2, 3, 4], [1, 2, 3, 4]] {
      try await shelf.click(Open.archive)
      #expect(
        b.s.snaps.shelved.map(\.id)
          == made.indices.filter { !gone.contains($0) }.map { made[$0].id })
      #expect(shelf.height == height)
    }
    #expect(b.s.snaps.lastArchived.count == 4 && made.allSatisfy(there))
    // The last one: now the list is empty and the shelf may change.
    try await shelf.click(Open.archive)
    #expect(b.s.snaps.shelved.isEmpty && shelf.height < height)
    b.s.undoShelf()
    #expect(b.s.snaps.shelved.count == 5)
  }

  @Test func theNextThumbnailShowsArchiveWhereTheLastOneWas() async throws {
    let b = SnapBench()
    defer { b.end() }
    let made = try snaps(b, 5)
    let shelf = try await Open(b, picked: made[0].id, over: made[0].id)
    defer { shelf.panel.close() }
    let height = shelf.height
    for count in 1...4 {
      try await shelf.click(Open.thumbnail)
      #expect(b.s.snaps.shelved.map(\.id) == made.dropFirst(count).map(\.id))
      #expect(shelf.height == height)
    }
  }

  @Test func theLastRecordingDoesNotSpillIntoOlderOnes() async throws {
    let b = SnapBench()
    defer { b.end() }
    let made = try snaps(b, 4)
    b.s.lastTake = Array(made.prefix(2))
    let shelf = try await Open(b, filter: .last, picked: made[0].id)
    defer { shelf.panel.close() }
    for _ in 0..<4 { try await shelf.click(Open.trash) }
    await b.s.snaps.moved()
    #expect(b.s.snaps.shelved.map(\.id) == made.suffix(2).map(\.id))
  }

  @Test func aClickForOneThatIsGoneDoesNothing() throws {
    let b = SnapBench()
    defer { b.end() }
    let made = try snaps(b, 2)
    #expect(b.s.trashAway(made[0]) && !b.s.trashAway(made[0]))
    #expect(b.s.shelveAway(made[1]) && !b.s.shelveAway(made[1]))
    #expect(b.s.snaps.tossedRun.count == 1)
  }

  @Test func aReloadDoesNotBringBackOneThatIsStillMoving() async throws {
    let b = SnapBench()
    defer { b.end() }
    let made = try snaps(b, 2)
    let held = DispatchSemaphore(value: 0), move = b.s.snaps.trash
    b.s.snaps.trash = { url in
      held.wait()
      return try move(url)
    }
    #expect(b.s.trashAway(made[0]))
    // Off the list at once, with the file still there.
    #expect(b.s.snaps.snaps.map(\.id) == [made[1].id] && there(made[0]))
    b.s.snaps.reload()
    await b.s.snaps.refresh()
    #expect(b.s.snaps.snaps.map(\.id) == [made[1].id])
    // Quitting waits for it.
    let done = Task { await b.s.snaps.moved() }
    held.signal()
    await done.value
    #expect(!there(made[0]) && b.s.snaps.tossed?.trash != nil)
  }

  @Test func aMoveThatFailsBringsItBackAndSaysSo() async throws {
    let b = SnapBench()
    defer { b.end() }
    let made = try snaps(b, 2)
    b.s.snaps.trash = { _ in throw Issue("No Trash here") }
    #expect(b.s.trashAway(made[0]))
    await b.s.snaps.moved()
    #expect(b.s.snaps.snaps.map(\.id) == made.map(\.id) && b.s.snaps.tossedRun.isEmpty)
    #expect(b.s.message == "No Trash here" && b.s.receipt == "Could not move it to the Trash")
  }

  @Test func aPauseStartsANewRunAndTheCardStillUndoesOne() async throws {
    let b = SnapBench()
    defer { b.end() }
    let made = try snaps(b, 6)
    var time = 100.0
    b.s.snaps.now = { time }
    b.s.trashAway(made[0])
    b.s.shelveAway(made[1])
    time += SnapStore.runGap - 1
    b.s.trashAway(made[2])
    b.s.shelveAway(made[3])
    #expect(b.s.snaps.tossedRun.count == 2 && b.s.snaps.lastArchived.count == 2)
    time += SnapStore.runGap + 1
    b.s.trashAway(made[4])
    #expect(b.s.snaps.tossedRun.count == 1)
    // A toss from the result card or the tray is its own.
    b.s.tossSnap(made[5])
    #expect(b.s.snaps.tossedRun.map(\.snap.id) == [made[5].id])
    b.s.undoToss()
    #expect(there(made[5]) && b.s.snaps.snaps.contains { $0.id == made[5].id })
    // And it is on disk for the next start.
    await b.s.snaps.moved()
    let again = SnapStore(
      root: b.s.snaps.root, pins: b.folder.appendingPathComponent("SnapPins.json"))
    #expect(again.isArchived(made[1].url) && again.isArchived(made[3].url))
  }

  // MARK: The mark at the pointer

  @Test func theMarkSaysWhatRecords() {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    #expect(s.pointerMark == nil)
    s.phase = .recording
    #expect(s.pointerMark == PointerMark(wave: true, dot: false))
    s.phase = .paused
    #expect(s.pointerMark == PointerMark(wave: true, dot: false, paused: true))
    s.phase = .idle
    s.snapState = .filming
    #expect(s.pointerMark == nil)  // Not running yet.
    s.snapFilmRunning = true
    s.filmSound = true
    #expect(s.pointerMark == PointerMark(wave: true, dot: true))
    s.filmSound = false
    #expect(s.pointerMark == PointerMark(wave: false, dot: true))
    s.setPointerMark(false)
    #expect(s.pointerMark == nil && s.library.preferences.pointerMark == false)
    s.setPointerMark(true)
    #expect(s.library.preferences.pointerMark == nil)
    s.snapState = .saving
    #expect(s.pointerMark == nil)
  }

  @Test func theMarkTakesOnlyItsOwnRoomAndTheWordsSitBesideIt() {
    let voice = PointerMark(wave: true, dot: false)
    let both = PointerMark(wave: true, dot: true)
    #expect(voice.size == CGSize(width: 20, height: 20))
    #expect(both.size == CGSize(width: 35, height: 20))
    #expect(PointerMark(wave: false, dot: true).size == CGSize(width: 12, height: 20))
    let view = PointerNoteView(key: "⇧", mark: voice, meter: LevelMeter())
    #expect(view.show(words: false) == voice.size)
    let words = view.words?.frame.size ?? .zero
    #expect(view.show(words: true) == CGSize(width: 24 + words.width, height: 20))
    #expect(view.words?.frame.minX == 24)
    // Smaller than it was: 10 point in a box of 20.
    #expect(words.height == 20 && words.width < SmallNote.width(HighlightHint.text("⇧")))
    let panel = PointerHint.make("⇧", mark: both, meter: LevelMeter())
    defer { panel.close() }
    #expect(panel.ignoresMouseEvents && panel.frame.size == CGSize(width: 35, height: 20))
  }

  @Test func theBarsFollowTheVoiceAndLieFlatInSilence() {
    let flat = [CGFloat](repeating: PointerMarkView.bar, count: PointerMarkView.bars)
    #expect(PointerMarkView.heights([]) == flat)
    #expect(PointerMarkView.heights([0.1, 0.2, 0.15, 0.2]) == flat)
    let loud = PointerMarkView.heights([0.7, 0.7, 0.7, 0.7])
    #expect(loud.allSatisfy { $0 > 6 && $0 <= PointerMarkView.tallest })
    // Nothing runs without a window, or while paused.
    let view = PointerMarkView(PointerMark(wave: true, dot: false), meter: LevelMeter())
    #expect(!view.isRunning)
    let window = NSWindow(
      contentRect: NSRect(x: -5000, y: -5000, width: 20, height: 20), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView?.addSubview(view)
    #expect(view.isRunning)
    view.shows.paused = true
    #expect(!view.isRunning && view.alphaValue == 0.5)
    view.shows.paused = false
    view.removeFromSuperview()
    #expect(!view.isRunning)
    window.close()
  }

  // MARK: Pictures

  /// Set OPENCAPTURE_VIEW_CAPTURES to a folder to save them. Nothing appears on screen.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func pictures() async throws {
    let folder = URL(
      fileURLWithPath: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"]!)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let b = SnapBench()
    defer { b.end() }
    func write(_ view: NSView, _ name: String) throws {
      view.layoutSubtreeIfNeeded()
      let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: image)
      try image.representation(using: .png, properties: [:])?.write(
        to: folder.appendingPathComponent(name + ".png"))
    }
    let made = try snaps(b, 6)
    for (index, color) in [NSColor.systemTeal, .systemIndigo, .systemOrange, .systemPink, .systemBlue, .brown]
      .enumerated()
    {
      SnapPictures.keep(drawn(color), for: made[index])
    }
    let row = try await Open(b, picked: made[1].id)
    defer { row.panel.close() }
    try write(row.panel.contentView!, "shelf-row")
    try await row.click(Open.archive)
    try write(row.panel.contentView!, "shelf-after-archive")
    try await row.click(Open.trash)
    try await row.click(Open.trash)
    try write(row.panel.contentView!, "shelf-after-trash")
    let first = b.s.snaps.shelved[0]
    let thumb = try await Open(b, picked: first.id, over: first.id)
    defer { thumb.panel.close() }
    try write(thumb.panel.contentView!, "shelf-thumbnail-archive")

    // The mark, drawn large beside an arrow, on light and on dark.
    let meter = LevelMeter()
    for level in [0.5, 0.62, 0.8, 0.66] { meter.add(level) }
    let kinds: [(String, String?, PointerMark)] = [
      ("voice", nil, PointerMark(wave: true, dot: false)),
      ("video-sound", nil, PointerMark(wave: true, dot: true)),
      ("video-silent", nil, PointerMark(wave: false, dot: true)),
      ("voice-paused", nil, PointerMark(wave: true, dot: false, paused: true)),
      ("words", "⇧", PointerMark(wave: true, dot: false)),
      ("video-words", "⇧", PointerMark(wave: true, dot: true)),
    ]
    for (name, key, mark) in kinds {
      for (shade, white) in [("light", 0.95), ("dark", 0.1)] {
        let note = PointerNoteView(key: key, mark: mark, meter: meter)
        note.show(words: true)
        let canvas = NSView(frame: NSRect(x: 0, y: 0, width: 210, height: 56))
        canvas.wantsLayer = true
        canvas.layer?.backgroundColor = CGColor(gray: white, alpha: 1)
        let arrow = NSImageView(image: NSCursor.arrow.image)
        arrow.frame = NSRect(
          origin: NSPoint(x: 10, y: 46 - NSCursor.arrow.image.size.height),
          size: NSCursor.arrow.image.size)
        note.setFrameOrigin(NSPoint(x: 22, y: 46 - 18 - note.frame.height))
        canvas.addSubview(note)
        canvas.addSubview(arrow)
        let window = NSWindow(
          contentRect: NSRect(x: -5000, y: -5000, width: 210, height: 56), styleMask: .borderless,
          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = canvas
        try await Task.sleep(nanoseconds: 120_000_000)
        canvas.layoutSubtreeIfNeeded()
        // Layers are drawn at four times the size, which a view's own cache does not do.
        let context = try #require(
          CGContext(
            data: nil, width: 840, height: 224, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: 4, y: 4)
        canvas.layer?.render(in: context)
        let image = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
        try image.representation(using: .png, properties: [:])?.write(
          to: folder.appendingPathComponent("mark-\(name)-\(shade).png"))
        window.close()
      }
    }
  }
  private func drawn(_ color: NSColor) -> CGImage {
    let context = CGContext(
      data: nil, width: 320, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(color.usingColorSpace(.deviceRGB)!.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: 320, height: 200))
    context.setFillColor(CGColor(gray: 1, alpha: 0.85))
    for row in 0..<4 { context.fill(CGRect(x: 30, y: 40 + row * 34, width: 260 - row * 40, height: 14)) }
    return context.makeImage()!
  }
}
