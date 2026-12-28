import AppKit

/// The round window with your face, over everything, which you can drag.
/// It is never in the video: the video draws you itself, where you left the bubble.
@MainActor final class FaceBubble {
  private var panel: NSPanel?
  var windows: [CGWindowID] {
    guard let panel, panel.windowNumber > 0 else { return [] }
    return [CGWindowID(panel.windowNumber)]
  }

  func show(_ shows: FaceBubbleShows?) -> CGWindowID? {
    guard let shows else {
      panel?.close()
      panel = nil
      return nil
    }
    let d = FaceLayout.diameter(in: shows.bounds.size, atLeast: FaceLayout.smallest)
    let frame = FaceLayout.frame(shows.spot, in: shows.bounds, diameter: d)
    let panel =
      self.panel
      ?? {
        let made = NSPanel(
          contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
          defer: false)
        made.isReleasedWhenClosed = false
        made.isOpaque = false
        made.backgroundColor = .clear
        made.hidesOnDeactivate = false
        made.canHide = false
        made.animationBehavior = .none
        made.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        return made
      }()
    self.panel = panel
    // Over the picker while picking, so it is seen that the camera is on.
    panel.level =
      shows.picking
      ? NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1) : .floating
    panel.ignoresMouseEvents = shows.picking
    panel.setFrame(frame, display: false)
    panel.contentView = FaceView(shows: shows, diameter: d)
    panel.orderFrontRegardless()
    return windows.first
  }
}

private final class FaceView: NSView {
  private let shows: FaceBubbleShows
  private var held: CGPoint?, last: FaceSpot?

  init(shows: FaceBubbleShows, diameter d: CGFloat) {
    self.shows = shows
    super.init(frame: CGRect(x: 0, y: 0, width: d, height: d))
    wantsLayer = true
    layer?.cornerRadius = d / 2
    layer?.masksToBounds = true
    layer?.backgroundColor = NSColor.black.cgColor
    layer?.borderWidth = 3
    layer?.borderColor = NSColor(srgbRed: 0.75, green: 0.94, blue: 0.78, alpha: 1).cgColor
    shows.preview.frame = bounds
    shows.preview.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
    layer?.addSublayer(shows.preview)
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
    setAccessibilityLabel("Your camera is on. Drag to move your picture.")
  }
  required init?(coder: NSCoder) { nil }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) { held = event.locationInWindow }
  override func mouseDragged(with event: NSEvent) {
    guard let held, let window else { return }
    let mouse = NSEvent.mouseLocation
    let origin = CGPoint(x: mouse.x - held.x, y: mouse.y - held.y)
    let d = bounds.width
    let spot = FaceLayout.spot(at: origin, in: shows.bounds, diameter: d)
    window.setFrameOrigin(FaceLayout.frame(spot, in: shows.bounds, diameter: d).origin)
    last = spot
    shows.moved(spot, false)
  }
  override func mouseUp(with event: NSEvent) {
    held = nil
    if let last { shows.moved(last, true) }
    last = nil
  }
}
