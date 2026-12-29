import AppKit
import Combine
import SwiftUI

/// Where the shelf sits on a display, in macOS's own places (counted from the bottom left).
enum CameraPlace {
  static let tab = NSSize(width: 120, height: 5)
  static let width: CGFloat = 420
  /// The camera housing, from the free areas on either side of it. Only their sizes are used,
  /// so it does not matter how macOS counts their places.
  static func housing(screen: NSRect, top: CGFloat, left: NSRect?, right: NSRect?) -> NSRect? {
    guard top > 0, let left, let right else { return nil }
    let width = screen.width - left.width - right.width
    guard width > 0 else { return nil }
    return NSRect(x: screen.minX + left.width, y: screen.maxY - top, width: width, height: top)
  }
  /// What waits to be pointed at: the housing itself, or a thin tab.
  static func closed(screen: NSRect, housing: NSRect?) -> NSRect {
    housing
      ?? NSRect(
        x: (screen.midX - tab.width / 2).rounded(), y: screen.maxY - tab.height, width: tab.width,
        height: tab.height)
  }
  static func open(screen: NSRect, housing: NSRect?, height: CGFloat) -> NSRect {
    let width = min(width, screen.width)
    let x = ((housing?.midX ?? screen.midX) - width / 2).rounded()
    return NSRect(
      x: min(max(x, screen.minX), screen.maxX - width), y: screen.maxY - height, width: width,
      height: height)
  }
  /// A tab is only worth its place when there is something under it.
  static func shows(enabled: Bool, snapping: Bool, housing: Bool, snaps: Bool) -> Bool {
    enabled && !snapping && (housing || snaps)
  }
}

/// Decides, at each look, what an open shelf does about the pointer.
struct ShelfLeave {
  /// Around the panel, so its edge does not flicker.
  static let margin: CGFloat = 4
  /// How long a hidden shelf is kept once the button is up, while the other app takes the drop.
  static let settle = 0.5
  enum Step: Equatable {
    case stay
    /// Out of sight, but still there: what is being dragged came out of it.
    case hide
    case close
  }
  /// Where the shelf is going to be. Nil until it has said how tall it is: it starts as a sliver,
  /// and the pointer below that has not left it.
  private(set) var place: NSRect?
  /// Where it was, when it shrank away from a resting pointer. That is not the pointer leaving.
  private var was: NSRect?
  private var hidden = false, released: Double?
  /// Whether the pointer has been on it. VoiceOver opens the shelf with the pointer elsewhere, and
  /// a pointer that never came cannot leave.
  private var visited: Bool
  /// How long one that dropped by itself waits for the pointer.
  static let lingers = 4.0
  private let until: Double?
  init(visited: Bool = true, until: Double? = nil) { (self.visited, self.until) = (visited, until) }

  mutating func grows(to frame: NSRect, pointer: NSPoint) {
    if Self.holds(frame, pointer) { visited = true }
    if let place, Self.holds(place, pointer), !Self.holds(frame, pointer) { was = place }
    place = frame
  }
  mutating func look(pointer: NSPoint, pressed: Bool, now: Double) -> Step {
    if hidden {
      if pressed {
        released = nil
        return .stay
      }
      let since = released ?? now
      released = since
      return now - since >= Self.settle ? .close : .stay
    }
    guard let place else { return .stay }
    if Self.holds(place, pointer) {
      (was, visited) = (nil, true)
      return .stay
    }
    // Nothing was dragged out of it, so a click elsewhere just closes it.
    if !visited { return pressed || until.map({ now >= $0 }) == true ? .close : .stay }
    if let was, Self.holds(was, pointer) { return .stay }
    hidden = pressed
    return pressed ? .hide : .close
  }
  private static func holds(_ frame: NSRect, _ point: NSPoint) -> Bool {
    frame.insetBy(dx: -margin, dy: -margin).contains(point)
  }
}

