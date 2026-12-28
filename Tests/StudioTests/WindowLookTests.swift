import AVFoundation
import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// Pictures of the window with made-up captures in it, saved when OPENCAPTURE_VIEW_CAPTURES is a folder.
@MainActor enum WindowScene {
  /// Early afternoon today, so the day has something before and after now.
  static let now = Calendar.current.date(bySettingHour: 14, minute: 20, second: 0, of: Date())!
  static func at(_ hour: Int, _ minute: Int, day: Int = 0) -> Date {
    let date = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: now)!
    return Calendar.current.date(byAdding: .day, value: -day, to: date)!
  }
  static func entry(_ text: String, _ app: String, _ seconds: Double, _ date: Date) -> Entry {
    var e = Entry(
      raw: text, clean: text, model: "Utter", mode: .light, profile: .standard, application: app,
      seconds: seconds, asrSeconds: 0.2, cleanSeconds: 0.4, dictionary: [], instruction: "")
    e.date = date
    return e
  }
  /// A simple page with a title, a chart and a few lines.
  static func page(_ title: String, hue: Double, wide: Int = 900, high: Int = 580) -> CGImage {
    let c = CGContext(
      data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let w = CGFloat(wide), h = CGFloat(high)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    NSColor(hue: hue, saturation: 0.05, brightness: 0.98, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
    for i in 0..<7 {
      NSColor(hue: hue, saturation: 0.45, brightness: i == 4 ? 0.55 : 0.8, alpha: 1).setFill()
      let tall = h * (0.2 + 0.35 * abs(sin(Double(i) * 1.3 + hue * 9)))
      NSBezierPath(
        roundedRect: NSRect(x: w * (0.07 + 0.125 * CGFloat(i)), y: h * 0.1, width: w * 0.09, height: tall),
        xRadius: 8, yRadius: 8).fill()
    }
    (title as NSString).draw(
      at: NSPoint(x: w * 0.07, y: h * 0.78),
      withAttributes: [.font: NSFont.systemFont(ofSize: h * 0.1, weight: .bold), .foregroundColor: NSColor.black])
    NSGraphicsContext.restoreGraphicsState()
    return c.makeImage()!
  }
  static func snap(_ s: Studio, _ image: CGImage, _ date: Date) throws -> Snap {
    let url = try s.snaps.newFile(.picture, now: date)
    try ScreenPicture.save(image, to: url)
    try FileManager.default.setAttributes([.creationDate: date], ofItemAtPath: url.path)
    return try s.snaps.added(url)
  }
  static func prompt(_ s: Studio, _ text: String, _ hues: [Double], _ date: Date) throws -> Shelf {
    let folder = try s.shelfFolder.make()
    let shots = try hues.enumerated().map { index, hue in
      let url = folder.appendingPathComponent("\(index + 1).png")
      try ScreenPicture.save(page("Chart \(index + 1)", hue: hue), to: url)
      return Shot(number: index + 1, url: url, start: 0, end: 1, thumbnail: nil)
    }
    var shelf = Shelf(text: text, shots: shots)
    (shelf.made, shelf.folder) = (date, folder)
    try s.prompts.keep(shelf)
    return shelf
  }
  static func draft(_ s: Studio, _ kind: Draft.Kind, _ reason: Draft.Reason, _ seconds: Double, _ date: Date) throws {
    let url = s.root.appendingPathComponent(UUID().uuidString + ".wav")
    let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
    let count = AVAudioFrameCount(16000 * 4)
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)!
    buffer.frameLength = count
    for i in 0..<Int(count) {
      let loud = Float(0.02 + 0.3 * abs(sin(Double(i) / 5200)) * abs(sin(Double(i) / 1700)))
      buffer.floatChannelData![0][i] = loud * sin(Float(i) * 0.09)
    }
    try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    try s.drafts.add(Draft(kind: kind, reason: reason, made: date, seconds: seconds), moving: url)
  }
  /// A day of work, with something waiting.
  static func fill(_ s: Studio) throws {
    (s.ready, s.mic, s.access, s.keysReady, s.screen) = (true, true, true, true, true)
    s.microphoneName = { "MacBook Pro Microphone" }
    s.library.entries = [
      entry("Can you send me the numbers for Thursday? I want to look at them before the call.", "Mail", 14, at(13, 38)),
      entry("Let’s move the call to three.", "Messages", 5, at(12, 21)),
      entry("Notes from the visit. The north gate is broken, and the sign at the trailhead still shows the old hours. Both should be fixed before the weekend, because that is when most people come.", "Notes", 96, at(11, 2)),
      entry("Thanks, that works for me.", "Slack", 4, at(9, 48)),
      entry("Remind me to check why Tuesday was so slow, and whether the new prices had anything to do with it.", "Notes", 22, at(9, 12)),
      entry("The plan for the week is to finish the map and send it to the printer.", "Mail", 18, at(16, 5, day: 1)),
      entry("Please add the parking lot to the map.", "Messages", 7, at(10, 30, day: 1)),
    ].sorted { $0.date > $1.date }
    for (title, hue, date) in [
      ("Quarterly revenue", 0.4, at(14, 6)), ("Trail map", 0.3, at(11, 31)), ("Visitors by day", 0.6, at(11, 36)),
      ("Opening hours", 0.1, at(8, 40)), ("Parking", 0.55, at(15, 20, day: 1)),
    ] { _ = try snap(s, page(title, hue: hue), date) }
    _ = try prompt(s, "Why is this bar [image 1] so much lower than the others?", [0.4, 0.62], at(12, 54))
    _ = try prompt(s, "Move the sign [image 1] next to the gate.", [0.1], at(10, 20))
    var held = try prompt(s, "Use the colors of this map [image 1] for the chart [image 2].", [0.3, 0.5, 0.7], at(14, 12))
    held.pasted = false
    s.shelf = held
    try draft(s, .speech, .cancelled, 134, at(11, 20))
    s.snaps.reload()
    s.prompts.reload()
  }
  static func save(
    _ view: some View, _ name: String, _ size: NSSize = NSSize(width: 1180, height: 784), wait: Double = 0.5
  ) async throws {
    guard let folder = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] else { return }
    let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key))
    host.frame = NSRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.close() }
    try await Task.sleep(nanoseconds: UInt64(wait * 1e9))
    host.layoutSubtreeIfNeeded()
    let rep = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    rep.size = size
    host.cacheDisplay(in: host.bounds, to: rep)
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try rep.representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
  }
}

