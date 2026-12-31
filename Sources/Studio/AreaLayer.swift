import AppKit
import DictationCore

/// What a press on the layer of a new screen recording chose.
enum AreaChoice { case area(CGRect), window(CGWindowID), whole }

/// Asks, on the display that is already being recorded, whether only a part of it is wanted.
@MainActor protocol AreaChoosing: AnyObject {
  /// `done` is called once, for the first press. Not when `close` comes first.
  func ask(on screen: NSScreen, still: Bool, done: @escaping @MainActor (AreaChoice) -> Void)
  func replace(on screens: [NSScreen], done: @escaping @MainActor (AreaChoice, NSScreen) -> Void)
  func close()
  /// The mouse is down, so a choice is being made.
  var isPressed: Bool { get }
  var windows: [CGWindowID] { get }
}

/// The light layer over the display in the first seconds of a recording. It takes one press of the
/// mouse and nothing else: the keyboard stays with the app in front.
@MainActor final class AreaLayer: AreaChoosing {
  static let words = "Recording this screen. Drag for an area, click a window."
  /// Tests keep it unseen.
  private let unseen: Bool
  var list: () -> [SnapWindow] = { SnapWindow.all() }
  private(set) var panels: [NSPanel] = []
  var panel: NSPanel? { panels.first }
  var view: AreaView? { panel?.contentView as? AreaView }
  private var replacement: (@MainActor (AreaChoice, NSScreen) -> Void)?
  private var done: (@MainActor (AreaChoice) -> Void)?
  private var outside: Any?, listed: (windows: [SnapWindow], at: Date) = ([], .distantPast)
  init(unseen: Bool = false) { self.unseen = unseen }

  /// The mouse can come up without us hearing of it. Then nothing is being chosen any more.
  var isPressed: Bool {
    guard view?.from != nil else { return false }
    guard !unseen, NSEvent.pressedMouseButtons & 1 == 0 else {
      up = nil
      return true
    }
    let since = up ?? Date()
    up = since
    return Date().timeIntervalSince(since) < 0.5
  }
  private var up: Date?
  var windows: [CGWindowID] { panels.compactMap(\.captureID) }

  func ask(on screen: NSScreen, still: Bool, done: @escaping @MainActor (AreaChoice) -> Void) {
    close()
    self.done = done
    listed = ([], .distantPast)
    open(on: screen, still: still, replacing: false)
    guard !unseen else { return }
    // A press on something above the layer, such as the menu bar or the Dock, is work, not a choice.
    outside = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    ) { [weak self] _ in MainActor.assumeIsolated { self?.choose(.whole, on: screen) } }
  }
  func replace(on screens: [NSScreen], done: @escaping @MainActor (AreaChoice, NSScreen) -> Void) {
    close()
    replacement = done
    listed = ([], .distantPast)
    for screen in screens { open(on: screen, still: true, replacing: true) }
  }
  private func open(on screen: NSScreen, still: Bool, replacing: Bool) {
    let panel = AreaPanel(
      contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    // Under the widget, which has to stay within reach.
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.canHide = false
    panel.isReleasedWhenClosed = false
    panel.animationBehavior = .none
    panel.acceptsMouseMovedEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.appearance = NSAppearance(named: .darkAqua)
    panel.sharingType = .none
    let view = AreaView(screen: screen, layer: self, replacing: replacing)
    panel.contentView = view
    panel.setFrame(screen.frame, display: false)
    panels.append(panel)
    guard !unseen else {
      (panel.alphaValue, panel.ignoresMouseEvents) = (0, true)
      return
    }
    panel.alphaValue = still ? 1 : 0
    panel.orderFrontRegardless()
    if !still {
      NSAnimationContext.runAnimationGroup {
        $0.duration = 0.16
        panel.animator().alphaValue = 1
      }
    }
  }
  func close() {
    done = nil
    replacement = nil
    if let outside { NSEvent.removeMonitor(outside) }
    outside = nil
    for panel in panels {
      panel.orderOut(nil)
      panel.close()
    }
    panels.removeAll()
  }
  func choose(_ choice: AreaChoice, on screen: NSScreen) {
    if let replacement {
      // A desktop click or an empty drag leaves the picker open.
      if case .whole = choice { return }
      close()
      replacement(choice, screen)
    } else if let done {
      close()
      done(choice)
    }
  }
  func window(at point: CGPoint, fresh: Bool) -> SnapWindow? {
    if fresh || Date().timeIntervalSince(listed.at) > 0.3 { listed = (list(), Date()) }
    let ours = Set(windows)
    return listed.windows.first { !ours.contains($0.id) && $0.rect.contains(point) }
  }
}

private final class AreaPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

/// One display, in the look of the picker but without the dark: the recording runs already.
final class AreaView: NSView {
  let screen: NSScreen
  private weak var chooser: AreaLayer?
  private let replacing: Bool
  private var instructions: String {
    replacing ? "Drag a new area or click a window. Esc to go back." : AreaLayer.words
  }
  /// Where the press began, and where the pointer is.
  private(set) var from: CGPoint?
  private(set) var pointer: CGPoint?
  private(set) var lit: SnapWindow?
  private var drags: Bool {
    guard let from, let pointer else { return false }
    return !SnapPlaces.isClick(from: from, to: pointer)
  }

