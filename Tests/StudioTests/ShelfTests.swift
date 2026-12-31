import AVFoundation
import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// Plays nothing aloud.
@MainActor private final class FakeClip: ShelfClip {
  var isMuted = false, playing = false
  var picture: AVPlayer? { nil }
  func play() { playing = true }
  func pause() { playing = false }
}

/// The number on the closed tab, Archive and Clear, and videos that play under the pointer.
@Suite(.serialized) @MainActor struct ShelfTests {
  private let screen = NSRect(x: -5000, y: -5000, width: 1000, height: 700)

  private func shelf(_ b: SnapBench, housing: NSRect? = nil) -> ScreenShelf {
    let shelf = ScreenShelf(
      studio: b.s, screen: screen, housing: housing,
      pointer: { NSPoint(x: -4500, y: -5000) }, pressed: { false }, show: { _ in })
    shelf.still = { false }
    return shelf
  }
  private func snap(_ b: SnapBench, _ kind: Snap.Kind = .picture, ago: Double = 0) throws -> Snap {
    let url = try b.s.snaps.newFile(kind, now: Date().addingTimeInterval(-ago))
    if kind == .video {
      try Data("not a video".utf8).write(to: url)
    } else {
      try ScreenPicture.save(snapImage(), to: url)
    }
    return try b.s.snaps.added(url)
  }
  private func clips(_ b: SnapBench) -> () -> [FakeClip] {
    final class Made { var all = [FakeClip]() }
    let made = Made()
    b.s.shelfPlayer.make = { _ in
      let clip = FakeClip()
      made.all.append(clip)
      return clip
    }
    b.s.shelfPlayer.still = { false }
    return { made.all }
  }
  private func wait(_ seconds: Double) async throws {
    try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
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

  // MARK: The closed tab

  @Test func theNumberPeeksOutUnderAHousingAndHangsFromAPlainTop() {
    let screen = NSRect(x: 0, y: 0, width: 1512, height: 982)
    let housing = NSRect(x: 656, y: 950, width: 200, height: 32)
    #expect(CameraPlace.closed(screen: screen, housing: housing, count: 0) == housing)
    #expect(
      CameraPlace.closed(screen: screen, housing: housing, count: 4)
        == NSRect(x: 656, y: 934, width: 200, height: 48))
    let pill = CameraPlace.closed(screen: screen, housing: nil, count: 4)
    #expect(pill.size == CameraPlace.pill && pill.maxY == screen.maxY && pill.midX == screen.midX)
    #expect(pill.height >= 20 && pill.height <= 24)
    #expect(ShelfTab.name(0) == "Shelf, empty" && ShelfTab.name(1) == "Shelf, 1 capture")
    #expect(ShelfTab.name(4) == "Shelf, 4 captures")
  }
  @Test func theTabCountsWhatIsOnTheShelfAndGoesWithTheLastOne() throws {
    let b = SnapBench()
    defer { b.end() }
    let shelf = shelf(b)
    defer { shelf.remove() }
    let pill = CameraPlace.closed(screen: screen, housing: nil, count: 1)
    shelf.update()
    #expect(shelf.panel.frame != pill && shelf.bumps == 0)
    let first = try snap(b, ago: 60)
    shelf.update()
    #expect(shelf.panel.frame == pill && shelf.bumps == 1)
    let second = try snap(b)
    shelf.update()
    #expect(shelf.bumps == 2)
    // Fewer is no news.
    b.s.snaps.archive([second])
    shelf.update()
    #expect(shelf.bumps == 2)
    // Reduce Motion.
    shelf.still = { true }
    b.s.snaps.undoArchive()
    shelf.update()
    #expect(shelf.bumps == 2)
    b.s.snaps.archive([first, second])
    shelf.update()
    // Nothing on it: the panel is gone, not resting.
    #expect(b.s.snaps.shelved.isEmpty)
    #expect(
      !CameraPlace.shows(
        enabled: true, snapping: false, housing: false, snaps: !b.s.snaps.shelved.isEmpty))
  }

  // MARK: Archive and Clear

  @Test func archiveKeepsTheFileUndoBringsItBackAndItIsRemembered() throws {
    let b = SnapBench()
    defer { b.end() }
    let old = try snap(b, ago: 60), new = try snap(b)
    b.s.snaps.pin(old, true)
    b.s.archiveSnaps([old])
    #expect(b.s.snaps.shelved.map(\.id) == [new.id] && b.s.snaps.snaps.count == 2)
    #expect(FileManager.default.fileExists(atPath: old.url.path))
    #expect(b.s.snaps.pinned.map(\.id) == [old.id])
    #expect(b.s.receipt == Studio.archived && WidgetSize.shows(b.s) == .tossed)
    b.s.undoArchive()
    #expect(b.s.snaps.shelved.count == 2 && b.s.receipt.isEmpty)
    b.s.archiveSnaps([old])
    // After a restart.
    let again = SnapStore(
      root: b.s.snaps.root, pins: b.folder.appendingPathComponent("SnapPins.json"))
    #expect(again.shelved.map(\.id) == [new.id] && again.lastArchived.isEmpty)
  }
  @Test func savedCapturesKeepTranscriptAndHighlightsAcrossSessions() throws {
    let b = SnapBench()
    defer { b.end() }
    let film = try snap(b, .video, ago: 60), newer = try snap(b)
    let folder = b.folder.appendingPathComponent("highlight")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let image = folder.appendingPathComponent("1.png")
    try Data().write(to: image)
    let saved = Shelf(made: film.made, take: UUID(), text: "Move this [image 1]",
                      shots: [Shot(number: 1, url: image, start: 0, end: 1),
                              Shot(number: 2, url: film.url, start: 1, end: 2)],
                      folder: folder, pinned: true)
    let next = Shelf(made: newer.made, take: UUID(), text: "Next",
                     shots: [Shot(number: 1, url: newer.url, start: 0, end: 1)])
    let groups = ShelfCapture.groups(snaps: [newer, film], recent: [newer], held: nil,
                                     last: next, kept: [next, saved])
    #expect(groups.count == 2)
    let first = try #require(groups.first)
    #expect(first.pinned && first.cover.id == film.id)
    #expect(first.files == [image, film.url])
    #expect(first.transcript == "Move this")
    #expect(first.age(at: film.made.addingTimeInterval(59)) == "59s ago")
    #expect(first.age(at: film.made.addingTimeInterval(125)) == "2m ago")
    let drag = GripView.items(first.files, transcript: first.transcript, at: .zero)
    #expect(drag.count == 3)
    let words = try #require(drag.first?.item as? NSPasteboardItem)
    #expect(words.string(forType: .string) == "Move this")
    let url = try #require(words.string(forType: .fileURL).flatMap { URL(string: $0) })
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    #expect(try String(contentsOf: url, encoding: .utf8) == "Move this")
    #expect(groups.last?.transcript == "Next")
    let cleared = ShelfCapture.groups(snaps: [newer, film], recent: [], held: nil, last: nil,
                                      kept: [next, saved], archived: { $0 == image })
    #expect(cleared.first?.files == [film.url])
  }

  @Test func membershipBeatsCoincidentTimesAndRecentDoesNotRepeatAttachments() throws {
    let b = SnapBench()
    defer { b.end() }
    let first = try snap(b, ago: 90), second = try snap(b, ago: 60), other = try snap(b)
    let loose = Snap(url: b.folder.appendingPathComponent("loose.png"), kind: .picture, made: first.made)
    let held = Shelf(made: first.made, shots: [Shot(number: 1, url: first.url, start: 0, end: 1)])
    let last = Shelf(made: first.made, shots: [Shot(number: 1, url: other.url, start: 0, end: 1)])
    let groups = ShelfCapture.groups(
      snaps: [first, second, other, loose], recent: [second, first], held: held, last: last, kept: [held, last])
    #expect(groups.count == 3)
    #expect(groups.first { $0.id == held.id.uuidString }?.items == [second, first])
    #expect(groups.first { $0.id == last.id.uuidString }?.items == [other])
    #expect(groups.first { $0.id == loose.id }?.items == [loose])
  }

  @Test func clearingOneCaptureOrTheShelfPreservesPinsAndUndoRestoresFilesInPlace() throws {
    let b = SnapBench()
    defer { b.end() }
    let photo = try snap(b, ago: 90), film = try snap(b, .video, ago: 60)
    let saved = try snap(b, ago: 30), loose = try snap(b)
    b.s.snaps.pin(film, true)
    let kept = Shelf(shots: [Shot(number: 1, url: saved.url, start: 0, end: 1)], pinned: true)
    let groups = ShelfCapture.groups(
      snaps: b.s.snaps.shelved, recent: [], held: nil, last: nil,
      kept: [kept, Shelf(shots: [
        Shot(number: 1, url: photo.url, start: 0, end: 1), Shot(number: 2, url: film.url, start: 1, end: 2),
      ])])
    let group = try #require(groups.first { $0.items.contains { $0.id == photo.id } })
    #expect(group.clearable.map(\.id) == [photo.id])
    b.s.archiveSnaps(group.clearable)
    #expect(b.s.snaps.shelved.count == 3 && !b.s.snaps.isArchived(loose.url))
    b.s.undoShelf()
    b.s.archiveSnaps(groups.flatMap(\.clearable))
    #expect(Set(b.s.snaps.shelved.map(\.id)) == Set([film.id, saved.id]))
    b.s.undoShelf()
    #expect(b.s.snaps.shelved.count == 4)
    #expect(b.s.snaps.shelved.allSatisfy { FileManager.default.fileExists(atPath: $0.id) })
  }

  @Test func clearTakesAllOfItAndANewCaptureStillArrives() throws {
    let b = SnapBench()
    defer { b.end() }
    let all = try (0..<15).map { try snap(b, ago: Double($0 * 60)) }
    b.s.lastTake = [all[0]]
    b.s.archiveSnaps(b.s.snaps.shelved)
    #expect(b.s.snaps.shelved.isEmpty && ShelfDrop.recent(b.s).isEmpty)
    #expect(ShelfDrop.opens(b.s, byItself: false) == .all)
    try FileManager.default.createDirectory(at: b.folder, withIntermediateDirectories: true)
    #expect(all.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
    let new = try snap(b, ago: -60)
    #expect(b.s.snaps.shelved.map(\.id) == [new.id])
    // One Undo for all of them.
    b.s.undoArchive()
    #expect(b.s.snaps.shelved.count == 16)
  }
  @Test func aFileThatIsGoneIsForgottenButNotOneOnADriveThatIsAway() throws {
    let b = SnapBench()
    defer { b.end() }
    let gone = try snap(b, ago: 60)
    let drive = b.folder.appendingPathComponent("Drive", isDirectory: true)
    try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
    try b.s.snaps.choose(drive, for: .picture)
    let away = try b.s.snaps.add(snapImage())
    b.s.snaps.archive([gone, away])
    try FileManager.default.removeItem(at: gone.url)
    let unplugged = b.folder.appendingPathComponent("Unplugged", isDirectory: true)
    try FileManager.default.moveItem(at: drive, to: unplugged)
    b.s.snaps.reload()
    #expect(!b.s.snaps.isArchived(gone.url) && b.s.snaps.isArchived(away.url))
    #expect(b.s.snaps.archived.count == 1 && b.s.snaps.lastArchived.count == 1)
    try FileManager.default.moveItem(at: unplugged, to: drive)
    b.s.snaps.reload()
    #expect(b.s.snaps.shelved.isEmpty && b.s.snaps.snaps.count == 1)
  }

  // MARK: Videos

  @Test func aVideoPlaysAfterARestAndLetsGoWhenThePointerLeaves() async throws {
    let b = SnapBench()
    defer { b.end() }
    let made = clips(b), player = b.s.shelfPlayer
    let video = try snap(b, .video), other = try snap(b, .video, ago: 60)
    let picture = try snap(b, ago: 120)
    // Longer than a slow Mac needs to get from one line to the next.
    player.delay = 1
    player.rest(picture, at: "a")
    player.rest(video, at: "a")
    #expect(player.playing == nil && made().isEmpty)
    player.leave("a")
    try await wait(1.2)
    #expect(made().isEmpty)
    player.delay = 0.05
    player.rest(video, at: "a")
    try await b.until { player.playing == "a" }
    #expect(made().count == 1 && made()[0].playing && !made()[0].isMuted)
    // Only one at a time.
    player.rest(other, at: "b")
    try await b.until { player.playing == "b" }
    #expect(!made()[0].playing && made()[1].playing)
    weak var held = player.clip as? FakeClip
    let second = made()[1]
    player.leave("a")
    #expect(player.playing == "b")
    player.leave("b")
    #expect(player.playing == nil && player.clip == nil && !second.playing && held != nil)
  }
  @Test func nothingKeepsAStoppedPlayer() {
    let b = SnapBench()
    defer { b.end() }
    b.s.shelfPlayer.make = { _ in FakeClip() }
    let video = Snap(url: URL(fileURLWithPath: "/tmp/a.mp4"), kind: .video, made: Date())
    b.s.shelfPlayer.play(video, at: "a")
    weak var held = b.s.shelfPlayer.clip as? FakeClip
    #expect(held != nil)
    b.s.shelfPlayer.stop()
    #expect(held == nil)
  }
  @Test func itIsSilentWhileRecordingAndStopsWhenARecordingBegins() throws {
    let b = SnapBench()
    defer { b.end() }
    let made = clips(b), player = b.s.shelfPlayer
    let video = try snap(b, .video)
    player.play(video, at: "a")
    b.s.phase = .recording
    #expect(player.playing == nil && !made()[0].playing)
    player.play(video, at: "a")
    #expect(made()[1].isMuted && player.silent && !player.muted)
    // Nothing brings the sound back while it records.
    player.toggleMute()
    player.toggleMute()
    #expect(made()[1].isMuted)
    b.s.phase = .paused
    #expect(player.playing == "a" && player.hears)
    b.s.phase = .idle
    b.s.snapState = .filming
    #expect(player.playing == nil && player.hears)
    b.s.snapState = .off
    player.play(video, at: "a")
    #expect(!made().last!.isMuted)
  }
  @Test func muteIsRemembered() throws {
    let b = SnapBench()
    defer { b.end() }
    let made = clips(b), video = try snap(b, .video)
    b.s.shelfPlayer.play(video, at: "a")
    b.s.shelfPlayer.toggleMute()
    #expect(made()[0].isMuted)
    let next = ShelfPlayer(b.s)
    #expect(next.muted)
    next.toggleMute()
    #expect(!ShelfPlayer(b.s).muted)
  }
  @Test func withReduceMotionNothingStartsByItself() async throws {
    let b = SnapBench()
    defer { b.end() }
    let made = clips(b), player = b.s.shelfPlayer, video = try snap(b, .video)
    player.still = { true }
    player.rest(video, at: "a")
    try await wait(0.4)
    #expect(player.playing == nil && made().isEmpty)
    player.play(video, at: "a")
    #expect(made().count == 1)
  }
  @Test func closingTheShelfStopsTheVideo() throws {
    let b = SnapBench()
    defer { b.end() }
    let made = clips(b), video = try snap(b, .video)
    let shelf = shelf(b)
    defer { shelf.remove() }
    shelf.update()
    shelf.open()
    b.s.shelfPlayer.play(video, at: "a")
    shelf.remove()
    #expect(b.s.shelfPlayer.playing == nil && !made()[0].playing)
  }

  /// Set OPENCAPTURE_VIEW_CAPTURES to a folder to save pictures. Nothing appears on screen.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func captures() async throws {
    let folder = URL(
      fileURLWithPath: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"]!)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let b = SnapBench()
    defer { b.end() }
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
      try await wait(0.25)
      window.setContentSize(host.fittingSize)
      host.layoutSubtreeIfNeeded()
      // Twice the points, as on the screen it is meant for.
      let size = host.bounds.size
      let image = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      image.size = size
      host.cacheDisplay(in: host.bounds, to: image)
      try image.representation(using: .png, properties: [:])?.write(
        to: folder.appendingPathComponent(name + ".png"))
      window.close()
    }
    /// The top of a display: a menu bar over a wallpaper, and the closed tab where it sits.
    func top(dark: Bool, notch: Bool, count: Int) -> some View {
      let bar: CGFloat = notch ? 32 : 24
      let wall = dark
        ? Color(red: 0.07, green: 0.09, blue: 0.14) : Color(red: 0.86, green: 0.91, blue: 0.95)
      let words = dark ? Color.white : Color.black
      return ZStack(alignment: .top) {
        wall
        HStack(spacing: 14) {
          Text("Finder").bold()
          Text("File")
          Text("Edit")
          Spacer()
          Image(systemName: "wifi")
          Image(systemName: "battery.100")
          Text("9:41")
        }.font(.system(size: 13)).foregroundStyle(words).padding(.horizontal, 12)
          .frame(height: bar).background((dark ? Color.black : .white).opacity(0.45))
        ShelfTab(count: count, housing: notch ? bar : nil, open: {})
          .frame(
            width: notch ? 180 : CameraPlace.pill.width,
            height: notch ? bar + CameraPlace.chin : CameraPlace.pill.height)
      }.frame(width: 460, height: 72)
    }
    for dark in [false, true] {
      for notch in [false, true] {
        try await save(
          top(dark: dark, notch: notch, count: 4),
          "closed-\(notch ? "housing" : "no-housing")-\(dark ? "dark" : "light")")
      }
    }
    var made = [Snap]()
    for (index, size) in [(240, 150), (150, 200), (300, 120), (200, 130)].enumerated() {
      let url = try b.s.snaps.newFile(
        index == 1 ? .video : .picture, now: Date().addingTimeInterval(Double(-index * 60)))
      if index == 1 {
        try Data("not a video".utf8).write(to: url)
      } else {
        try ScreenPicture.save(snapImage(size.0, size.1), to: url)
      }
      made.append(try b.s.snaps.added(url))
    }
    // Each its own colour, so the pictures can be told apart.
    for (index, color) in [NSColor.systemTeal, .systemIndigo, .systemOrange, .systemPink].enumerated() {
      SnapPictures.keep(drawn(color), for: made[index])
    }
    b.s.snaps.pin(made[2], true)
    // The second thumbnail, which is wholly in view.
    let shown = made[0], video = made[1]
    #expect(b.s.snaps.shelved.firstIndex { $0.id == video.id }.map { $0 < 4 } == true)
    func open(_ picked: String?, _ over: String?) -> some View {
      ShelfDrop(
        s: b.s, store: b.s.snaps, lip: 0, scrolls: false, picked: picked, over: over, close: {}
      ).padding([.horizontal, .bottom], 24).background(Color(red: 0.55, green: 0.65, blue: 0.66))
    }
    b.s.pastedShelf = Shelf(text: "Compare this screen with the previous version",
                            shots: [Shot(number: 1, url: video.url, start: 0, end: 1),
                                    Shot(number: 2, url: shown.url, start: 1, end: 2)])
    try await save(open(shown.id, nil), "open-rest")
    try await save(open(shown.id, shown.id), "open-hover-picture")
    _ = clips(b)
    b.s.shelfPlayer.play(made[1], at: "strip " + made[1].id)
    try await save(open(made[1].id, made[1].id), "open-video-playing")
    b.s.shelfPlayer.play(made[1], at: "big " + made[1].id)
    try await save(open(made[1].id, nil), "open-video-playing-large")
    b.s.shelfPlayer.stop()
    b.s.shelfPlayer.still = { true }
    try await save(open(made[1].id, nil), "open-video-reduce-motion")
    b.s.archiveSnaps(b.s.snaps.shelved)
    try await save(open(nil, nil), "open-after-clear")
  }
}
