import AppKit
import SwiftUI

/// The sums of picking, kept apart so they are tested without a display.
/// Unless it says otherwise, places are macOS's own: counted from the bottom left of the first display.
enum SnapPlaces {
  /// A drag smaller than this both ways was meant as a click.
  static let slip: CGFloat = 12
  static func isClick(from a: CGPoint, to b: CGPoint) -> Bool {
    abs(a.x - b.x) < slip && abs(a.y - b.y) < slip
  }
  /// The area between two corners of a drag, on whole points and inside its display.
  static func area(from a: CGPoint, to b: CGPoint, in screen: CGRect) -> CGRect {
    CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
      .intersection(screen).integral.intersection(screen)
  }
  /// In points from the top left of its display, as screen recording wants it.
  static func inDisplay(_ r: CGRect, screen: CGRect) -> CGRect {
    CGRect(x: r.minX - screen.minX, y: screen.maxY - r.maxY, width: r.width, height: r.height)
  }
  /// Between macOS's places and the window list's, which count from the top left of the
  /// first display. The same sum goes both ways.
  static func flipped(_ r: CGRect, first: CGRect) -> CGRect {
    CGRect(x: r.minX, y: first.maxY - r.maxY, width: r.width, height: r.height)
  }
  /// The size of the file. Video wants even numbers and a longest side it can encode.
  static func pixels(_ size: CGSize, scale: CGFloat, video: Bool) -> (width: Int, height: Int) {
    var width = size.width * scale, height = size.height * scale
    guard video else {
      return (max(1, Int(width.rounded())), max(1, Int(height.rounded())))
    }
    let fit = min(1, 4096 / max(width, height, 1))
    width *= fit
    height *= fit
    func even(_ n: CGFloat) -> Int { max(2, Int(n.rounded()) / 2 * 2) }
    return (even(width), even(height))
  }
}

/// A window that can be clicked to snap it.
struct SnapWindow: Equatable {
  let id: CGWindowID
  /// In macOS's own places.
  let rect: CGRect

  /// Front to back. Only real windows: no menus, no Dock. That needs no permission.
  @MainActor static func all() -> [SnapWindow] {
    guard let first = NSScreen.screens.first?.frame,
      let list = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]]
    else { return [] }
    return list.compactMap { window in
      guard window[kCGWindowLayer] as? Int == 0,
        window[kCGWindowAlpha] as? Double ?? 1 > 0.05,
        let id = window[kCGWindowNumber] as? CGWindowID,
        let bounds = window[kCGWindowBounds] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: bounds), rect.width >= 80, rect.height >= 60
      else { return nil }
      return SnapWindow(id: id, rect: SnapPlaces.flipped(rect, first: first))
    }
  }
}

extension SnapWindow {
  /// Where one window is now. Nil when it is closed, in the Dock or on another desktop.
  @MainActor static func place(_ id: CGWindowID) -> CGRect? {
    guard let first = NSScreen.screens.first?.frame,
      let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[CFString: Any]],
      let window = list.first(where: { $0[kCGWindowNumber] as? CGWindowID == id }),
      window[kCGWindowIsOnscreen] as? Bool == true,
      let bounds = window[kCGWindowBounds] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds)
    else { return nil }
    return SnapPlaces.flipped(rect, first: first)
  }
}

/// Darkens the displays while you pick what to snap.
@MainActor final class SnapPicker: SnapPicking {
  /// Tests keep the panels unseen and leave the pointer and keyboard alone.
  private let unseen: Bool
  var mouse: () -> CGPoint = { NSEvent.mouseLocation }
  var windows: () -> [SnapWindow] = { SnapWindow.all() }
  private(set) var panels = [NSPanel]()
  var views: [SnapPickerView] { panels.compactMap { $0.contentView as? SnapPickerView } }
  private var done: (@MainActor (SnapChoice?) -> Void)?
  private var observer: NSObjectProtocol?
  private var bar = SnapBarModel()
  private var listed: (windows: [SnapWindow], at: Date) = ([], .distantPast)
  var video: Bool { bar.video }
  var camera: Bool { bar.camera }
  private var offered: (video: Bool, camera: Bool, changed: (@MainActor (Bool, Bool) -> Void)?) =
    (false, false, nil)

  init(unseen: Bool = false) { self.unseen = unseen }

