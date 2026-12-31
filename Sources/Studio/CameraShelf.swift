import AppKit
import Combine
import SwiftUI

/// Where the shelf sits on a display, in macOS's own places (counted from the bottom left).
enum CameraPlace {
  /// What hangs from the top of a display without a camera housing.
  static let pill = NSSize(width: 58, height: 22)
  /// How far the number peeks out under a camera housing, where no menu bar item is.
  static let chin: CGFloat = 16
  /// The open shelf starts as a sliver this high.
  static let sliver: CGFloat = 5
  static let width: CGFloat = 420
  /// The camera housing, from the free areas on either side of it. Only their sizes are used,
  /// so it does not matter how macOS counts their places.
  static func housing(screen: NSRect, top: CGFloat, left: NSRect?, right: NSRect?) -> NSRect? {
    guard top > 0, let left, let right else { return nil }
    let width = screen.width - left.width - right.width
    guard width > 0 else { return nil }
    return NSRect(x: screen.minX + left.width, y: screen.maxY - top, width: width, height: top)
  }
  /// What waits to be pointed at: the housing, with its number under it, or a small pill.
  static func closed(screen: NSRect, housing: NSRect?, count: Int) -> NSRect {
    if let housing {
      guard count > 0 else { return housing }
      return NSRect(
        x: housing.minX, y: housing.minY - chin, width: housing.width,
        height: housing.height + chin)
    }
    return NSRect(
      x: (screen.midX - pill.width / 2).rounded(), y: screen.maxY - pill.height, width: pill.width,
      height: pill.height)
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
      .merge(
        with: studio.snaps.$snaps.map { _ in () }, studio.snaps.$archived.map { _ in () },
        studio.$library.map { _ in () }, studio.prompts.$prompts.map { _ in () })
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
  /// How many the closed tab last said, and how often the number has gone up in front of someone.
  private var counted: Int?
  private(set) var bumps = 0
  /// With Reduce Motion nothing bumps.
  var still: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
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
    let count = ShelfDrop.groups(studio).count
    let shows = CameraPlace.shows(
      enabled: enabled, snapping: snapping, housing: housing != nil, snaps: isOpen || count > 0)
    // The next one to arrive is one more than none.
    if count == 0, !isOpen { counted = 0 }
    if !shows { return hide() }
    if !isOpen { rest(count: count) }
  }
  func remove() {
    hide()
    panel.close()
  }
  private func hide() {
    if isOpen { studio.shelfPlayer.stop() }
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
    studio.shelfPlayer.stop()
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
  private func rest(count: Int) {
    if let counted, count > counted, !still() { bumps += 1 }
    counted = count
    host.rootView = AnyView(
      ShelfTab(count: count, housing: housing?.height, bumps: bumps) { [weak self] in self?.open() })
    // A pill over a light menu bar needs its edge. A housing has its own.
    panel.hasShadow = housing == nil
    // It can close while still dropping, and only an animation of no length stops the drop.
    let closed = CameraPlace.closed(screen: screen, housing: housing, count: count)
    NSAnimationContext.runAnimationGroup { motion in
      motion.duration = 0
      panel.animator().setFrame(closed, display: true)
    }
    panel.setFrame(closed, display: true)
    reveal()
    show(panel)
  }
  private func close() {
    if isOpen { studio.shelfPlayer.stop() }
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
      CameraPlace.open(screen: screen, housing: housing, height: max(lip, CameraPlace.sliver)),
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

/// Closed: the number of captures on the shelf, hanging from the top of the display or peeking out
/// under the camera housing. With nothing on it, only the housing itself waits.
struct ShelfTab: View {
  let count: Int
  /// The height of the camera housing, or nil on a display without one.
  let housing: CGFloat?
  /// Goes up with the number, for a short bump.
  var bumps = 0
  let open: () -> Void
  @ViewState private var big = false
  static func name(_ count: Int) -> String {
    count == 0 ? "Shelf, empty" : count == 1 ? "Shelf, 1 capture" : "Shelf, \(count) captures"
  }
  var body: some View {
    Group {
      if let housing {
        VStack(spacing: 0) {
          UnevenRoundedRectangle(bottomLeadingRadius: 4, bottomTrailingRadius: 4).fill(.black)
            .frame(height: housing)
          if count > 0 {
            number(size: 10, icon: 8.5).padding(.horizontal, 8).frame(height: CameraPlace.chin)
              .background(edged(8).fill(.black)).overlay(edged(8).stroke(.white.opacity(0.28)))
          }
        }.frame(maxHeight: .infinity, alignment: .top)
      } else {
        number(size: 12, icon: 10.5).frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(edged(11).fill(night))
          .overlay(edged(11).strokeBorder(.white.opacity(0.34)))
      }
    }
    .contentShape(Rectangle())
    .onTapGesture(perform: open)
    .tip("Show your snaps")
    .accessibilityElement()
    .accessibilityLabel(Self.name(count))
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { open() }
    // The view is new after the shelf was open, so it looks when it appears as well.
    .task(id: bumps) {
      guard bumps > 0 else { return }
      withAnimation(.easeOut(duration: 0.12)) { big = true }
      try? await Task.sleep(nanoseconds: 140_000_000)
      withAnimation(.easeIn(duration: 0.18)) { big = false }
    }
  }
  private func edged(_ radius: CGFloat) -> UnevenRoundedRectangle {
    UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
  }
  private func number(size: CGFloat, icon: CGFloat) -> some View {
    HStack(spacing: 5) {
      Image(systemName: "rectangle.stack.fill").font(.system(size: icon, weight: .semibold))
      Text(count > 99 ? "99+" : "\(count)").font(.system(size: size, weight: .bold)).monospacedDigit()
    }.foregroundStyle(paleFill).fixedSize().scaleEffect(big ? 1.22 : 1)
  }
}

/// Which snaps the shelf shows: the recording's own, or all of them.
enum ShelfFilter { case last, all }

/// Membership comes from the original files, never proximity in time. A standalone snap
/// stays a capture of its own even if it was made in the same second as a recording.
struct ShelfCapture: Identifiable {
  let id: String
  let made: Date
  var items: [Snap]
  let protected: Set<String>
  let prompt: Shelf?
  var cover: Snap { items.first { $0.kind == .video } ?? items[0] }
  var transcript: String { prompt?.words ?? "" }
  var files: [URL] {
    var pending = Set(items.map(\.id))
    let ordered = prompt?.shots.map(\.url).filter { pending.remove($0.path) != nil } ?? []
    return ordered + items.reversed().filter { pending.contains($0.id) }.map(\.url)
  }
  func age(at now: Date) -> String {
    let seconds = max(0, Int(now.timeIntervalSince(made)))
    if seconds < 60 { return "\(seconds)s ago" }
    if seconds < 3600 { return "\(seconds / 60)m ago" }
    if seconds < 86400 { return "\(seconds / 3600)h ago" }
    return made.formatted(.dateTime.month(.abbreviated).day())
  }

  var clearable: [Snap] { items.filter { !$0.pinned && !protected.contains($0.id) } }
  var pinned: Bool { items.contains { $0.pinned || protected.contains($0.id) } }
  var title: String {
    let time = made.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    return (id.hasPrefix("/") ? "Snap · " : "Recording · ") + time
  }

  static func groups(
    snaps: [Snap], recent: [Snap], held: Shelf?, last: Shelf?, kept: [Shelf], archived: (URL) -> Bool = { _ in false }
  ) -> [ShelfCapture] {
    let prompts = [held, last].compactMap { $0 } + kept
    let pins = Set(prompts.filter(\.pinned).map(\.id))
    var source = [String: Shelf]()
    var extra = [Snap]()
    var protected = Set<String>()
    var owner = [String: String](), dates = [String: Date]()
    for prompt in prompts {
      let id = (prompt.take ?? prompt.id).uuidString
      dates[id] = dates[id] ?? prompt.made
      if source[id] == nil { source[id] = prompt }
      for shot in prompt.shots {
        let key = shot.url.path
        if pins.contains(prompt.id) { protected.insert(key) }
        if owner[key] == nil {
          owner[key] = id
          // Highlight pictures live in the prompt folder, outside the standalone snap list.
          if shot.url.deletingLastPathComponent().path == prompt.folder?.path, !archived(shot.url) {
            extra.append(Snap(url: shot.url, kind: shot.isVideo ? .video : .picture, made: prompt.made))
          }
        }
      }
    }
    // A video and its accompanying pictures may only be known to the last-take list.
    let current = recent.lazy.compactMap { owner[$0.id] }.first ?? "recent"
    var seen = Set<String>()
    let all = (recent + snaps + extra).filter { seen.insert($0.id).inserted }
    for item in recent where owner[item.id] == nil { owner[item.id] = current }
    let members = Dictionary(grouping: all) { owner[$0.id] ?? $0.id }
    return members.map { id, items in
      ShelfCapture(id: id, made: dates[id] ?? items.map(\.made).max()!, items: SnapList.shelf(items),
                   protected: protected, prompt: source[id])
    }.sorted { left, right in
      if left.pinned != right.pinned { return left.pinned }
      return (left.made, left.id) > (right.made, right.id)
    }
  }
}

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
  /// The thumbnail the pointer is on.
  @ViewState private var over: String?
  /// The choice between the last recording and all of them was there, so it stays.
  @ViewState private var chose: Bool
  /// Goes up when the last thumbnail of the strip left, which may move the one before it.
  @ViewState private var looks = 0
  @ObservedObject private var player: ShelfPlayer
  @ObservedObject private var prompts: PromptStore

  init(
    s: Studio, store: SnapStore, lip: CGFloat, scrolls: Bool = true, filter: ShelfFilter = .all,
    picked: String? = nil, over: String? = nil, close: @escaping () -> Void
  ) {
    (self.s, self.store, self.lip, self.scrolls, self.close) = (s, store, lip, scrolls, close)
    player = s.shelfPlayer
    prompts = s.prompts
    _over = ViewState(initialValue: over)
    _filter = ViewState(initialValue: filter)
    _chose = ViewState(initialValue: !Self.recent(s).isEmpty)
    // The last one is picked, ready to drag.
    _picked = ViewState(
      initialValue: picked ?? (filter == .last ? Self.recent(s).first?.id : nil))
  }
  /// What the running recording has captured, or else what the last one saved. Newest first.
  static func recent(_ s: Studio) -> [Snap] {
    (s.recordsNow
      ? s.captured.reversed().compactMap { $0.url.flatMap(s.snap(at:)) }
      : s.lastTake.compactMap { s.snap(at: $0.url) })
      .filter { !s.snaps.isArchived($0.url) }
  }
  static func groups(_ s: Studio) -> [ShelfCapture] {
    ShelfCapture.groups(snaps: s.snaps.shelved, recent: recent(s), held: s.shelf,
                        last: s.pastedShelf, kept: s.prompts.prompts, archived: s.snaps.isArchived)
  }
  static func opens(_ s: Studio, byItself: Bool) -> ShelfFilter {
    (byItself || s.recordsNow) && !recent(s).isEmpty ? .last : .all
  }
  /// Says how tall it wants to be, whatever the height of the panel is at that moment.
  func measured(_ report: @escaping (CGFloat) -> Void) -> some View {
    fixedSize(horizontal: false, vertical: true)
      .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { report($0) }
      .frame(maxHeight: .infinity, alignment: .top)
  }
  var body: some View {
    let recent = Self.recent(s)
    // A recording whose captures are all cleared stays on show: falling through to older ones
    // would put them under a pointer that is still clicking.
    let last = filter == .last && (!recent.isEmpty || chose)
    let groups = Self.groups(s)
    let recentIDs = Set(recent.map(\.id))
    let visible = last ? groups.filter { $0.items.contains { recentIDs.contains($0.id) } } : groups
    let snaps = visible.flatMap(\.items)
    let selected = visible.first { $0.items.contains { $0.id == picked } }
      ?? visible.first { !$0.pinned } ?? visible.first
    let focus = selected?.items.first { $0.id == picked } ?? selected?.cover
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 12) {
        // Undo takes the place of the heading, so nothing below moves.
        if let undo = undoing {
          HStack(spacing: 8) {
            Text(undo.said).foregroundStyle(.white.opacity(0.75))
            Button("Undo") { s.undoShelf() }.fontWeight(.bold).tip("Put it back on the shelf")
              .accessibilityLabel(undo.label)
          }.lineLimit(1)
        } else {
          Text(
            last
              ? "\(recent.count) saved"
              : "\(visible.count) capture\(visible.count == 1 ? "" : "s")"
          )
          .foregroundStyle(.white.opacity(last ? 0.95 : 0.62))
          .fontWeight(last ? .semibold : .regular)
        }
        Spacer()
        Button("Show in Finder") {
          close()
          s.revealSnap(nil)
        }.tip("Open the folder your snaps are in")
        if !snaps.isEmpty {
          Button("Clear Shelf") { clear(groups.flatMap(\.clearable)) }
            .disabled(groups.allSatisfy { $0.clearable.isEmpty })
            .tip("Take all unpinned captures off the shelf. Your files stay.")
        }
        // A recording has its own camera.
        if !s.recordsNow {
          Button("Snap") {
            close()
            s.snap()
          }.buttonStyle(.pale).tip("Take a picture or video of the screen")
            .accessibilityLabel("New snap")
        }
      }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(paleFill)
      if !recent.isEmpty || chose {
        HStack(spacing: 2) {
          choice(s.recordsNow ? "This recording" : "Last recording", .last, on: last)
          choice("All", .all, on: !last)
        }.padding(2).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
      }
      if snaps.isEmpty {
        Text(last ? "Nothing left from this recording." : "Snaps you take appear here.").font(.system(size: 12))
          .foregroundStyle(.white.opacity(0.75)).frame(maxWidth: .infinity, minHeight: 56)
      } else if let selected {
        captureRow(visible.filter(\.pinned), selected: selected, compact: true)
        captureRow(visible.filter { !$0.pinned }, selected: selected, compact: false)
        HStack {
          Text(selected.transcript.isEmpty ? selected.title : selected.transcript)
            .font(.system(size: 12, weight: .medium)).lineLimit(2).truncationMode(.middle)
            .frame(maxWidth: .infinity, alignment: .leading)
          if let prompt = selected.prompt, let saved = prompts.prompts.first(where: { $0.id == prompt.id }) {
            Button { s.pinPrompt(saved.id, !saved.pinned) } label: {
              Image(systemName: saved.pinned ? "pin.fill" : "pin")
            }.buttonStyle(.plain).accessibilityLabel(saved.pinned ? "Unpin capture" : "Pin capture")
          }
        }
        // Keep the controls in place as a recording goes from two attachments to one.
        horizontal(height: 86) {
          HStack(spacing: 6) { ForEach(selected.items) { item($0, in: snaps) } }
        }
      }
      if let snap = focus {
        let spot = "big " + snap.id
        SnapThumb(snap: snap, size: CGSize(width: 392, height: 150), fit: true)
          .overlay { playing(spot) }
          .id(snap.id).dragsSnap(snap).tip("Drag it into another app")
          .accessibilityLabel(SnapList.label(snap))
          .videoActions(snap, spot: spot, player: player)
          .overlay { controls(snap, spot: spot) }
          .pointerWatched { inside in
            if inside { player.rest(snap, at: spot) } else { player.leave(spot) }
          }
        HStack {
          Button("Remove Attachment") { remove(snap, from: snaps) { s.shelveAway($0) } }
            .tip(ShelfRemoval.archiveHelp)
          if let selected {
            Button("Clear Capture") { clear(selected.clearable) }
              .disabled(selected.clearable.isEmpty)
              .tip("Take the unpinned items of this capture off the shelf. Your files stay.")
          }
          Spacer()
          // A circled picture belongs to its prompt, so it cannot be pinned or tossed alone.
          SnapActions(
            s: s, snap: snap, compact: true,
            keeps: store.snaps.contains { $0.id == snap.id },
            shelf: ShelfRemoval(
              archive: { remove(snap, from: snaps) { s.shelveAway($0) } },
              trash: { remove(snap, from: snaps) { s.trashAway($0) } }))
        }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(paleFill)
      }
    }
    .padding(.horizontal, 14).padding(.top, lip + 8).padding(.bottom, 11)
    .frame(width: CameraPlace.width)
    .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20))
    .foregroundStyle(.white).environment(\.colorScheme, .dark)
    .onChange(of: recent.isEmpty) { _, empty in
      if !empty { chose = true }
    }
    .accessibilityElement(children: .contain)
    .accessibilityAction(.escape) { close() }
  }
  private func clear(_ items: [Snap]) {
    player.stop()
    if items.contains(where: { $0.id == picked }) { picked = nil }
    over = nil
    s.archiveSnaps(items)
  }

  @ViewBuilder private func horizontal<Content: View>(
    height: CGFloat, @ViewBuilder content: () -> Content
  ) -> some View {
    if scrolls {
      ScrollView(.horizontal, showsIndicators: false) { content() }.frame(height: height)
    } else {
      content().frame(width: CameraPlace.width - 28, height: height, alignment: .leading).clipped()
    }
  }

  @ViewBuilder private func captureRow(
    _ groups: [ShelfCapture], selected: ShelfCapture, compact: Bool
  ) -> some View {
    if !groups.isEmpty {
      horizontal(height: compact ? 60 : 94) {
        LazyHStack(spacing: 8) {
          ForEach(groups) { group in
            let width: CGFloat = compact ? 96 : 124
            let choose = { picked = group.cover.id }
            VStack(alignment: .leading, spacing: 4) {
              TimelineView(.periodic(from: group.made, by: 1)) { tick in
                HStack(spacing: 3) {
                  if compact { Image(systemName: "pin.fill") }
                  Text(group.age(at: tick.date))
                  Spacer(minLength: 0)
                  Text(group.made, style: .time)
                }.font(.system(size: compact ? 9 : 10, weight: .medium)).monospacedDigit()
                  .lineLimit(1).minimumScaleFactor(0.8)
              }
              SnapThumb(snap: group.cover, size: CGSize(width: width, height: compact ? 40 : 72), badges: false)
                .overlay(alignment: .bottomLeading) {
                  HStack(spacing: 4) {
                    if group.cover.kind == .video { Image(systemName: "play.fill") }
                    Text(group.transcript).lineLimit(compact ? 1 : 2)
                    Spacer(minLength: 0)
                    Text("\(group.items.count)").monospacedDigit()
                  }.font(.system(size: 10, weight: .semibold)).padding(5)
                    .background(.black.opacity(0.68))
                }
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7)
                  .strokeBorder(paleFill, lineWidth: selected.id == group.id ? 2 : 0))
            }.frame(width: width)
              .overlay { CaptureGrip(s: s, files: { group.files }, transcript: group.transcript, clicked: choose) }
              .onHover { if $0 { choose() } }
              .accessibilityElement(children: .ignore)
              .accessibilityLabel(group.title + " " + group.transcript)
              .accessibilityAction { choose() }
          }
        }
      }
    }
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
  private func item(_ snap: Snap, in snaps: [Snap]) -> some View {
    let spot = "strip " + snap.id
    return VStack(alignment: .leading, spacing: 3) {
      SnapThumb(snap: snap, size: CGSize(width: 96, height: 62))
        .overlay { playing(spot) }
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(paleFill, lineWidth: picked == snap.id ? 2 : 0))
      Text(SnapList.caption(snap.made)).font(.system(size: 10.5))
        .foregroundStyle(.white.opacity(0.72)).lineLimit(1)
    }
    .frame(width: 96)
    .contentShape(Rectangle())
    .onTapGesture { picked = snap.id }
    .dragsSnap(snap)
    .tip("Drag it into another app")
    .accessibilityElement()
    .accessibilityLabel(SnapList.label(snap))
    .accessibilityAddTraits(picked == snap.id ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { picked = snap.id }
    .accessibilityAction(named: "Remove Attachment") {
      remove(snap, from: snaps) { s.shelveAway($0) }
    }
    .videoActions(snap, spot: spot, player: player)
    // Over the picture only, and after the drag, so a click on a button is a click.
    .overlay(alignment: .top) {
      ZStack(alignment: .topTrailing) {
        controls(snap, spot: spot)
        if over == snap.id {
          small("archivebox", "Remove Attachment", ShelfRemoval.archiveHelp) {
            remove(snap, from: snaps, underPointer: true) { s.shelveAway($0) }
          }.padding(3)
        }
      }.frame(width: 96, height: 62, alignment: .topTrailing)
    }
    .background(PointerRecheck(tick: looks) { (picked, over) = (snap.id, snap.id) })
    .pointerWatched { inside in
      if inside {
        (picked, over) = (snap.id, snap.id)
        player.rest(snap, at: spot)
      } else {
        if over == snap.id { over = nil }
        player.leave(spot)
      }
    }
  }
  /// What the shelf's Undo is for, if there is anything.
  private var undoing: (said: String, label: String)? {
    if store.trashedLast, !store.tossedRun.isEmpty {
      return ("\(store.tossedRun.count) moved to Trash", "Undo moving to the Trash")
    }
    guard !store.lastArchived.isEmpty else { return nil }
    return ("\(store.lastArchived.count) archived", "Undo archiving")
  }
  /// Takes one off the list and picks the one that moves into its place. `underPointer` when the
  /// button was on the thumbnail itself, so the next one shows its button without a move.
  private func remove(
    _ snap: Snap, from snaps: [Snap], underPointer: Bool = false, by take: (Snap) -> Bool
  ) {
    player.stop()
    guard take(snap) else { return }
    let after = ShelfNext(removing: snap.id, from: snaps.map(\.id))
    if underPointer || picked == snap.id { picked = after.id }
    if underPointer {
      // macOS says nothing when something moves under a pointer that is still.
      over = after.wasLast ? nil : after.id
      if after.wasLast { looks += 1 }
    } else if over == snap.id {
      over = nil
    }
  }
  @ViewBuilder private func playing(_ spot: String) -> some View {
    if player.playing == spot, let picture = player.clip?.picture {
      ClipView(player: picture).clipShape(RoundedRectangle(cornerRadius: 7))
        .accessibilityHidden(true)
    }
  }
  /// Mute and open large while it plays. With Reduce Motion it waits for Play.
  @ViewBuilder private func controls(_ snap: Snap, spot: String) -> some View {
    if player.playing == spot {
      HStack {
        small(
          player.silent ? "speaker.slash.fill" : "speaker.wave.2.fill",
          player.muted ? "Unmute" : "Mute",
          player.hears ? "No sound while you record" : player.muted ? "Unmute" : "Mute"
        ) { player.toggleMute() }
        Spacer()
        small("arrow.up.left.and.arrow.down.right", "Open large", "Open the video large") {
          player.stop()
          close()
          player.open(snap.url)
        }
      }.padding(3).frame(maxHeight: .infinity, alignment: .bottom)
        .onDisappear { player.leave(spot) }
    } else if snap.kind == .video, player.still() {
      small("play.fill", "Play", "Play the video") { player.play(snap, at: spot) }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
  private func small(
    _ icon: String, _ word: String, _ help: String, _ run: @escaping () -> Void
  ) -> some View {
    Button(action: run) {
      Image(systemName: icon).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white)
        .frame(width: 21, height: 19)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.28)))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).tip(help).accessibilityLabel(word)
  }
}

extension View {
  /// The same for VoiceOver, which has no pointer to rest.
  @ViewBuilder @MainActor fileprivate func videoActions(
    _ snap: Snap, spot: String, player: ShelfPlayer
  ) -> some View {
    if snap.kind == .video {
      accessibilityAction(named: player.playing == spot ? "Stop" : "Play") {
        if player.playing == spot { player.stop() } else { player.play(snap, at: spot) }
      }
    } else {
      self
    }
  }
}

/// A snap's picture, with a mark for videos and pins.
struct SnapThumb: View {
  let snap: Snap
  let size: CGSize
  /// The whole picture, where there is room for it.
  var fit: Bool
  let badges: Bool
  @ViewState private var image: NSImage?
  init(snap: Snap, size: CGSize, fit: Bool = false, badges: Bool = true) {
    self.badges = badges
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
      if badges, snap.kind == .video { mark("play.fill") }
    }
    .overlay(alignment: .bottomTrailing) {
      if badges, snap.pinned { mark("pin.fill") }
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