  @MainActor init(screen: NSScreen, layer: AreaLayer, replacing: Bool) {
    self.screen = screen
    chooser = layer
    self.replacing = replacing
    super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel(instructions)
    if !replacing {
      setAccessibilityHelp("It goes away by itself, and the whole screen goes on. Any key does that too.")
    }
  }
  required init?(coder: NSCoder) { nil }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  private func place(_ event: NSEvent) -> CGPoint {
    let p = convert(event.locationInWindow, from: nil)
    return CGPoint(x: p.x + screen.frame.minX, y: p.y + screen.frame.minY)
  }
  private func local(_ r: CGRect) -> CGRect { r.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY) }

  /// The pointer is here now, or gone when nil.
  func point(at p: CGPoint?) {
    pointer = p
    let now = p == nil || drags ? nil : chooser?.window(at: p!, fresh: false)
    guard now != lit || from != nil else { return }
    lit = now
    needsDisplay = true
  }
  func press(at p: CGPoint) {
    from = p
    point(at: p)
  }
  func letGo(at end: CGPoint) {
    guard let start = from else { return }
    from = nil
    point(at: end)
    needsDisplay = true
    if SnapPlaces.isClick(from: start, to: end) {
      let window = chooser?.window(at: end, fresh: true)
      chooser?.choose(window.map { .window($0.id) } ?? .whole, on: screen)
      return
    }
    let area = SnapPlaces.area(from: start, to: end, in: screen.frame)
    // A line has nothing in it to record.
    let real = area.width >= SnapPlaces.slip && area.height >= SnapPlaces.slip
    chooser?.choose(real ? .area(area) : .whole, on: screen)
  }

  override func mouseEntered(with event: NSEvent) { point(at: place(event)) }
  override func mouseMoved(with event: NSEvent) { point(at: place(event)) }
  override func mouseExited(with event: NSEvent) { if from == nil { point(at: nil) } }
  override func mouseDown(with event: NSEvent) { press(at: place(event)) }
  override func mouseDragged(with event: NSEvent) { if from != nil { point(at: place(event)) } }
  override func mouseUp(with event: NSEvent) { letGo(at: place(event)) }
  // Scrolling and the other buttons are work, not a choice.
  override func scrollWheel(with event: NSEvent) { if from == nil { chooser?.choose(.whole, on: screen) } }
  override func rightMouseDown(with event: NSEvent) { chooser?.choose(.whole, on: screen) }
  override func otherMouseDown(with event: NSEvent) { chooser?.choose(.whole, on: screen) }

  // MARK: Look

  override func draw(_ dirtyRect: NSRect) {
    // An almost clear pixel still takes the click. A clear one lets it through to the app below.
    NSColor.white.withAlphaComponent(0.012).setFill()
    bounds.fill()
    if drags, let from, let pointer {
      let hole = local(SnapPlaces.area(from: from, to: pointer, in: screen.frame))
      let dark = NSBezierPath(rect: bounds)
      dark.append(NSBezierPath(rect: hole))
      dark.windingRule = .evenOdd
      NSColor.black.withAlphaComponent(0.28).setFill()
      dark.fill()
      let edge = NSBezierPath(rect: hole.insetBy(dx: -0.75, dy: -0.75))
      edge.lineWidth = 1.5
      NSColor.white.setStroke()
      edge.stroke()
      label("\(Int(hole.width)) x \(Int(hole.height))", beside: pointer)
      return
    }
    if let lit {
      let green = NSColor(srgbRed: 0.75, green: 0.94, blue: 0.78, alpha: 1)
      let hole = local(lit.rect).intersection(bounds)
      green.withAlphaComponent(0.07).setFill()
      hole.fill()
      let edge = NSBezierPath(rect: hole.insetBy(dx: 1, dy: 1))
      edge.lineWidth = 2
      green.setStroke()
      edge.stroke()
    }
    note()
  }
  private static let dark = NSColor(srgbRed: 0.075, green: 0.115, blue: 0.108, alpha: 0.95)
  private func words(_ text: String, _ font: NSFont) -> NSAttributedString {
    NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
  }
  /// Near the top, away from the widget. Clear of the menu bar and the camera.
  private func note() {
    let text = words(instructions, .systemFont(ofSize: 13, weight: .medium)), size = text.size()
    let top = screen.frame.maxY - screen.visibleFrame.maxY + 18, height = size.height + 16
    let box = CGRect(
      x: ((bounds.width - size.width - 46) / 2).rounded(), y: (bounds.height - top - height).rounded(),
      width: size.width + 46, height: height)
    let pill = NSBezierPath(roundedRect: box, xRadius: height / 2, yRadius: height / 2)
    Self.dark.setFill()
    pill.fill()
    NSColor.white.withAlphaComponent(0.14).setStroke()
    pill.stroke()
    NSColor(cancelRed).setFill()
    NSBezierPath(ovalIn: CGRect(x: box.minX + 14, y: box.midY - 4, width: 8, height: 8)).fill()
    text.draw(at: CGPoint(x: box.minX + 30, y: box.minY + 8))
  }
  private func label(_ text: String, beside pointer: CGPoint) {
    let text = words(text, .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)), size = text.size()
    let p = CGPoint(x: pointer.x - screen.frame.minX, y: pointer.y - screen.frame.minY)
    var box = CGRect(x: p.x + 14, y: p.y - 30, width: size.width + 14, height: size.height + 6)
    // Kept on the display, on the other side of the pointer where it would not fit.
    if box.maxX > bounds.maxX - 4 { box.origin.x = p.x - 14 - box.width }
    if box.minY < 4 { box.origin.y = p.y + 14 }
    Self.dark.setFill()
    NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
    text.draw(at: CGPoint(x: box.minX + 7, y: box.minY + 3))
  }
}