  func pick(done: @escaping @MainActor (SnapChoice?) -> Void) {
    cancel()
    let screens = NSScreen.screens
    guard !screens.isEmpty else { return done(nil) }
    self.done = done
    bar = SnapBarModel()
    bar.video = offered.video
    bar.camera = offered.camera
    bar.changed = offered.changed
    offered = (false, false, nil)
    listed = ([], .distantPast)
    panels = screens.map { panel(for: $0) }
    let frames = screens.map(\.frame)
    observer = NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        // The Dock coming and going posts this too.
        if NSScreen.screens.map(\.frame) != frames { self?.cancel() }
      }
    }
    let pointer = mouse()
    for panel in panels {
      panel.orderFrontRegardless()
      guard let view = panel.contentView as? SnapPickerView else { continue }
      if NSMouseInRect(pointer, view.screen.frame, false) {
        view.point(at: pointer)
        if !unseen {
          panel.makeKey()
          NSCursor.crosshair.set()
        }
      }
    }
    if bar.video { bar.changed?(true, bar.camera) }
  }

  func offer(video: Bool, camera: Bool, changed: @escaping @MainActor (Bool, Bool) -> Void) {
    offered = (video, camera, changed)
  }

  func cancel() { finish(nil) }

  func choose(_ target: SnapTarget) { finish(SnapChoice(target: target, video: bar.video)) }

  func setVideo(_ on: Bool) { bar.set(video: on) }

  func setCamera(_ on: Bool) { bar.set(camera: on) }

  /// One of the three choices in the bar. Picture leaves your camera setting as it is.
  func setChoice(_ choice: SnapBarChoice) { bar.pick(choice) }

  /// The pointer's display is taken whole, whichever panel has the keyboard.
  func chooseScreen(else fallback: NSScreen) {
    let pointer = mouse()
    let screen = views.map(\.screen).first { NSMouseInRect(pointer, $0.frame, false) }
    choose(.screen(screen ?? fallback))
  }

  func window(at point: CGPoint, fresh: Bool) -> SnapWindow? {
    // Windows open and move while you look for one.
    if fresh || Date().timeIntervalSince(listed.at) > 0.3 { listed = (windows(), Date()) }
    let ours = Set(panels.compactMap(\.captureID))
    return listed.windows.first { !ours.contains($0.id) && $0.rect.contains(point) }
  }

  private func finish(_ choice: SnapChoice?) {
    guard let answer = done else { return }
    done = nil
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = nil
    let open = panels
    panels = []
    open.forEach {
      $0.orderOut(nil)
      $0.close()
    }
    if !unseen { NSCursor.arrow.set() }
    answer(choice)
  }

  private func panel(for screen: NSScreen) -> NSPanel {
    let panel = SnapPanel(
      contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.level = .screenSaver
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.canHide = false
    panel.isReleasedWhenClosed = false
    panel.animationBehavior = .none
    panel.acceptsMouseMovedEvents = true
    panel.collectionBehavior = [
      .canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle,
    ]
    panel.appearance = NSAppearance(named: .darkAqua)
    if unseen {
      panel.alphaValue = 0
      panel.ignoresMouseEvents = true
    }
    let view = SnapPickerView(screen: screen, picker: self, bar: bar, unseen: unseen)
    panel.contentView = view
    panel.setFrame(screen.frame, display: false)
    panel.makeFirstResponder(view)
    return panel
  }
}

private final class SnapPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

/// What the bar of the picker offers, side by side.
enum SnapBarChoice: CaseIterable {
  case picture, video, videoWithFace
  var name: String {
    switch self {
    case .picture: return "Picture"
    case .video: return "Video"
    case .videoWithFace: return "Video + face"
    }
  }
  var help: String {
    switch self {
    case .picture: return "Take a picture (P)"
    case .video: return "Record a video (V)"
    case .videoWithFace: return "Record a video with your face in it (C or F)"
    }
  }
  init?(key: String) {
    switch key {
    case "p": self = .picture
    case "v": self = .video
    case "c", "f": self = .videoWithFace
    default: return nil
    }
  }
}

