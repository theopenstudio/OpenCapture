import AppKit
import DictationCore
import SwiftUI

/// What the glow goes around.
struct GlowShows: Equatable {
  /// In macOS's own places.
  var frame: CGRect
  /// The edges of a display, seen from inside. An area or a window has it around itself.
  var whole: Bool
  /// Nothing is recorded for a moment.
  var dim = false
}

/// A red glow around what is being recorded, with the meaning of the red line in the pill.
extension Studio {
  var glows: Bool { library.preferences.filmGlow ?? true }
  private var wantedGlow: GlowShows? {
    guard glows, !replacingArea else { return nil }
    if snapState == .filming, let target = filmed?.target {
      switch target {
      case .screen(let screen): return GlowShows(frame: screen.frame, whole: true)
      case .area(let area, _): return GlowShows(frame: area, whole: false)
      // Off the screen, as in the Dock, there is nothing to go around.
      case .window(let id, _): return windowPlace(id).map { GlowShows(frame: $0, whole: false) }
      }
    }
    // The eyes rest in a pause. The glow waits with them, where it was.
    guard speaking, eyesWaiting?.asks == false, var shown = glow else { return nil }
    shown.dim = true
    return shown
  }
  func syncGlow() {
    syncAreaSwitch()
    let wanted = wantedGlow
    guard wanted != glow else { return }
    glow = wanted
    onGlow(wanted)
  }
}

/// A window of its own that is never in a picture or a video and takes no clicks. All of it is drawn
/// once: macOS puts it together with the rest of the screen, and OpenCapture does nothing for a frame.
@MainActor final class RecordingGlow {
  private(set) var panel: NSPanel?
  private let unseen: Bool
  init(unseen: Bool = false) { self.unseen = unseen }
  var windows: [CGWindowID] { [panel?.captureID].compactMap { $0 } }
  var view: GlowView? { panel?.contentView as? GlowView }

  func show(_ shows: GlowShows?, still: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
    guard let shows else {
      // At once: what is not recorded must not look as if it is.
      panel?.orderOut(nil)
      panel?.close()
      panel = nil
      return
    }
    let new = panel == nil, panel = panel ?? make()
    self.panel = panel
    // The Dock and the menu bar are recorded too. Around a window it stays under the widget.
    panel.level = shows.whole ? .statusBar : NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 2)
    let frame = shows.whole ? shows.frame : shows.frame.insetBy(dx: -GlowView.outside, dy: -GlowView.outside)
    if panel.frame != frame { panel.setFrame(frame, display: false) }
    view?.show(shows, fades: !new && !still)
    guard new, !unseen else { return }
    panel.orderFrontRegardless()
    if !still { view?.appear() }
  }
  private func make() -> NSPanel {
    let panel = GlowPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.canHide = false
    panel.ignoresMouseEvents = true
    panel.animationBehavior = .none
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.contentView = GlowView()
    return panel
  }
}

private final class GlowPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  /// Part of it may lie outside the display, next to an area at its edge.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Four narrow strips along the edges, never the middle. They show parts of one small picture whose
/// middle is stretched, so any size costs the same.
final class GlowView: NSView {
  /// How deep it goes into a display, and how far around an area.
  static let inside: CGFloat = 26, outside: CGFloat = 16
  private var strips = [(clip: CALayer, ring: CALayer)]()
  private(set) var shows: GlowShows?
  private let root = CALayer()

  init() {
    super.init(frame: .zero)
    layer = root
    wantsLayer = true
    for _ in 0..<4 {
      let clip = CALayer(), ring = CALayer()
      clip.masksToBounds = true
      ring.contentsScale = 2
      ring.contentsCenter = CGRect(x: 0.5, y: 0.5, width: 0, height: 0)
      clip.addSublayer(ring)
      root.addSublayer(clip)
      strips.append((clip, ring))
    }
    setAccessibilityElement(false)
  }
  required init?(coder: NSCoder) { nil }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func show(_ shows: GlowShows, fades: Bool) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if self.shows?.whole != shows.whole {
      for strip in strips { strip.ring.contents = shows.whole ? Self.edge : Self.around }
    }
    if let old = self.shows, old.dim != shows.dim, fades {
      let fade = CABasicAnimation(keyPath: "opacity")
      (fade.fromValue, fade.duration) = (root.opacity, 0.2)
      root.add(fade, forKey: "dim")
    }
    root.opacity = shows.dim ? 0.35 : 1
    self.shows = shows
    CATransaction.commit()
    needsLayout = true
  }
  func appear() {
    let fade = CABasicAnimation(keyPath: "opacity")
    (fade.fromValue, fade.duration) = (0, 0.2)
    root.add(fade, forKey: "appear")
  }
  override func layout() {
    super.layout()
    let all = bounds, d = shows?.whole == false ? Self.outside + 4 : Self.inside
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let side = max(0, all.height - d * 2)
    let places = [
      CGRect(x: 0, y: 0, width: all.width, height: min(d, all.height)),
      CGRect(x: 0, y: all.height - d, width: all.width, height: d),
      CGRect(x: 0, y: d, width: d, height: side), CGRect(x: all.width - d, y: d, width: d, height: side),
    ]
    for (strip, place) in zip(strips, places) {
      strip.clip.frame = place
      strip.ring.frame = CGRect(x: -place.minX, y: -place.minY, width: all.width, height: all.height)
    }
    CATransaction.commit()
  }

  /// A thin bright line at the very edge, then a glow that is gone within a finger's width.
  private static let edge = picture(corner: 14) { depth in
    let left = max(0, 1 - max(0, depth) / inside)
    return max(0.95 * min(1, max(0, (4 - depth) / 2)), 0.55 * left * left * left)
  }
  /// The line lies on the edge of the area, and the glow goes away from it, so nothing in it is tinted.
  private static let around = picture(corner: outside + 6) { depth in
    let from = depth - outside, left = max(0, 1 + min(0, from) / outside)
    let line = max(0, 1 - max(0, abs(from + 0.5) - 1) / 1)
    return max(0.95 * line, from > 0 ? 0 : 0.6 * left * left)
  }

  /// How strong it is at a distance from the outer edge, in points. Drawn once, at twice the points.
  private static func picture(corner: CGFloat, _ strength: (CGFloat) -> CGFloat) -> CGImage? {
    let half = Int(max(inside, outside) + corner) * 2, side = half * 2
    let red = NSColor(cancelRed).usingColorSpace(.sRGB) ?? .red
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    for y in 0..<side {
      for x in 0..<side {
        let across = CGFloat(min(x, side - 1 - x)) / 2 + 0.25, up = CGFloat(min(y, side - 1 - y)) / 2 + 0.25
        let cx = corner - across, cy = corner - up
        let depth = cx > 0 && cy > 0 ? corner - (cx * cx + cy * cy).squareRoot() : min(across, up)
        let alpha = min(1, max(0, strength(depth))), at = (y * side + x) * 4
        for (n, part) in [red.redComponent, red.greenComponent, red.blueComponent].enumerated() {
          pixels[at + n] = UInt8((255 * part * alpha).rounded())
        }
        pixels[at + 3] = UInt8((255 * alpha).rounded())
      }
    }
    return pixels.withUnsafeMutableBytes {
      CGContext(
        data: $0.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      )?.makeImage()
    }
  }
}
