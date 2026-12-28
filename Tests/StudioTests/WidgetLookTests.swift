import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// The panel's size in every state, and pictures of them when OPENSPEECH_VIEW_CAPTURES is set.
@MainActor struct WidgetLookTests {
  private func picture(_ width: Int, _ height: Int) -> CGImage {
    let c = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    func fill(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ rect: CGRect) {
      c.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
      c.fill(rect)
    }
    let w = CGFloat(width), h = CGFloat(height)
    fill(0.96, 0.97, 0.96, CGRect(x: 0, y: 0, width: w, height: h))
    fill(0.88, 0.9, 0.89, CGRect(x: 0, y: h * 0.88, width: w, height: h * 0.12))
    for (i, tall) in [0.5, 0.62, 0.7, 0.3, 0.66, 0.76, 0.58].enumerated() {
      let color: (CGFloat, CGFloat, CGFloat) = i == 3 ? (0.85, 0.47, 0.31) : (0.5, 0.65, 0.6)
      fill(
        color.0, color.1, color.2,
        CGRect(
          x: w * (0.08 + 0.125 * CGFloat(i)), y: h * 0.1, width: w * 0.09,
          height: h * CGFloat(tall)))
    }
    return c.makeImage()!
  }
  /// Draws the widget at the panel's exact size on grey, at twice the points, so clipping shows.
  private func capture(_ s: Studio, _ name: String, tip: WidgetTip? = nil) throws {
    guard let folder = ProcessInfo.processInfo.environment["OPENSPEECH_VIEW_CAPTURES"] else { return }
    let size = WidgetSize.of(s)
    let host = NSHostingView(
      rootView: ZStack {
        Color(white: 0.55)
        Indicator(s: s, tip: tip)
      }.environment(\.controlActiveState, .key))
    let window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    defer { window.close() }
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.15))
    let image = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    image.size = size
    host.cacheDisplay(in: host.bounds, to: image)
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try image.representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
  }
  private func size(
    _ s: Studio, _ width: CGFloat, _ height: CGFloat, _ at: SourceLocation = #_sourceLocation
  ) {
    let real = WidgetSize.of(s)
    #expect(real == NSSize(width: width, height: height), "is \(real)", sourceLocation: at)
  }

  @Test func theWidgetAtRestAndOpen() throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    size(s, 54, 20)
    try capture(s, "01-resting")
    s.widgetHovered = true
    size(s, 260, 74)
    try capture(s, "02-open")
    for (tip, name) in [
      (WidgetTip.speech, "speech"), (.magic, "magic"), (.snap, "snap"), (.settings, "settings"),
      (.feedback, "feedback"),
    ] {
      try capture(s, "03-tip-" + name, tip: tip)
    }
    s.library.preferences.snapOff = true
    s.library.preferences.agentOff = true
    try capture(s, "04-open-speech-only")
    s.library.preferences.snapOff = nil
    s.library.preferences.agentOff = nil
    s.showsQuickSettings = true
    size(s, max(260, QuickSettings.width + 6), QuickSettings.height + 48)
    try capture(s, "20-settings")
    s.widgetHovered = false
    size(s, max(260, QuickSettings.width + 6), QuickSettings.height + 48)
    s.learningAgent = true
    try capture(s, "21-settings-learning")
  }

  @Test func aHeldPrompt() throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    s.shelf = Shelf(text: "Why is this bar so low?")
    size(s, 44, 30)
    try capture(s, "05-held")
    s.widgetHovered = true
    size(s, 380, 74)
    try capture(s, "06-held-open")
    try capture(s, "06-held-open-magic-tip", tip: .magic)
    try capture(s, "06-held-open-feedback-tip", tip: .feedback)
    s.showsQuickSettings = true
    size(s, 380, QuickSettings.height + 48)
    try capture(s, "22-held-settings")
    s.receipt = ""
    s.showsQuickSettings = false
    s.widgetHovered = false
    s.shelf = Shelf(text: "Make this red", lost: true)
    s.shelfOpen = true
    try capture(s, "26-circle-without-picture")
  }

  @Test func theFeedbackBox() throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.openNote()
    size(b.s, 340, 105)
    try capture(b.s, "27-feedback")
    b.s.noteDraft = String(repeating: "Let me drag the pill to another side of the screen. ", count: 4)
    try capture(b.s, "28-feedback-long")
    b.s.noteDraft = String(repeating: "Let me drag the pill to another side of the screen. ", count: 20)
    size(b.s, 340, 190)
    try capture(b.s, "29-feedback-longest")
  }

  @Test func recordingLooksTheSameInEveryMode() throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    for i in 0..<20 { s.meter.add(0.2 + 0.7 * abs(sin(Double(i)))) }
    s.phase = .recording
    s.elapsed = 7
    let held = WidgetSize.of(s)
    try capture(s, "07-recording-speech-held")
    s.recordingLocked = true
    #expect(WidgetSize.of(s).width > held.width && WidgetSize.of(s).height == 42)
    try capture(s, "08-recording-speech")
    s.quietMicrophone = "MacBook Pro Microphone"
    #expect(WidgetSize.of(s).height == 80)
    try capture(s, "08-recording-quiet")
    s.quietMicrophone = nil
    let speech = WidgetSize.of(s).width
    s.agentTake = true
    #expect(WidgetSize.of(s).width == speech)
    s.circles = 2
    #expect(WidgetSize.of(s).width == speech + 36)
    try capture(s, "09-recording-magic")
    s.phase = .paused
    try capture(s, "10-paused")
    s.phase = .idle
    s.agentTake = false
    s.recordingLocked = false
    s.snapState = .filming
    s.snapSeconds = 64
    // No pause for a video, so it is narrower than speech by that button.
    #expect(WidgetSize.of(s).width == speech - 28)
    try capture(s, "11-filming")
    s.snapState = .saving
    size(s, 56, 42)
    try capture(s, "12-saving")
    s.snapState = .picking
    size(s, 54, 20)
    s.snapState = .off
  }

  @Test func wordsAndPrompts() throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    s.receipt = "Copied to clipboard"
    s.previewText = "Can you send me the numbers for Thursday?"
    size(s, 332, 90)
    try capture(s, "13-result-words")
    s.previewText = String(repeating: "Let's move the call to three and check the slow day. ", count: 5)
    size(s, 332, 144)
    try capture(s, "13-result-words-long")
    s.previewText = "Can you send me the numbers for Thursday?"
    s.adding = true
    size(s, 332, 131)
    try capture(s, "17-adding-words")
    s.adding = false
    s.working = true
    size(s, 332, 121)
    try capture(s, "18-working")
    s.working = false
    s.previewText = ""
    s.receipt = Studio.promptPasted
    let thumbnail = NSImage(cgImage: picture(400, 260), size: .zero)
    s.shownPrompt = Shelf(
      text: "Why is this bar [image 1] so much lower than [image 2]?",
      shots: (1...2).map {
        Shot(number: $0, url: b.folder, start: 0, end: 0, thumbnail: thumbnail)
      })
    // People see their own words. The markers are only for pasting.
    #expect(ResultBox.words(s) == "Why is this bar so much lower than?")
    size(s, 332, 153)
    try capture(s, "16-result-prompt")
  }

  @Test func snapsAndTheTrash() async throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    let image = picture(1200, 750)
    s.snapPicture = { _, _ in image }
    let snap = try await b.snapPicture()
    _ = await SnapPictures.load(snap)
    size(s, 332, 185)
    try capture(s, "14-result-snap")
    s.largeSnap = true
    size(s, 488, 399)
    try capture(s, "15-result-snap-large")
    s.largeSnap = false
    s.addWords()
    size(s, 332, 226)
    try capture(s, "17-adding-to-snap")
    s.closeWords()
    s.pinSnap(snap, true)
    try capture(s, "14-result-snap-pinned")

    s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { s.snapFilmRunning }
    s.finishSnap()
    try await b.until { s.shownSnap?.kind == .video }
    let video = try #require(s.shownSnap)
    SnapPictures.keep(picture(960, 600), for: video)
    size(s, 332, 185)
    try capture(s, "19-result-video")

    s.tossSnap(video)
    size(s, 220, 42)
    try capture(s, "23-tossed")
  }

  @Test func otherPills() throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    s.receipt = "Pasted"
    size(s, 96, 40)
    try capture(s, "24-pasted")
    s.receipt = ""
    s.pasting = true
    size(s, 130, 42)
    try capture(s, "25-pasting")
  }

  /// Real clicks on a panel nobody can see, so a view on top of a button would be noticed.
  @Test func clicksReachTheIcons() async throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    s.widgetHovered = true
    let panel = DockPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.alphaValue = 0
    panel.contentView = WidgetHost(rootView: Indicator(s: s))
    s.onHUD = { _ in
      panel.setFrame(NSRect(origin: NSPoint(x: -4000, y: -4000), size: WidgetSize.of(s)), display: true)
    }
    s.onHUD(true)
    panel.orderFrontRegardless()
    defer { panel.close() }
    func click(fromMiddle x: CGFloat, up y: CGFloat) async throws {
      panel.contentView?.layoutSubtreeIfNeeded()
      try await Task.sleep(nanoseconds: 80_000_000)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(NSEvent.mouseEvent(
          with: type, location: NSPoint(x: panel.frame.width / 2 + x, y: y), modifierFlags: [],
          timestamp: s.uptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
          clickCount: 1, pressure: 1))
        panel.sendEvent(event)
      }
      try await Task.sleep(nanoseconds: 80_000_000)
    }
    // Four icons of 40 points and the divider: the gear is last, Snap before it.
    try await click(fromMiddle: 60, up: 21)
    #expect(s.showsQuickSettings)
    try await click(fromMiddle: 60, up: 21)
    #expect(!s.showsQuickSettings)
    try await click(fromMiddle: 20, up: 21)
    #expect(s.snapState == .picking && b.picker.done != nil)
    b.picker.choose(SnapChoice(target: b.anywhere))
    try await b.until { s.shownSnap != nil }
    // Close is at the top right of the result card.
    try await click(
      fromMiddle: panel.frame.width / 2 - 26, up: panel.frame.height - 26)
    #expect(!s.showsResult)
  }

  @Test func theIconsReadAtEighteenPoints() throws {
    guard let folder = ProcessInfo.processInfo.environment["OPENSPEECH_VIEW_CAPTURES"] else { return }
    let view = HStack(spacing: 16) {
      ForEach(CaptureMode.allCases, id: \.self) { ModeIcon(mode: $0, size: 18) }
      TrayIcon()
      ForEach(CaptureMode.allCases, id: \.self) { ModeIcon(mode: $0, size: 72) }
      TrayIcon(size: 72)
    }.foregroundStyle(jade).padding(12).background(night)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    let image = try #require(renderer.cgImage)
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: folder).appendingPathComponent("00-icons.png"))
  }
}