/// Pinned and recent snaps, dropped down from the camera housing.
@MainActor final class CameraShelf {
  private let studio: Studio
  private var shelves = [ScreenShelf]()
  private var watching = Set<AnyCancellable>()
  init(studio: Studio) {
    self.studio = studio
    // Published values change after these fire, so look again on the next turn.
    studio.$snapState.map { _ in () }
      .merge(with: studio.snaps.$snaps.map { _ in () }, studio.$library.map { _ in () })
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.shelves.forEach { $0.update() } }
      .store(in: &watching)
    // One that dropped by itself is in the way of the next recording.
    studio.$phase
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.shelves.forEach { $0.giveWay() } }
      .store(in: &watching)
    studio.onLastTake = { [weak self] in self?.drop() }
    NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.rebuild() }
      .store(in: &watching)
    rebuild()
  }
  var windows: [CGWindowID] { shelves.compactMap(\.window) }
  /// On the display the pointer is on.
  private func drop() {
    let pointer = NSEvent.mouseLocation
    (shelves.first { NSMouseInRect(pointer, $0.screen, false) } ?? shelves.first)?.drop()
  }
  private func rebuild() {
    shelves.forEach { $0.remove() }
    shelves = NSScreen.screens.map { screen in
      ScreenShelf(
        studio: studio, screen: screen.frame,
        housing: CameraPlace.housing(
          screen: screen.frame, top: screen.safeAreaInsets.top,
          left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea))
    }
    shelves.forEach { $0.update() }
  }
}

final class ShelfPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  /// It belongs over the menu bar, where macOS would otherwise not leave a window.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}