@MainActor final class SnapBarModel: ObservableObject {
  @Published var video = false
  @Published var camera = false
  var changed: (@MainActor (Bool, Bool) -> Void)?
  var choice: SnapBarChoice { !video ? .picture : camera ? .videoWithFace : .video }
  func pick(_ next: SnapBarChoice) {
    let film = next != .picture, face = film ? next == .videoWithFace : camera
    guard film != video || face != camera else { return }
    (video, camera) = (film, face)
    changed?(video, camera)
  }
  func set(video on: Bool) {
    guard video != on else { return }
    video = on
    changed?(video, camera)
  }
  func set(camera on: Bool) {
    guard camera != on else { return }
    camera = on
    changed?(video, camera)
  }
}

private let snapGreen = (red: 0.75, green: 0.94, blue: 0.78)
private let snapDark = Color(.sRGB, red: 0.075, green: 0.115, blue: 0.108)

private struct SnapBar: View {
  @ObservedObject var model: SnapBarModel

  var body: some View {
    HStack(spacing: 12) {
      HStack(spacing: 2) {
        ForEach(SnapBarChoice.allCases, id: \.self) { part($0) }
      }
      .padding(2)
      .background(Capsule().fill(.white.opacity(0.1)))
      Text("Drag an area, click a window, or press Return for the whole screen")
        .font(.system(size: 12))
        .foregroundStyle(.white)
    }
    .padding(.leading, 6).padding(.trailing, 16).padding(.vertical, 6)
    .background(Capsule().fill(snapDark))
    .overlay(Capsule().strokeBorder(.white.opacity(0.12)))
    .fixedSize()
  }

  private func part(_ choice: SnapBarChoice) -> some View {
    let on = model.choice == choice
    return Button {
      model.pick(choice)
    } label: {
      Text(choice.name)
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(on ? snapDark : .white)
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(
          Capsule().fill(
            on
              ? Color(.sRGB, red: snapGreen.red, green: snapGreen.green, blue: snapGreen.blue)
              : .clear))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(choice.name)
    .accessibilityAddTraits(on ? .isSelected : [])
    .tip(choice.help)
  }
}

private final class SnapBarHost: NSHostingView<SnapBar> {
  /// The app is not in front, and the first click still has to count.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// One display's worth of the picker.
final class SnapPickerView: NSView {
  let screen: NSScreen
  private weak var picker: SnapPicker?
  private let unseen: Bool
  private let bar: NSView
  /// Where a drag began, and where the pointer is while it is on this display.
  private(set) var from: CGPoint?
  private(set) var pointer: CGPoint?
  private(set) var lit: SnapWindow?
  private var dragging: Bool {
    guard let from, let pointer else { return false }
    return !SnapPlaces.isClick(from: from, to: pointer)
  }

