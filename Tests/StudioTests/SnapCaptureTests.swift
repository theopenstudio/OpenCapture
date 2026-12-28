import AVFoundation
import AppKit
import Testing

@testable import Studio

@MainActor struct SnapCaptureTests {
  @Test func aDragInAnyDirectionIsTheSameArea() {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let a = CGPoint(x: 100, y: 200), b = CGPoint(x: 400, y: 500)
    let c = CGPoint(x: a.x, y: b.y), d = CGPoint(x: b.x, y: a.y)
    for (from, to) in [(a, b), (b, a), (c, d), (d, c)] {
      #expect(
        SnapPlaces.area(from: from, to: to, in: screen)
          == CGRect(x: 100, y: 200, width: 300, height: 300))
    }
  }
  @Test func anAreaStaysOnADisplayLeftOfAndBelowTheFirst() {
    let screen = CGRect(x: -1920, y: -1080, width: 1920, height: 1080)
    let area = SnapPlaces.area(
      from: CGPoint(x: -100.4, y: -1000), to: CGPoint(x: 300, y: -1200), in: screen)
    #expect(area == CGRect(x: -101, y: -1080, width: 101, height: 80))
    #expect(
      SnapPlaces.inDisplay(area, screen: screen)
        == CGRect(x: 1819, y: 1000, width: 101, height: 80))
  }
  @Test func theWindowListCountsFromTheTop() {
    let first = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let listed = CGRect(x: -500, y: -300, width: 200, height: 100)
    let ours = SnapPlaces.flipped(listed, first: first)
    #expect(ours == CGRect(x: -500, y: 1100, width: 200, height: 100))
    #expect(SnapPlaces.flipped(ours, first: first) == listed)
  }
  @Test func onlyASmallDragIsAClick() {
    let a = CGPoint(x: 10, y: 10)
    #expect(SnapPlaces.isClick(from: a, to: CGPoint(x: 21, y: -1)))
    #expect(!SnapPlaces.isClick(from: a, to: CGPoint(x: 22, y: 10)))
    #expect(!SnapPlaces.isClick(from: a, to: CGPoint(x: 10, y: -2)))
  }
  @Test func videoSizesAreEvenAndFitTheEncoder() {
    let odd = CGSize(width: 101, height: 51)
    #expect(SnapPlaces.pixels(odd, scale: 1, video: false) == (101, 51))
    #expect(SnapPlaces.pixels(odd, scale: 1, video: true) == (100, 50))
    let big = SnapPlaces.pixels(CGSize(width: 3008, height: 1692), scale: 2, video: true)
    #expect(big == (4096, 2304))
  }

  private func event(_ type: NSEvent.EventType, _ x: Double, _ y: Double) -> NSEvent {
    NSEvent.mouseEvent(
      with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: 0,
      context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
  }
  private func key(_ code: UInt16, _ text: String = "") -> NSEvent {
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
      context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false,
      keyCode: code)!
  }
  private func picker() -> SnapPicker {
    _ = NSApplication.shared
    let picker = SnapPicker(unseen: true)
    picker.mouse = { CGPoint(x: -100_000, y: -100_000) }
    picker.windows = { [] }
    return picker
  }

  @Test func aDragAnswersOnceAfterThePanelsAreGone() throws {
    let picker = picker()
    var answers = [SnapChoice?](), open = -1
    picker.pick {
      answers.append($0)
      open = picker.panels.count
    }
    #expect(picker.panels.count == NSScreen.screens.count)
    #expect(picker.panels.allSatisfy { $0.alphaValue == 0 && $0.canBecomeKey })
    let view = try #require(picker.views.first)
    // A click on the bare desktop is a slip: nothing happens.
    view.mouseDown(with: event(.leftMouseDown, 50, 50))
    view.mouseUp(with: event(.leftMouseUp, 52, 52))
    #expect(answers.isEmpty)
    view.keyDown(with: key(9, "v"))
    view.mouseDown(with: event(.leftMouseDown, 300, 260))
    view.mouseDragged(with: event(.leftMouseDragged, 200, 200))
    view.mouseUp(with: event(.leftMouseUp, 100, 160))
    view.mouseUp(with: event(.leftMouseUp, 100, 160))
    picker.cancel()
    #expect(answers.count == 1 && open == 0)
    let choice = try #require(answers[0])
    #expect(choice.video)
    guard case .area(let area, let screen) = choice.target else {
      Testing.Issue.record("Not an area")
      return
    }
    let origin = view.screen.frame.origin
    #expect(screen == view.screen)
    #expect(area == CGRect(x: origin.x + 100, y: origin.y + 160, width: 200, height: 100))
  }
  @Test func aClickTakesTheWindowAndReturnTheScreen() throws {
    let picker = picker()
    let origin = NSScreen.screens[0].frame.origin
    picker.windows = {
      [SnapWindow(id: 77, rect: CGRect(x: origin.x, y: origin.y, width: 200, height: 200))]
    }
    var answers = [SnapChoice?]()
    picker.pick { answers.append($0) }
    let view = try #require(picker.views.first)
    view.mouseDown(with: event(.leftMouseDown, 50, 50))
    view.mouseUp(with: event(.leftMouseUp, 55, 50))
    picker.pick { answers.append($0) }
    try #require(picker.views.first).keyDown(with: key(36))
    #expect(answers.count == 2)
    guard case .window(let id, _) = answers[0]?.target, case .screen = answers[1]?.target else {
      Testing.Issue.record("Wrong targets")
      return
    }
    // Picture again each time.
    #expect(id == 77 && answers[1]?.video == false)
  }
  @Test func escapeAndASecondPickGiveNilOnce() throws {
    let picker = picker()
    var first = [SnapChoice?](), second = [SnapChoice?]()
    picker.pick { first.append($0) }
    picker.pick { second.append($0) }
    #expect(first.count == 1 && first[0] == nil && second.isEmpty)
    let view = try #require(picker.views.first)
    view.keyDown(with: key(53))
    view.keyDown(with: key(53))
    picker.cancel()
    #expect(second.count == 1 && second[0] == nil && picker.panels.isEmpty)
  }
  /// An invisible window of ours, to be left out. It cannot be seen, so only that
  /// asking for it to be left out works is checked, not the pixels under it.
  private func unseenPanel(_ rect: CGRect) -> NSPanel {
    let panel = NSPanel(
      contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.isReleasedWhenClosed = false
    panel.alphaValue = 0
    panel.ignoresMouseEvents = true
    panel.orderFrontRegardless()
    return panel
  }

  @Test(.enabled(if: ScreenPicture.allowed))
  func realPictureOfAnAreaHasItsSize() async throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.screens.first)
    let area = CGRect(x: screen.frame.minX + 40, y: screen.frame.minY + 300, width: 200, height: 120)
    let ours = unseenPanel(area)
    defer { ours.close() }
    let hidden = [CGWindowID(ours.windowNumber)]
    let image = try await screenAnswer {
      try await SnapCapture.picture(.area(area, screen), hidden: hidden)
    }
    let scale = Int(screen.backingScaleFactor)
    #expect(image.width == 200 * scale && image.height == 120 * scale)
  }
  @Test(.enabled(if: ScreenPicture.allowed))
  func realSilentVideoIsPlayableAndAsLongAsItRan() async throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.screens.first)
    let area = CGRect(x: screen.frame.minX + 40, y: screen.frame.minY + 300, width: 320, height: 200)
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("OpenCapture-film-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let film = SnapFilm()
    // Twice, because the same film records the next one.
    for name in ["one.mp4", "two.mp4"] {
      let url = folder.appendingPathComponent(name)
      var failures = 0
      try await film.start(
        .area(area, screen), to: url, sound: false, hidden: [], level: { _ in },
        failed: { _ in failures += 1 })
      try await Task.sleep(for: .seconds(1.5))
      try await film.stop()
      let asset = AVURLAsset(url: url)
      let length = try await asset.load(.duration).seconds
      let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
      let size = try await track.load(.naturalSize)
      print("FILM", length, "s", size)
      #expect(try await asset.load(.isPlayable) && failures == 0)
      #expect(length > 1.1 && length < 3)
      let scale = screen.backingScaleFactor
      #expect(size == CGSize(width: 320 * scale, height: 200 * scale))
    }
    try await film.stop()
  }
}