/// The shelf of one display.
@MainActor final class ScreenShelf {
  private let studio: Studio
  let screen: NSRect
  private let housing: NSRect?
  let panel = ShelfPanel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: true)
  private let host = WidgetHost(rootView: AnyView(EmptyView()))
  private(set) var isOpen = false
  /// It opened because a recording ended.
  private(set) var byItself = false
  private var opening: DispatchWorkItem?, watch: Timer?, leave = ShelfLeave()
  private var moves = [Any]()
  private var opens = 0
  /// Where the open shelf is going to be, once it has said.
  var place: NSRect? { leave.place }
  /// Where the pointer is, whether a button is down, and how the panel gets on screen. Tests answer
  /// for the first two, and show nothing.
  private let pointer: () -> NSPoint, pressed: () -> Bool, show: (NSPanel) -> Void

  init(
    studio: Studio, screen: NSRect, housing: NSRect?,
    pointer: @escaping () -> NSPoint = { NSEvent.mouseLocation },
    pressed: @escaping () -> Bool = { NSEvent.pressedMouseButtons != 0 },
    show: @escaping (NSPanel) -> Void = { $0.orderFrontRegardless() }
  ) {
    (self.studio, self.screen, self.housing) = (studio, screen, housing)
    (self.pointer, self.pressed, self.show) = (pointer, pressed, show)
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isFloatingPanel = true
    panel.level = .statusBar
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    host.sizingOptions = []
    panel.contentView = host
    host.onHover = { [weak self] inside in self?.hover(inside) }
  }
  var window: CGWindowID? {
    panel.windowNumber > 0 ? CGWindowID(panel.windowNumber) : nil
  }
  func update() {
    let enabled = studio.library.preferences.cameraShelf != false
    // It can be opened during a recording. Only picking and saving a capture have the display.
    let snapping = studio.snapState != .off && studio.snapState != .filming
    giveWay()
    // An open shelf stays when its last snap is tossed, so Undo and the next one have a place.
    let shows = CameraPlace.shows(
      enabled: enabled, snapping: snapping, housing: housing != nil,
      snaps: isOpen || !studio.snaps.snaps.isEmpty)
    if !shows { return hide() }
    if !isOpen { rest() }
  }
  func remove() {
    hide()
    panel.close()
  }
  private func hide() {
    stop()
    (isOpen, byItself) = (false, false)
    host.rootView = AnyView(EmptyView())
    panel.orderOut(nil)
    reveal()
  }
  /// Undoes `vanish`.
  private func reveal() {
    panel.alphaValue = 1
    panel.ignoresMouseEvents = false
  }
  /// Gone from view and out of the way of the drop. The window and the view a drag came from stay
  /// until the button is up: taking them away under a drag could end it.
  private func vanish() {
    panel.alphaValue = 0
    panel.ignoresMouseEvents = true
  }
  private func stop() {
    opening?.cancel()
    opening = nil
    watch?.invalidate()
    watch = nil
    moves.forEach(NSEvent.removeMonitor)
    moves = []
  }
  private func rest() {
    host.rootView = AnyView(
      ShelfTab(housing: housing != nil) { [weak self] in self?.open() })
    panel.hasShadow = false
    // It can close while still dropping, and only an animation of no length stops the drop.
    let closed = CameraPlace.closed(screen: screen, housing: housing)
    NSAnimationContext.runAnimationGroup { motion in
      motion.duration = 0
      panel.animator().setFrame(closed, display: true)
    }
    panel.setFrame(closed, display: true)
    reveal()
    show(panel)
  }
  private func close() {
    stop()
    (isOpen, byItself) = (false, false)
    update()
  }
  /// A recording that begins takes the place of the one the shelf dropped for.
  func giveWay() {
    if isOpen, byItself, studio.recordsNow || studio.snapState != .off { close() }
  }
  /// What the last recording saved, without being asked.
  func drop() {
    guard !studio.recordsNow, studio.snapState == .off else { return }
    if isOpen { close() }
    open(byItself: true)
    let saved = "\(studio.lastTake.count) saved"
    NSAccessibility.post(
      element: NSApp as Any, notification: .announcementRequested,
      userInfo: [.announcement: saved, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
  }
  private func hover(_ inside: Bool) {
    guard !isOpen else { return }
    opening?.cancel()
    guard inside else { return }
    let task = DispatchWorkItem { [weak self] in
      guard let self, self.pointerInside else { return }
      self.open()
    }
    opening = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: task)
  }
  /// The pointer rests on the very top row at the edge of a display, so allow for it.
  private var pointerInside: Bool {
    panel.frame.insetBy(dx: -2, dy: -2).contains(pointer())
  }
  func open(byItself: Bool = false) {
    guard !isOpen, studio.snapState == .off || studio.snapState == .filming else { return }
    stop()
    isOpen = true
    self.byItself = byItself
    leave = ShelfLeave(
      visited: pointerInside,
      until: byItself ? ProcessInfo.processInfo.systemUptime + ShelfLeave.lingers : nil)
    opens += 1
    let lip = housing?.height ?? 0
    // It starts as a sliver and drops to the height its contents ask for.
    panel.setFrame(
      CameraPlace.open(screen: screen, housing: housing, height: max(lip, CameraPlace.tab.height)),
      display: false)
    let drop = ShelfDrop(
      s: studio, store: studio.snaps, lip: lip,
      filter: ShelfDrop.opens(studio, byItself: byItself), close: { [weak self] in self?.close() })
    // A new identity each time, so the height is always reported again.
    host.rootView = AnyView(
      drop.measured { [weak self] height in self?.resize(height) }.id(opens))
    panel.hasShadow = true
    reveal()
    show(panel)
    watchPointer()
    // It opened with the snaps it knew. The folder is read off the main thread.
    Task { [store = studio.snaps] in await store.refresh() }
  }
  /// Every move of the pointer is a look. The timer covers what sends no event, such as a drag
  /// that another app is handling. Common modes keep it running through one.
  private func watchPointer() {
    let mask: NSEvent.EventTypeMask = [
      .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
    ]
    let elsewhere = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
      MainActor.assumeIsolated { self?.check() }
    }
    let here = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
      MainActor.assumeIsolated { self?.check() }
      return event
    }
    moves = [elsewhere, here].compactMap { $0 }
    let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.check() }
    }
    RunLoop.main.add(timer, forMode: .common)
    watch = timer
  }
  private func resize(_ height: CGFloat) {
    guard isOpen, height > 0 else { return }
    let frame = CameraPlace.open(screen: screen, housing: housing, height: height)
    leave.grows(to: frame, pointer: pointer())
    guard frame != panel.frame else { return }
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      return panel.setFrame(frame, display: true)
    }
    NSAnimationContext.runAnimationGroup { motion in
      motion.duration = 0.12
      panel.animator().setFrame(frame, display: true)
    }
  }
  func check(now: Double = ProcessInfo.processInfo.systemUptime) {
    guard isOpen else { return }
    switch leave.look(pointer: pointer(), pressed: pressed(), now: now) {
    case .stay: break
    case .hide: vanish()
    case .close: close()
    }
  }
}

