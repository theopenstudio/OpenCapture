import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// Pictures of the first seconds of a recording, over a made-up desktop, when
/// OPENCAPTURE_VIEW_CAPTURES is set.
@MainActor struct AreaLookTests {
  private let size = NSSize(width: 1280, height: 800)
  private let window = CGRect(x: 150, y: 170, width: 560, height: 420)

  /// Nobody's screen: a menu bar, two windows and a dock.
  private struct Desk: View {
    let window: CGRect
    private func box(_ rect: CGRect, _ shade: Double) -> some View {
      VStack(alignment: .leading, spacing: 9) {
        HStack(spacing: 6) { ForEach(0..<3, id: \.self) { _ in Circle().fill(.white.opacity(0.25)).frame(width: 10) } }
        ForEach(0..<9, id: \.self) { n in
          Capsule().fill(.white.opacity(0.13)).frame(width: rect.width * [0.7, 0.5, 0.62, 0.4, 0.75, 0.55, 0.3, 0.66, 0.48][n], height: 9)
        }
        Spacer(minLength: 0)
      }.padding(14).frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .background(Color(white: shade), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.12)))
        .position(x: rect.midX, y: 800 - rect.midY)
    }
    var body: some View {
      ZStack {
        LinearGradient(
          colors: [Color(red: 0.13, green: 0.2, blue: 0.28), Color(red: 0.2, green: 0.15, blue: 0.27)],
          startPoint: .topLeading, endPoint: .bottomTrailing)
        box(CGRect(x: 610, y: 120, width: 520, height: 500), 0.16)
        box(window, 0.11)
        Color.black.opacity(0.35).frame(height: 24).position(x: 640, y: 12)
        RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.13)).frame(width: 520, height: 54)
          .position(x: 640, y: 766)
      }.frame(width: 1280, height: 800)
    }
  }
  /// `over` is drawn on the desktop. Layers too, which a view's own drawing leaves out.
  private func picture(_ name: String, _ over: (NSView, NSRect)...) throws {
    guard let folder = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] else { return }
    let desk = NSHostingView(rootView: Desk(window: window))
    let host = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size), styleMask: [.borderless],
      backing: .buffered, defer: false)
    host.isReleasedWhenClosed = false
    host.alphaValue = 0
    host.appearance = NSAppearance(named: .darkAqua)
    host.contentView = desk
    defer { host.close() }
    desk.frame = NSRect(origin: .zero, size: size)
    desk.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.15))
    func bitmap(_ size: NSSize) throws -> NSBitmapImageRep {
      let image = try #require(
        NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      image.size = size
      return image
    }
    let image = try bitmap(size)
    desk.cacheDisplay(in: desk.bounds, to: image)
    let context = try #require(NSGraphicsContext(bitmapImageRep: image))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    for (view, place) in over {
      view.frame.size = place.size
      view.layoutSubtreeIfNeeded()
      context.cgContext.saveGState()
      context.cgContext.translateBy(x: place.minX, y: place.minY)
      if let glow = view as? GlowView { glow.layer?.render(in: context.cgContext) } else {
        let own = try bitmap(place.size)
        view.cacheDisplay(in: view.bounds, to: own)
        own.draw(
          in: NSRect(origin: .zero, size: place.size), from: .zero, operation: .sourceOver, fraction: 1,
          respectFlipped: false, hints: nil)
      }
      context.cgContext.restoreGState()
    }
    NSGraphicsContext.restoreGraphicsState()
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try image.representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
  }

  @Test func theFirstSecondsAndTheGlow() throws {
    _ = NSApplication.shared
    let screen = PretendScreen(71, CGRect(origin: .zero, size: size)), layer = AreaLayer(unseen: true)
    let all = CGRect(origin: .zero, size: size)
    layer.list = { [window] in [SnapWindow(id: 5, rect: window)] }
    func glow(_ shows: GlowShows) -> (NSView, NSRect) {
      let view = GlowView()
      view.show(shows, fades: false)
      return (view, shows.whole ? shows.frame : shows.frame.insetBy(dx: -GlowView.outside, dy: -GlowView.outside))
    }
    layer.ask(on: screen, still: true) { _ in }
    let view = try #require(layer.view), whole = glow(GlowShows(frame: all, whole: true))
    try picture("area-1-nothing-chosen", (view, all), whole)
    view.point(at: CGPoint(x: 400, y: 400))
    #expect(view.lit?.id == 5)
    try picture("area-2-over-a-window", (view, all), whole)
    view.press(at: CGPoint(x: 330, y: 610))
    view.point(at: CGPoint(x: 960, y: 260))
    try picture("area-3-dragging", (view, all), whole)
    layer.close()
    try picture("glow-1-screen", whole)
    try picture("glow-2-area", glow(GlowShows(frame: CGRect(x: 330, y: 260, width: 630, height: 350), whole: false)))
    try picture("glow-3-window", glow(GlowShows(frame: window, whole: false)))
    try picture("glow-4-paused", glow(GlowShows(frame: window, whole: false, dim: true)))
  }
}
