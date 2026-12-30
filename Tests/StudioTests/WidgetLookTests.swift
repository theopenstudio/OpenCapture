import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// The panel's size in every state, and pictures of them when OPENCAPTURE_VIEW_CAPTURES is set.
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
  func capture(
    _ s: Studio, _ name: String, tip: WidgetTip? = nil, scale: Int = 2, behind: Double = 0.55,
    appearance: NSAppearance.Name = .darkAqua
  ) throws {
    guard let folder = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] else { return }
    let size = WidgetSize.of(s)
    let host = NSHostingView(
      rootView: ZStack {
        Color(white: behind)
        Indicator(s: s, tip: tip)
      }.environment(\.controlActiveState, .key))
    let window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.appearance = NSAppearance(named: appearance)
    window.contentView = host
    defer { window.close() }
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(s.openingMicrophone ? 0.4 : 0.15))
    let image = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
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
    size(s, 50, 24)
    try capture(s, "01-resting")
    s.widgetHovered = true
    size(s, 260, 74)
    try capture(s, "02-open")
    for (tip, name) in [
      (WidgetTip.speech, "speech"), (.snap, "snap"), (.settings, "settings"),
      (.highlight, "highlight"),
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
    s.learningHighlight = true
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
    size(s, 460, 74)
    try capture(s, "06-held-open")
    try capture(s, "06-held-open-highlight-tip", tip: .highlight)
    s.showsQuickSettings = true
    size(s, 460, QuickSettings.height + 48)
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
    size(b.s, 340, 113)
    try capture(b.s, "27-feedback")
    b.s.noteDraft = String(repeating: "Let me drag the pill to another side of the screen. ", count: 4)
    try capture(b.s, "28-feedback-long")
    b.s.noteDraft = String(repeating: "Let me drag the pill to another side of the screen. ", count: 20)
    size(b.s, 340, 198)
    try capture(b.s, "29-feedback-longest")
    // In its own panel above a busy pill there is nothing to speak into.
    guard let folder = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] else { return }
    b.s.noteDraft = "The pill could be a little smaller."
    let size = NoteBox.size(b.s.noteDraft)
    let host = NSHostingView(
      rootView: ZStack {
        Color(white: 0.55)
        NoteAside(s: b.s)
      }.environment(\.controlActiveState, .key))
    host.frame = NSRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.contentView = host
    defer { window.close() }
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.15))
    let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: image)
    try image.representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: folder).appendingPathComponent("30-feedback-busy.png"))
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
    #expect(WidgetSize.of(s).width > held.width && WidgetSize.of(s).height == 48 + KeysLine.room)
    try capture(s, "08-recording-speech")
    // Starting takes the place of the line and the time, so nothing moves when they come.
    let running = WidgetSize.of(s)
    s.openingMicrophone = true
    #expect(WidgetSize.of(s) == running)
    try capture(s, "07-recording-starting")
    s.openingMicrophone = false
    s.quietMicrophone = "MacBook Pro Microphone"
    #expect(WidgetSize.of(s).height == 86 + KeysLine.room)
    try capture(s, "08-recording-quiet")
    s.quietMicrophone = nil
    let speech = WidgetSize.of(s).width
    // A held Magic Capture counts its circles. Hands-free it is a session, tested below.
    s.recordingLocked = false
    s.agentTake = true
    #expect(WidgetSize.of(s) == held)
    s.circles = 2
    #expect(WidgetSize.of(s).width == held.width + RecordingPill.chip(2) + RecordingPill.spacing)
    try capture(s, "09-recording-magic")
    s.agentTake = false
    s.recordingLocked = true
    s.phase = .paused
    try capture(s, "10-paused")
    s.phase = .idle
    s.recordingLocked = false
    s.snapState = .filming
    s.snapSeconds = 64
    s.filmSound = true
    s.filmVoice = FilmVoice(file: b.folder, started: 0)
    // Speech has pause and a camera, a video the camera alone.
    let video = speech - RecordingPill.button
    #expect(WidgetSize.of(s).width == video)
    try capture(s, "11-filming")
    s.previewNear = true
    s.filmPicture.image = snapImage(480, 270)
    size(s, video, 48 + FilmPreview.height + 6 + KeysLine.room)
    try capture(s, "11-filming-preview")
    s.previewNear = false
    s.filmPicture.image = nil
    s.filmVoice = nil
    s.snapState = .saving
    size(s, 56, 48)
    try capture(s, "12-saving")
    s.snapState = .picking
    size(s, 50, 24)
    s.snapState = .off
  }

  @Test func theWorkingSpace() async throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    for i in 0..<20 { s.meter.add(0.2 + 0.7 * abs(sin(Double(i)))) }
    s.phase = .recording
    s.agentTake = true
    s.highlight.whole = true
    s.recordingLocked = true
    s.elapsed = 4
    // With nothing captured there is no stack and no bar above the pill.
    #expect(!s.showsStack && WidgetSize.of(s).height == 48 + KeysLine.room)
    try capture(s, "40-session-empty")
    s.note("No window under the pointer")
    #expect(WidgetSize.of(s).height == 86 + KeysLine.room)
    try capture(s, "41-session-note")
    s.sessionNote = nil

    let kinds: [(Captured.Kind, Double)] = [
      (.area, 6), (.circle, 21), (.window, 48), (.circle, 75), (.area, 112), (.window, 150), (.screen, 221),
    ]
    let folder = b.folder.appendingPathComponent("made")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (i, (kind, start)) in kinds.enumerated() {
      let url = folder.appendingPathComponent("\(i + 1).png")
      try ScreenPicture.save(picture(i == 3 ? 700 : 1120, i == 2 ? 1100 : 700), to: url)
      var item = Captured(number: i + 1, kind: kind, start: start, url: url)
      if i == 5 { (item.video, item.length) = (true, 24) }
      s.captured.append(item)
      _ = await SnapPictures.load(Snap(url: url, kind: .picture, made: .distantPast))
    }
    s.elapsed = 252
    #expect(WidgetSize.of(s).height == 48 + KeysLine.room)
    try capture(s, "42-session-stack")
    let all = s.captured
    s.captured = Array(all.prefix(1))
    try capture(s, "42-session-stack-1")
    s.captured = Array(all.prefix(5))
    try capture(s, "42-session-stack-5")
    s.captured = all
    s.clickStack()
    size(s, 871, 228 + KeysLine.room)
    try capture(s, "42-session")
    s.picked = [3, 4, 5]
    s.largeCapture = 4
    size(s, 871, 620 + KeysLine.room)
    try capture(s, "43-session-large")
    s.largeCapture = 3
    try capture(s, "44-session-large-tall")
    s.largeCapture = nil
    s.picked = []
    // A video runs and a picture is on its way.
    s.snapState = .filming
    s.snapSeconds = 12
    s.captured[5].url = nil
    s.captured[6].url = nil
    let width = WidgetSize.recording(s).width
    try capture(s, "45-session-filming")
    s.closeTray()
    #expect(WidgetSize.of(s) == NSSize(width: width, height: 48 + FilmPreview.peek + KeysLine.room))
    try capture(s, "46-session-closed")
    s.note("No window under the pointer")
    #expect(WidgetSize.of(s).height == 86 + FilmPreview.peek + KeysLine.room)
    try capture(s, "46-session-closed-note")
    s.sessionNote = nil
    s.snapState = .off
    // There is always room for the eye, so the panel stays where it is when it comes and goes.
    #expect(WidgetSize.of(s).width == width)
    #expect(WidgetSize.shows(s) == .session)
    // Choosing on screen has the display to itself.
    s.snapState = .picking
    #expect(WidgetSize.shows(s) == .picking)
    s.snapState = .off
    s.quietMicrophone = "MacBook Pro Microphone"
    try capture(s, "47-session-quiet")
    s.phase = .idle
    #expect(WidgetSize.shows(s) != .session)
  }

  @Test func wordsAndPrompts() throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    s.receipt = "Copied to clipboard"
    s.previewText = "Can you send me the numbers for Thursday?"
    size(s, 374, 62)
    try capture(s, "13-result-words")
    s.openResult()
    size(s, 374, 120)
    try capture(s, "13-result-words-full")
    s.previewText = String(repeating: "Let's move the call to three and check the slow day. ", count: 5)
    size(s, 374, 174)
    try capture(s, "13-result-words-long-full")
    s.foldResult()
    size(s, 374, 62)
    try capture(s, "13-result-words-long")
    s.previewText = "Can you send me the numbers for Thursday?"
    s.adding = true
    size(s, 374, 161)
    try capture(s, "17-adding-words")
    s.adding = false
    s.working = true
    size(s, 374, 151)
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
    size(s, 374, 62)
    try capture(s, "16-result-prompt")
    s.openResult()
    size(s, 374, 183)
    try capture(s, "16-result-prompt-full")
  }

  @Test func snapsAndTheTrash() async throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    let image = picture(1200, 750)
    s.snapPicture = { _, _ in image }
    let snap = try await b.snapPicture()
    _ = await SnapPictures.load(snap)
    size(s, 374, 62)
    try capture(s, "14-result-snap")
    s.openResult()
    size(s, 374, 308)
    try capture(s, "14-result-snap-full")
    s.largeSnap = true
    size(s, 466, 390)
    try capture(s, "15-result-snap-large")
    s.largeSnap = false
    s.addWords()
    size(s, 374, 349)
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
    size(s, 374, 62)
    try capture(s, "19-result-video")
    s.openResult()
    size(s, 374, 308)
    try capture(s, "19-result-video-full")
    // What was said comes a moment later.
    try FilmNote.write(PointerLog().notes(from: 0), speech: true, video.url)
    s.filmWords.ready = { true }
    s.filmWords.hear = { _ in [] }
    let file = open(video.url.path, O_RDONLY)
    try FilmNote.write(
      FilmSpeech([.init("This button should be on the left, next to the search field, and the list can go.", 0, 4)]), file)
    close(file)
    size(s, 374, 353)
    try capture(s, "19-result-video-words-full")
    s.foldResult()
    size(s, 374, 62)
    try capture(s, "19-result-video-words")

    s.tossSnap(video)
    size(s, 374, 62)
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
    size(s, 130, 48)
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
    // Four icons of 40 points and the divider: Speech, Screen, Feedback, and the gear is last.
    try await click(fromMiddle: 20, up: 21)
    #expect(s.noting && WidgetSize.shows(s) == .note)
    s.closeNote()
    s.widgetHovered = true
    s.onHUD(true)
    try await click(fromMiddle: 60, up: 21)
    #expect(s.showsQuickSettings)
    try await click(fromMiddle: 60, up: 21)
    #expect(!s.showsQuickSettings)
    // Screen records the display under the pointer at once, without asking what.
    try await click(fromMiddle: -20, up: 21)
    try await b.until { s.snapFilmRunning }
    #expect(s.snapState == .filming && b.picker.done == nil && !s.highlightOn)
    if case .screen = try #require(b.film.target) {} else { Issue.record("Not a whole display") }
    s.finishSnap()
    try await b.until { s.shownSnap != nil }
    // The light button is at the same place in the slim card and in the full one.
    for full in [false, true] {
      if full { s.openResult() }
      s.receipt = "Saved"
      try await click(fromMiddle: panel.frame.width / 2 - 38, up: 31)
      #expect(s.receipt == "Copied" && s.showsFullResult == full)
    }
    // Close is at the top right of the result card.
    try await click(
      fromMiddle: panel.frame.width / 2 - 26, up: panel.frame.height - 26)
    #expect(!s.showsResult)
  }

  /// With a held prompt the icons sit to the right, and the last of them and the circle still fit.
  @Test func thePillWithAHeldPromptFits() async throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    s.shelf = Shelf(text: "Waiting")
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
    func click(fromMiddle x: CGFloat) async throws {
      panel.contentView?.layoutSubtreeIfNeeded()
      try await Task.sleep(nanoseconds: 80_000_000)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(NSEvent.mouseEvent(
          with: type, location: NSPoint(x: panel.frame.width / 2 + x, y: 21), modifierFlags: [],
          timestamp: s.uptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
          clickCount: 1, pressure: 1))
        panel.sendEvent(event)
      }
      try await Task.sleep(nanoseconds: 80_000_000)
    }
    // The circle, the last thing on the right. Without models it only says so.
    try await click(fromMiddle: 208)
    #expect(s.receipt == "Open Settings to prepare models")
    s.receipt = ""
    s.widgetHovered = true
    s.onHUD(true)
    try await click(fromMiddle: 161)
    #expect(s.showsQuickSettings)
    s.showsQuickSettings = false
    s.onHUD(true)
    try await click(fromMiddle: 121)
    #expect(s.noting && WidgetSize.shows(s) == .note)
  }

  /// A real click where the pill puts Cancel, held, hands-free and paused.
  @Test func cancelIsWhereThePillPutsIt() async throws {
    for (locked, paused) in [(false, false), (true, false), (true, true)] {
      let b = SnapBench()
      defer { b.end() }
      let s = b.s
      try Files.dir(b.folder.appendingPathComponent("Temporary"))
      s.recorder.fixtureInput = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Verification/Audio/dictation-1.wav")
      s.ready = true
      s.gesture(.start)
      if locked { s.gesture(.lock) }
      if paused { s.act(.pause) }
      #expect(s.phase == (paused ? .paused : .recording) && s.recordingLocked == locked)
      let size = WidgetSize.of(s)
      let panel = DockPanel(
        contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
      panel.isReleasedWhenClosed = false
      panel.alphaValue = 0
      panel.contentView = WidgetHost(rootView: Indicator(s: s))
      panel.orderFrontRegardless()
      defer { panel.close() }
      panel.contentView?.layoutSubtreeIfNeeded()
      try await Task.sleep(nanoseconds: 80_000_000)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        let event = try #require(NSEvent.mouseEvent(
          with: type,
          location: NSPoint(
            x: (size.width - RecordingPill.width(s)) / 2 + RecordingPill.cancelCenter(s),
            y: (size.height + s.keysLineRoom) / 2), modifierFlags: [], timestamp: s.uptime,
          windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        panel.sendEvent(event)
      }
      // On a busy Mac the take can be long enough to be asked about first.
      try await b.until { s.cancelling || s.receipt == "Cancelled" }
      s.discard()
    }
  }
  /// Slim, full and back. The foot stays where it was, so nothing moves under the pointer.
  @Test func theCardOpensAndFolds() async throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    var sizes = [NSSize]()
    let snap = try await b.snapPicture()
    _ = await SnapPictures.load(snap)
    s.onHUD = { _ in sizes.append(WidgetSize.of(s)) }
    s.openResult()
    let full = WidgetSize.of(s)
    #expect(s.showsFullResult && full.width == SlimBox.panel.width && full.height > 200)
    #expect(ResultBox.foot == SlimBox.height)
    // The large picture folds with the card.
    s.largeSnap = true
    s.foldResult()
    #expect(!s.showsFullResult && !s.largeSnap && WidgetSize.of(s) == SlimBox.panel)
    #expect(sizes.first == full && sizes.last == SlimBox.panel)
    // It stays open for typing, wherever the pointer is.
    s.addWords()
    s.foldResult()
    #expect(s.showsFullResult)
    s.closeWords()
    #expect(!s.showsFullResult)
    // The time stands still under the pointer, slim or full.
    for open in [false, true] {
      if open { s.openResult() }
      s.widgetHovered = true
      (s.previewFraction, s.receiptUntil) = (0.5, s.uptime - 1)
      s.tick(interactive: false)
      #expect(s.showsResult && abs(s.previewFraction - 0.5) < 0.01)
      s.widgetHovered = false
    }
    s.receiptUntil = s.uptime - 1
    s.tick(interactive: false)
    #expect(!s.showsResult && !s.fullResult)
    // The next one starts slim again.
    s.show(snap, "Copied")
    #expect(WidgetSize.of(s) == SlimBox.panel)
    // A press, as VoiceOver does it, has no pointer to wait for and leaves more time.
    s.openResult(byHand: true)
    #expect(s.showsFullResult && s.receiptUntil - s.uptime > 15)
    // The card with Undo waits for the pointer too.
    s.tossSnap(snap)
    s.widgetHovered = true
    s.receiptUntil = s.uptime - 1
    s.tick(interactive: false)
    #expect(s.receipt == Studio.tossed && WidgetSize.shows(s) == .tossed)
    s.widgetHovered = false
    s.undoToss()
    #expect(s.shownSnap != nil && !s.showsFullResult)
  }
  /// The widget is dark in a light window too.
  @Test func theWidgetStaysDark() throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.receipt = "Copied to clipboard"
    b.s.previewText = "Can you send me the numbers for Thursday?"
    let host = NSHostingView(rootView: Indicator(s: b.s)), size = WidgetSize.of(b.s)
    let window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = host
    defer { window.close() }
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: image)
    let scale = CGFloat(image.pixelsWide) / size.width
    func light(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
      image.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB)?.brightnessComponent ?? 0.5
    }
    #expect(light(8, 31) < 0.15)
    // The edge of the light button.
    #expect(light(size.width - 17, 31) > 0.85)
  }

  /// The eyes are wider than high, and only a square place makes them smaller.
  @Test func theEyesAreWiderThanHigh() {
    let bar = ModeIcon(mode: .snap).frame
    #expect(bar.width == 27 && abs(bar.height - 19.3) < 0.05)
    #expect(ModeIcon(mode: .snap, size: 18, square: true).frame.width == 18)
    #expect(ModeIcon(mode: .speech).frame == CGSize(width: 18, height: 18))
  }
  @Test func theIconsReadAtEighteenPoints() throws {
    guard let folder = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] else { return }
    let view = HStack(spacing: 16) {
      ForEach(CaptureMode.allCases, id: \.self) { ModeIcon(mode: $0, size: 18) }
      TrayIcon()
      ForEach(CaptureMode.allCases, id: \.self) { ModeIcon(mode: $0, size: 72) }
      TrayIcon(size: 72)
      ModeIcon(mode: .snap, size: 18, closed: true)
      ModeIcon(mode: .snap, size: 72, closed: true)
      ModeIcon(mode: .snap, size: 18, square: true)
    }.foregroundStyle(.white).padding(12).background(night)
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    let image = try #require(renderer.cgImage)
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: folder).appendingPathComponent("00-icons.png"))
  }
  /// The open bar at normal and large size with a name and its keys over it, and every tooltip
  /// shape. For looking at.
  @Test func theBarAndItsTooltips() throws {
    guard let folder = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] else { return }
    let b = SnapBench()
    defer { b.end() }
    b.s.widgetHovered = true
    try capture(b.s, "00-bar-normal", tip: .speech)
    try capture(b.s, "00-bar-large", tip: .speech, scale: 6)
    try capture(b.s, "00-bar-on-light", tip: .snap, behind: 0.96, appearance: .aqua)
    try capture(b.s, "00-bar-on-dark", tip: .snap, behind: 0.08)
    let tips = HStack(spacing: 10) {
      TipView(tip: Tip("Screen", keys: "⇧⌘2"))
      TipView(tip: Tip("Highlight", keys: "⌃", hold: true))
      TipView(tip: "Settings")
    }.padding(12).background(Color(white: 0.55))
    let renderer = ImageRenderer(content: tips)
    renderer.scale = 4
    let image = try #require(renderer.cgImage)
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: folder).appendingPathComponent("00-tips.png"))
  }
}