/// Closed: nothing to see behind a camera housing, a thin tab elsewhere.
struct ShelfTab: View {
  let housing: Bool
  let open: () -> Void
  var body: some View {
    ZStack {
      UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4).fill(.black)
      if !housing { Capsule().fill(.white.opacity(0.7)).frame(width: 30, height: 1.5) }
    }
    .contentShape(Rectangle())
    .onTapGesture(perform: open)
    .tip("Show your snaps")
    .accessibilityElement()
    .accessibilityLabel("Snap shelf")
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { open() }
  }
}

/// Which snaps the shelf shows: the recording's own, or all of them.
enum ShelfFilter { case last, all }

/// Open: the last recording's captures, or the snaps with the pinned first.
struct ShelfDrop: View {
  @ObservedObject var s: Studio
  @ObservedObject var store: SnapStore
  /// The height of the camera housing the shelf hangs from, or 0.
  let lip: CGFloat
  /// Off only for pictures of the view, which cannot draw a scroll view.
  var scrolls = true
  let close: () -> Void
  @ViewState private var filter: ShelfFilter
  @ViewState private var picked: String?

  init(
    s: Studio, store: SnapStore, lip: CGFloat, scrolls: Bool = true, filter: ShelfFilter = .all,
    picked: String? = nil, close: @escaping () -> Void
  ) {
    (self.s, self.store, self.lip, self.scrolls, self.close) = (s, store, lip, scrolls, close)
    _filter = ViewState(initialValue: filter)
    // The last one is picked, ready to drag.
    _picked = ViewState(
      initialValue: picked ?? (filter == .last ? Self.recent(s).first?.id : nil))
  }
  /// What the running recording has captured, or else what the last one saved. Newest first.
  static func recent(_ s: Studio) -> [Snap] {
    s.recordsNow
      ? s.captured.reversed().compactMap { $0.url.flatMap(s.snap(at:)) }
      : s.lastTake.compactMap { s.snap(at: $0.url) }
  }
  /// The last recording when it dropped by itself or one is running. Opened by hand it is all of
  /// them, unless nothing is newer than the last recording.
  static func opens(_ s: Studio, byItself: Bool) -> ShelfFilter {
    let recent = recent(s)
    guard let newest = recent.map(\.made).max() else { return .all }
    if byItself || s.recordsNow { return .last }
    let mine = Set(recent.map(\.id))
    return s.snaps.snaps.contains { $0.made > newest && !mine.contains($0.id) } ? .all : .last
  }
  /// Says how tall it wants to be, whatever the height of the panel is at that moment.
  func measured(_ report: @escaping (CGFloat) -> Void) -> some View {
    fixedSize(horizontal: false, vertical: true)
      .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { report($0) }
      .frame(maxHeight: .infinity, alignment: .top)
  }
  var body: some View {
    let recent = Self.recent(s)
    let last = filter == .last && !recent.isEmpty
    let snaps = last ? recent : SnapList.shelf(store.snaps)
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 12) {
        Text(
          last
            ? "\(recent.count) saved"
            : SnapList.heading(pinned: store.pinned.count, snaps: snaps.count)
        )
        .foregroundStyle(.white.opacity(last ? 0.95 : 0.62))
        .fontWeight(last ? .semibold : .regular)
        Spacer()
        Button("Show in Finder") {
          close()
          s.revealSnap(nil)
        }.tip("Open the folder your snaps are in")
        // A recording has its own camera.
        if !s.recordsNow {
          Button("Snap") {
            close()
            s.snap()
          }.buttonStyle(.pale).tip("Take a picture or video of the screen")
            .accessibilityLabel("New snap")
        }
      }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(paleFill)
      if !recent.isEmpty {
        HStack(spacing: 2) {
          choice(s.recordsNow ? "This recording" : "Last recording", .last, on: last)
          choice("All", .all, on: !last)
        }.padding(2).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
      }
      if snaps.isEmpty {
        Text("Snaps you take appear here.").font(.system(size: 12))
          .foregroundStyle(.white.opacity(0.75)).frame(maxWidth: .infinity, minHeight: 56)
      } else if scrolls {
        ScrollView(.horizontal, showsIndicators: false) { strip(snaps) }
      } else {
        strip(snaps).frame(width: CameraPlace.width - 28, alignment: .leading).clipped()
      }
      if let snap = snaps.first(where: { $0.id == picked }) {
        SnapThumb(snap: snap, size: CGSize(width: 392, height: 150), fit: true)
          .id(snap.id).dragsSnap(snap).tip("Drag it into another app")
          .accessibilityLabel(SnapList.label(snap))
        HStack {
          Text("Drag it anywhere.").font(.system(size: 11)).foregroundStyle(.white.opacity(0.62))
          Spacer()
          // A circled picture belongs to its prompt, so it cannot be pinned or tossed alone.
          SnapActions(
            s: s, snap: snap, compact: true,
            keeps: store.snaps.contains { $0.id == snap.id })
        }
      }
    }
    .padding(.horizontal, 14).padding(.top, lip + 8).padding(.bottom, 11)
    .frame(width: CameraPlace.width)
    .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20))
    .foregroundStyle(.white).environment(\.colorScheme, .dark)
    .accessibilityElement(children: .contain)
    .accessibilityAction(.escape) { close() }
  }
  private func choice(_ name: String, _ value: ShelfFilter, on: Bool) -> some View {
    Button {
      filter = value
      picked = value == .last ? Self.recent(s).first?.id : nil
    } label: {
      Text(name).font(.system(size: 11, weight: .medium))
        .foregroundStyle(on ? paleInk : .white.opacity(0.8))
        .padding(.horizontal, 9).frame(height: 20)
        .background(on ? paleFill : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
  }
  private func strip(_ snaps: [Snap]) -> some View {
    HStack(alignment: .top, spacing: 9) {
      ForEach(snaps) { snap in
        VStack(alignment: .leading, spacing: 3) {
          SnapThumb(snap: snap, size: CGSize(width: 96, height: 62))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(paleFill, lineWidth: picked == snap.id ? 2 : 0))
          Text(SnapList.caption(snap.made)).font(.system(size: 10.5))
            .foregroundStyle(.white.opacity(0.72)).lineLimit(1)
        }
        .frame(width: 96)
        .contentShape(Rectangle())
        .pointerWatched { if $0 { picked = snap.id } }
        .onTapGesture { picked = snap.id }
        .dragsSnap(snap)
        .tip("Drag it into another app")
        .accessibilityElement()
        .accessibilityLabel(SnapList.label(snap))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { picked = snap.id }
      }
    }.padding(2)
  }
}