@MainActor struct WindowLookTests {
  private static let small = NSSize(width: 790, height: 545)
  private func home(_ s: Studio) -> some View { StudioView(s: s, homeNow: WindowScene.now) }

  /// The page reaches under the title bar, so a click there has to arrive at the search bar.
  @Test func searchInTheTitleBarCanBeClickedAndTheLightsAreNextToTheName() async throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    (s.ready, s.mic, s.access, s.keysReady) = (true, true, true, true)
    let window = StudioWindow(studio: s)
    defer { window.close() }
    window.layoutIfNeeded()
    try await Task.sleep(nanoseconds: 200_000_000)
    let frame = try #require(window.contentView?.superview), page = try #require(window.contentView)
    let high = frame.bounds.height
    #expect(page.frame.height == high)
    for x in [frame.bounds.midX - 150, frame.bounds.midX, frame.bounds.midX + 150] {
      let hit = try #require(frame.hitTest(NSPoint(x: x, y: high - StudioView.bar / 2)))
      #expect(hit.isDescendant(of: page), "\(hit)")
    }
    for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
      let light = try #require(window.standardWindowButton(kind))
      let place = light.convert(light.bounds, to: frame)
      #expect(abs(high - place.midY - StudioView.bar / 2) <= 4, "\(high - place.midY)")
      #expect(place.maxX < 86)
    }
  }
  @Test func theWindowTakesTheChosenLook() async throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    let window = StudioWindow(studio: s)
    defer { window.close() }
    // SwiftUI has a say in it too, a moment later.
    func settled() async throws -> NSAppearance.Name? {
      window.layoutIfNeeded()
      try await Task.sleep(nanoseconds: 150_000_000)
      return window.appearance?.name
    }
    #expect(try await settled() == .darkAqua)
    s.library.preferences.appearance = .light
    #expect(try await settled() == .aqua)
    s.library.preferences.appearance = .mac
    #expect(try await settled() == nil)
    s.library.preferences.appearance = .dark
    #expect(try await settled() == .darkAqua)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func homePictures() async throws {
    let empty = SnapBench()
    defer { empty.end() }
    try await WindowScene.save(home(empty.s), "home-first-start")
    let b = SnapBench(), s = b.s
    defer { b.end() }
    try WindowScene.fill(s)
    try await WindowScene.save(home(s), "home", wait: 1)
    try await WindowScene.save(home(s), "home-smallest", Self.small)
    try await WindowScene.save(home(s), "home-default", NSSize(width: 930, height: 720))
    s.library.preferences.appearance = .light
    try await WindowScene.save(home(s), "home-light")
    s.library.preferences.appearance = nil
    try await WindowScene.save(StudioView(s: s, searching: true, homeNow: WindowScene.now), "search")
    try await WindowScene.save(
      SearchPanel(s: s, open: .constant(true), query: "map").padding(40).background(paper)
        .foregroundStyle(ink).environment(\.colorScheme, .dark), "search-map", NSSize(width: 600, height: 520))
    for i in 0..<20 { s.meter.add(0.2 + 0.7 * abs(sin(Double(i)))) }
    s.phase = .recording
    s.elapsed = 72
    try await WindowScene.save(home(s), "home-recording")
    s.phase = .idle
  }
  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func pagePictures() async throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    try WindowScene.fill(s)
    // The Drive shows a tall and a wide picture whole.
    for (title, w, h, minute) in [("Phone", 600.0, 1300.0, 20), ("Toolbar", 1800, 300, 21)] {
      let image = NSImage(size: NSSize(width: w, height: h), flipped: false) { box in
        NSColor.white.setFill()
        box.fill()
        NSColor.systemTeal.setStroke()
        let edge = NSBezierPath(rect: box.insetBy(dx: 20, dy: 20))
        edge.lineWidth = 20
        edge.stroke()
        (title as NSString).draw(at: NSPoint(x: 60, y: h / 2), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 100)])
        return true
      }
      _ = try WindowScene.snap(
        s, try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil)), WindowScene.at(14, minute))
    }
    for page in Page.allCases where page != .desk {
      s.page = page
      try await WindowScene.save(StudioView(s: s), "page-" + page.rawValue.lowercased())
    }
  }
}
