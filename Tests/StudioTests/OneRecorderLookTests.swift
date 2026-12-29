import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// Pictures of the pill with its highlight circle, on nothing, when OPENCAPTURE_VIEW_CAPTURES is set.
@MainActor struct OneRecorderLookTests {
  private func draw(_ view: some View, _ size: NSSize, _ name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] else { return }
    let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key))
    let window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size), styleMask: [.borderless],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    (window.isOpaque, window.backgroundColor, window.alphaValue) = (false, .clear, 0)
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    defer { window.close() }
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.15))
    let image = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 3, pixelsHigh: Int(size.height) * 3,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    image.size = size
    host.cacheDisplay(in: host.bounds, to: image)
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try image.representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: folder).appendingPathComponent("one-" + name + ".png"))
  }
  /// The left of the pill says what is being recorded, and the panel never moves for it.
  @Test func theEyesInEveryState() throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    s.mic = true
    for i in 0..<20 { s.meter.add(0.2 + 0.7 * abs(sin(Double(i)))) }
    func pill(_ name: String) throws { try draw(Indicator(s: s), WidgetSize.of(s), "eyes-" + name) }
    s.phase = .recording
    s.recordingLocked = true
    s.elapsed = 67
    /// Where Cancel is in the panel. The eyes are three buttons before it.
    func cancel() -> CGFloat { (WidgetSize.of(s).width - RecordingPill.width(s)) / 2 + RecordingPill.cancelCenter(s) }
    let size = WidgetSize.of(s), narrow = RecordingPill.width(s), place = cancel()
    try pill("voice")
    s.snapState = .filming
    // The preview peeks out above the bar. The bar itself stays where it is.
    let filming = NSSize(width: size.width, height: size.height + FilmPreview.peek)
    #expect(s.eyesOpen && WidgetSize.of(s) == filming && RecordingPill.width(s) > narrow)
    #expect(RecordingPill.room(s) == RecordingPill.width(s) && cancel() == place)
    try pill("screen")
    // The part is being saved. The pill is about the voice, which goes on.
    s.snapState = .saving
    #expect(WidgetSize.shows(s) == .recording && WidgetSize.of(s) == size)
    s.snapState = .off
    s.phase = .paused
    s.eyesWaiting = Eyes()
    #expect(s.eyesOpen && WidgetSize.of(s) == size)
    try pill("paused")
    s.eyesWaiting = nil
    s.phase = .recording
    s.sessionNote = "The screen needs Screen Recording. Your voice goes on."
    #expect(WidgetSize.of(s).height > size.height)
    try pill("note")
    s.sessionNote = nil
    s.recordingLocked = false
    try pill("held")
    // A video that began with Screen, with its voice beside it, and one without sound.
    s.phase = .idle
    s.snapState = .filming
    s.snapSeconds = 67
    s.filmSound = true
    s.filmVoice = FilmVoice(file: b.folder, started: 0)
    try pill("screen-first")
    let voiced = RecordingPill.width(s)
    s.filmVoice = nil
    s.filmSound = false
    #expect(!s.canMoveEyes && RecordingPill.width(s) < voiced)
    try pill("screen-silent")
  }
  /// Made-up pictures only.
  private func madeUp(_ i: Int) -> CGImage {
    let c = CGContext(
      data: nil, width: 960, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func paint(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ box: CGRect) {
      c.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
      c.fill(box)
    }
    let hue = CGFloat(i % 9) / 9
    paint(0.2 + 0.5 * hue, 0.35, 0.8 - 0.5 * hue, CGRect(x: 0, y: 0, width: 960, height: 600))
    paint(0.92, 0.93, 0.95, CGRect(x: 90, y: 80, width: 780, height: 420))
    paint(0.12, 0.14, 0.16, CGRect(x: 0, y: 570, width: 960, height: 30))
    paint(0.3, 0.32, 0.36, CGRect(x: 130, y: 420, width: 90 + 50 * CGFloat(i % 5), height: 36))
    return c.makeImage()!
  }
  @Test func thePeekTheStripAndTheKeys() async throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    s.mic = true
    for i in 0..<20 { s.meter.add(0.2 + 0.7 * abs(sin(Double(i)))) }
    func pill(_ name: String) throws { try draw(Indicator(s: s), WidgetSize.of(s), "peek-" + name) }
    s.phase = .recording
    s.recordingLocked = true
    s.elapsed = 42
    try pill("keys-hands-free")
    s.recordingLocked = false
    try pill("keys-held")
    s.phase = .idle
    s.snapState = .filming
    s.snapSeconds = 42
    s.filmSound = true
    s.filmVoice = FilmVoice(file: b.folder, started: 0)
    s.filmPicture.image = madeUp(0)
    try pill("peek-video")
    s.previewNear = true
    try pill("grown")
    s.previewNear = false
    let folder = b.folder.appendingPathComponent("made")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var made = [Captured]()
    for i in 1...9 {
      let url = folder.appendingPathComponent("\(i).png")
      try ScreenPicture.save(madeUp(i), to: url)
      made.append(Captured(number: i, kind: .screen, start: Double(i * 7), url: url))
      _ = await SnapPictures.load(Snap(url: url, kind: .picture, made: .distantPast))
    }
    for count in [2, 9] {
      s.captured = Array(made.prefix(count))
      s.clickStack()
      try pill("strip-video-\(count)")
      s.closeTray()
    }
    // With the voice recording too, the strip has the picture keys.
    s.phase = .recording
    s.recordingLocked = true
    s.elapsed = 75
    for count in [2, 9] {
      s.captured = Array(made.prefix(count))
      s.clickStack()
      try pill("strip-voice-\(count)")
      s.closeTray()
    }
    try pill("peek-voice-and-screen")
  }
  @Test func theHighlightCircleInEveryState() throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    func pill(_ name: String, tip: WidgetTip? = nil) throws {
      try draw(Indicator(s: s, tip: tip), WidgetSize.of(s), name)
    }
    try pill("rest")
    s.widgetHovered = true
    try pill("open")
    for (tip, name) in [(WidgetTip.speech, "speech"), (.snap, "screen"), (.settings, "settings"), (.highlight, "highlight")] {
      try pill("tip-" + name, tip: tip)
    }
    s.shelf = Shelf(text: "Why is this bar so low?")
    try pill("open-held", tip: .highlight)
    s.shelf = nil
    s.widgetHovered = false
    for i in 0..<20 { s.meter.add(0.2 + 0.7 * abs(sin(Double(i)))) }
    s.phase = .recording
    s.elapsed = 7
    try pill("speech-held")
    s.highlightHeld = true
    try pill("speech-held-on")
    s.highlightHeld = false
    s.recordingLocked = true
    try pill("speech")
    s.highlightOn = true
    try pill("speech-on")
    s.snapState = .filming
    s.phase = .idle
    s.recordingLocked = false
    s.highlightOn = true
    s.snapSeconds = 64
    try pill("screen-on")
    s.highlightOn = false
    try pill("screen")
    let bulb = Image(systemName: "lightbulb").font(.system(size: 14, weight: .medium))
      .foregroundStyle(.white.opacity(0.85)).frame(width: 36, height: 36).background(night, in: Circle())
      .overlay(Circle().strokeBorder(.white.opacity(0.17)))
    try draw(bulb, NSSize(width: 36, height: 36), "bulb")
    try draw(
      HighlightHint(key: HighlightShortcut.standard.label).padding(6), NSSize(width: 200, height: 36),
      "hint")
    // The tip where it really comes up beside the arrow.
    let size = PointerHint.make(HighlightShortcut.standard.label)
    defer { size.close() }
    let canvas = CGSize(width: 200, height: 80), pointer = CGPoint(x: 30, y: 56)
    let place = HighlightNote.place(
      size.frame.size, pointer: pointer, screen: CGRect(origin: .zero, size: canvas))
    let arrow = NSCursor.arrow
    try draw(
      ZStack(alignment: .topLeading) {
        Color(white: 0.92)
        HighlightHint(key: HighlightShortcut.standard.label)
          .offset(x: place.minX, y: canvas.height - place.maxY)
        Image(nsImage: arrow.image)
          .offset(x: pointer.x - arrow.hotSpot.x, y: canvas.height - pointer.y - arrow.hotSpot.y)
      }.frame(width: canvas.width, height: canvas.height, alignment: .topLeading),
      NSSize(width: canvas.width, height: canvas.height), "hint-at-pointer")
  }
}