/// A snap's picture, with a mark for videos and pins.
struct SnapThumb: View {
  let snap: Snap
  let size: CGSize
  /// The whole picture, where there is room for it.
  var fit: Bool
  @ViewState private var image: NSImage?
  init(snap: Snap, size: CGSize, fit: Bool = false) {
    (self.snap, self.size, self.fit) = (snap, size, fit)
    _image = ViewState(initialValue: SnapPictures.ready(snap))
  }
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 7).fill(.white.opacity(0.09))
      if let image {
        Image(nsImage: image).resizable().aspectRatio(contentMode: fit ? .fit : .fill)
          .frame(width: size.width, height: size.height)
      } else {
        Image(systemName: snap.kind == .video ? "film" : "photo")
          .foregroundStyle(.white.opacity(0.45))
      }
    }
    .frame(width: size.width, height: size.height)
    .clipShape(RoundedRectangle(cornerRadius: 7))
    .overlay(alignment: .bottomLeading) {
      if snap.kind == .video { mark("play.fill") }
    }
    .overlay(alignment: .bottomTrailing) {
      if snap.pinned { mark("pin.fill") }
    }
    .contentShape(Rectangle())
    // Read off the main thread, so a shelf full of videos opens at once.
    .task(id: snap.id) { image = await SnapPictures.load(snap) }
  }
  private func mark(_ symbol: String) -> some View {
    Image(systemName: symbol).font(.system(size: 8, weight: .bold)).foregroundStyle(paleInk)
      .frame(width: 16, height: 14).background(paleFill, in: Capsule()).padding(4)
      .accessibilityHidden(true)
  }
}