  @MainActor init(screen: NSScreen, picker: SnapPicker, bar model: SnapBarModel, unseen: Bool) {
    self.screen = screen
    self.picker = picker
    self.unseen = unseen
    bar = SnapBarHost(rootView: SnapBar(model: model))
    super.init(frame: CGRect(origin: .zero, size: screen.frame.size))
    autoresizingMask = [.width, .height]
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeAlways, .inVisibleRect],
        owner: self))
    bar.isHidden = true
    addSubview(bar)
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("Pick what to snap")
    setAccessibilityHelp(
      "Drag an area, click a window, or press Return for the whole screen. V picks video, C video with your face. Escape closes this."
    )
  }
  required init?(coder: NSCoder) { nil }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func layout() {
    super.layout()
    let size = bar.fittingSize
    // Above the Dock, and clear of the widget that sits there.
    let bottom = max(screen.visibleFrame.minY - screen.frame.minY, 0) + 72
    bar.frame = CGRect(
      x: ((bounds.width - size.width) / 2).rounded(), y: bottom, width: size.width,
      height: size.height)
  }

  private func global(_ event: NSEvent) -> CGPoint {
    let p = convert(event.locationInWindow, from: nil)
    return CGPoint(x: p.x + screen.frame.minX, y: p.y + screen.frame.minY)
  }
  private func local(_ r: CGRect) -> CGRect {
    r.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
  }
  private var overBar: Bool {
    guard let pointer, !bar.isHidden else { return false }
    return bar.frame.contains(
      CGPoint(x: pointer.x - screen.frame.minX, y: pointer.y - screen.frame.minY))
  }

  /// The pointer is here now, or gone when nil.
  func point(at p: CGPoint?) {
    pointer = p
    bar.isHidden = p == nil || dragging
    if !bar.isHidden { needsLayout = true }
    let now = p == nil || dragging || overBar ? nil : picker?.window(at: p!, fresh: false)
    // While dragging every move changes the picture. Otherwise only a new window does.
    if now != lit || from != nil || p == nil {
      lit = now
      needsDisplay = true
    }
  }

  // MARK: Mouse

  override func mouseEntered(with event: NSEvent) {
    if !unseen { window?.makeKey() }
    point(at: global(event))
    setCursor()
  }
  override func mouseExited(with event: NSEvent) {
    if from == nil { point(at: nil) }
  }
  override func mouseMoved(with event: NSEvent) {
    // Another app coming to the front takes the keyboard, and with it Esc and Return.
    if !unseen, window?.isKeyWindow == false { window?.makeKey() }
    point(at: global(event))
    setCursor()
  }
  override func cursorUpdate(with event: NSEvent) { setCursor() }
  private func setCursor() {
    if !unseen { (overBar ? NSCursor.arrow : .crosshair).set() }
  }
  override func mouseDown(with event: NSEvent) {
    from = global(event)
    point(at: from)
  }
  override func mouseDragged(with event: NSEvent) {
    guard from != nil else { return }
    point(at: global(event))
    needsDisplay = true
  }
  override func mouseUp(with event: NSEvent) {
    guard let start = from else { return }
    let end = global(event)
    from = nil
    if SnapPlaces.isClick(from: start, to: end) {
      // Nothing under the pointer: stay, so a slip does nothing.
      if let window = picker?.window(at: end, fresh: true) {
        picker?.choose(.window(window.id, screen))
      } else {
        point(at: end)
      }
      return
    }
    let area = SnapPlaces.area(from: start, to: end, in: screen.frame)
    if area.width >= 1, area.height >= 1 {
      picker?.choose(.area(area, screen))
    } else {
      point(at: end)
      needsDisplay = true
    }
  }

  // MARK: Keys

  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 53: picker?.cancel()
    case 36, 76: picker?.chooseScreen(else: screen)
    default:
      // Any other key does nothing, without a beep.
      if let key = event.charactersIgnoringModifiers?.lowercased(),
        let choice = SnapBarChoice(key: key)
      {
        picker?.setChoice(choice)
      }
    }
  }
  override func cancelOperation(_ sender: Any?) { picker?.cancel() }

  // MARK: Look

  override func draw(_ dirtyRect: NSRect) {
    var hole: CGRect?
    if dragging, let from, let pointer {
      hole = local(SnapPlaces.area(from: from, to: pointer, in: screen.frame))
    } else if let lit {
      hole = local(lit.rect).intersection(bounds)
    }
    let dark = NSBezierPath(rect: bounds)
    if let hole {
      dark.append(NSBezierPath(rect: hole))
      dark.windingRule = .evenOdd
    }
    NSColor.black.withAlphaComponent(0.28).setFill()
    dark.fill()
    guard let hole else { return }
    // An almost clear pixel still takes the click. A clear one lets it through to the app below.
    NSColor.white.withAlphaComponent(0.012).setFill()
    hole.fill()
    let edge = NSBezierPath(rect: hole.insetBy(dx: dragging ? -0.75 : 1, dy: dragging ? -0.75 : 1))
    edge.lineWidth = dragging ? 1.5 : 2
    (dragging
      ? NSColor.white
      : NSColor(srgbRed: snapGreen.red, green: snapGreen.green, blue: snapGreen.blue, alpha: 1))
      .setStroke()
    edge.stroke()
    if dragging { drawSize(hole) }
  }

  private func drawSize(_ hole: CGRect) {
    guard let pointer else { return }
    let text = NSAttributedString(
      string: "\(Int(hole.width)) x \(Int(hole.height))",
      attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
        .foregroundColor: NSColor.white,
      ])
    let size = text.size()
    let p = CGPoint(x: pointer.x - screen.frame.minX, y: pointer.y - screen.frame.minY)
    var box = CGRect(x: p.x + 14, y: p.y - 30, width: size.width + 14, height: size.height + 6)
    // Kept on the display, on the other side of the pointer where it would not fit.
    if box.maxX > bounds.maxX - 4 { box.origin.x = p.x - 14 - box.width }
    if box.minY < 4 { box.origin.y = p.y + 14 }
    NSColor(srgbRed: 0.075, green: 0.115, blue: 0.108, alpha: 0.95).setFill()
    NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6).fill()
    text.draw(at: CGPoint(x: box.minX + 7, y: box.minY + 3))
  }
}
