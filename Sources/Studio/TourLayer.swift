import AppKit
import Combine
import DictationCore
import SwiftUI

/// What is above what while the tour runs. The dim layer covers the menu bar and the Dock. The
/// practice window, the real bar, the card, the line of highlighting and "Show me" are above it.
/// The snap picker is far above all of them.
enum TourLevel {
  private static func above(_ n: Int) -> NSWindow.Level {
    NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + n)
  }
  static let dim = above(1), practice = above(2), bar = above(3), card = above(4)
  static let line = above(5), demo = above(6)
}

/// Where everything of the tour goes on its display. y goes up, as macOS counts.
struct TourLayout: Equatable {
  var practice: CGRect, hole: CGRect?, card: CGRect
  static func make(
    target: TourTarget, screen: CGRect, visible: CGRect, bar: CGRect, icon: CGRect?, card: CGSize
  ) -> TourLayout {
    let practice = TourWindow.frame(in: visible)
    let hole: CGRect? =
      switch target {
      case .textBox: TourWindow.place(TourWindow.textBox, in: practice).insetBy(dx: -6, dy: -6)
      case .picture: TourWindow.place(TourWindow.picture, in: practice).insetBy(dx: -6, dy: -6)
      case .bar: bar.insetBy(dx: -10, dy: -8).intersection(screen)
      case .menuIcon: icon.flatMap { screen.intersects($0) ? $0.insetBy(dx: -6, dy: -3) : nil }
      }
    // The bar opens under the pointer. The card keeps clear of it from the start, so it stays put.
    let width = max(bar.width, 260)
    let open = CGRect(
      x: bar.midX - width / 2, y: bar.minY, width: width, height: max(bar.height, 74))
    return TourLayout(
      practice: practice, hole: hole,
      card: TourPlace.card(
        card, hole: target == .bar ? open : hole, avoid: [practice, open], screen: visible))
  }
  /// In the places of a view that covers the display: from its top left.
  static func inView(_ rect: CGRect, screen: CGRect) -> CGRect {
    CGRect(
      x: rect.minX - screen.minX, y: screen.maxY - rect.maxY, width: rect.width, height: rect.height)
  }
}

/// The windows of the tour: the dim layer, the practice window, the card and "Show me".
@MainActor final class TourLayer {
  private let s: Studio
  private let bar: () -> NSWindow?
  private let icon: () -> CGRect?
  /// Puts the app's own window away, so it is not in the way.
  private let stepAside: () -> Void
  /// Tests keep the windows unseen and leave the pointer and keyboard alone.
  private let unseen: Bool
  let stage = TourStage()
  private(set) var screen: NSScreen?
  private(set) var dim: NSPanel?, practice: NSPanel?, card: NSPanel?, demo: NSPanel?
  private var asking = false, demoShows: Double?
  private var frames = [CGRect]()
  private var changes: AnyCancellable?, pending = false
  private var observers = [(NotificationCenter, NSObjectProtocol)](), monitors = [Any]()
  private var activate: () -> Void

  /// Never in a snap or a video. The practice window is, because the picture in it is snapped.
  var hidden: [CGWindowID] { [dim, card, demo].compactMap { $0?.captureID } }

  init(
    _ s: Studio, bar: @escaping () -> NSWindow?, icon: @escaping () -> CGRect? = { nil },
    stepAside: @escaping () -> Void = {}, activate: @escaping () -> Void = {}, unseen: Bool = false
  ) {
    (self.s, self.bar, self.icon, self.stepAside, self.unseen) = (s, bar, icon, stepAside, unseen)
    self.activate = activate
    let others = s.ownWindows
    s.ownWindows = { [weak self] in others() + (self?.hidden ?? []) }
    s.onTour = { [weak self] in self?.follow() }
    s.onTourActivate = { [weak self] in self?.activate() }
  }

  /// Puts every window where it belongs now. Closes them all when the tour is over.
  func follow() {
    guard s.touring else { return close() }
    let fresh = screen == nil
    if fresh { open() }
    guard let screen else { return }
    s.reducesMotion = unseen ? s.reducesMotion : NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    stage.reducesMotion = s.reducesMotion
    let appearance = (s.library.preferences.appearance ?? .dark).native
    if s.tourAsking {
      let panel = card ?? make(TourAskView(s: s), level: TourLevel.card)
      card = panel
      asking = true
      panel.appearance = appearance
      let size = panel.contentView?.fittingSize ?? .zero
      let at = TourPlace.card(size, hole: nil, avoid: [], screen: screen.visibleFrame)
      return show(panel, at)
    }
    guard let tour = s.tour else { return }
    if asking {
      card?.close()
      card = nil
      asking = false
    }
    let card = card ?? make(TourCardView(s: s), level: TourLevel.card)
    self.card = card
    card.appearance = appearance
    card.contentView?.layoutSubtreeIfNeeded()
    let size = card.contentView?.fittingSize ?? .zero
    let barFrame = bar()?.frame ?? .zero
    let layout = TourLayout.make(
      target: tour.target, screen: screen.frame, visible: screen.visibleFrame, bar: barFrame,
      icon: icon(), card: size)
    // A click on it brings OpenCapture to the front, and with that a tour that stepped aside.
    let practice =
      practice ?? make(TourPracticeView(s: s), level: TourLevel.practice, activates: true)
    self.practice = practice
    practice.appearance = appearance
    if s.tourAside {
      // An ordinary window now, so it can be covered, and a click on it brings the tour back.
      practice.level = .normal
      bar()?.level = .floating
      dim?.orderOut(nil)
      card.orderOut(nil)
      demo?.orderOut(nil)
      return
    }
    practice.level = TourLevel.practice
    let dim = dim ?? make(TourDimView(stage: stage), level: TourLevel.dim)
    self.dim = dim
    bar()?.level = TourLevel.bar
    show(dim, screen.frame)
    show(practice, layout.practice)
    let hole = layout.hole.map { TourLayout.inView($0, screen: screen.frame) }
    // With nothing to light the spotlight closes where it was.
    stage.hole = hole ?? CGRect(x: stage.hole.midX, y: stage.hole.midY, width: 0, height: 0)
    // The bar is hidden while you pick what to snap.
    if bar()?.isVisible == true { bar()?.orderFrontRegardless() }
    show(card, layout.card)
    followDemo(screen, hole: stage.hole, layout: layout)
  }
  private func followDemo(_ screen: NSScreen, hole: CGRect, layout: TourLayout) {
    guard let started = s.demoStarted else {
      demo?.close()
      demo = nil
      demoShows = nil
      return
    }
    guard demo == nil || demoShows != started else { return }
    demo?.close()
    let textBox = TourLayout.inView(
      TourWindow.place(TourWindow.textBox, in: layout.practice), screen: screen.frame)
    let panel = make(TourDemoView(s: s, target: hole, textBox: textBox), level: TourLevel.demo)
    panel.ignoresMouseEvents = true
    demo = panel
    demoShows = started
    show(panel, screen.frame)
  }
  private func show(_ panel: NSPanel, _ frame: CGRect) {
    if panel.frame != frame { panel.setFrame(frame, display: true) }
    if !panel.isVisible || panel === card { panel.orderFrontRegardless() }
  }
  private func make<Content: View>(
    _ view: Content, level: NSWindow.Level, activates: Bool = false
  ) -> NSPanel {
    let panel = TourPanel(
      contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
      styleMask: activates ? .borderless : [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.level = level
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    // Said outright, so the see-through hole takes the click too, and no other app gets it.
    panel.ignoresMouseEvents = false
    if unseen {
      panel.alphaValue = 0
      panel.ignoresMouseEvents = true
    }
    let host = WidgetHost(rootView: view)
    host.sizingOptions = [.intrinsicContentSize]
    panel.contentView = host
    return panel
  }
  private func open() {
    let pointer = NSEvent.mouseLocation
    screen =
      NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
    frames = NSScreen.screens.map(\.frame)
    stepAside()
    stage.hole = .zero
    changes = s.objectWillChange.sink { [weak self] _ in self?.followSoon() }
    guard !unseen else { return }
    func watch(_ center: NotificationCenter, _ name: Notification.Name, _ run: @escaping @MainActor (Notification) -> Void) {
      observers.append(
        (center, center.addObserver(forName: name, object: nil, queue: .main) { note in
          MainActor.assumeIsolated { run(note) }
        }))
    }
    watch(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in
      // The Dock coming and going posts this too.
      guard let self, NSScreen.screens.map(\.frame) != self.frames else { return }
      self.s.endTour(.interrupted)
    }
    watch(NSWorkspace.shared.notificationCenter, NSWorkspace.didActivateApplicationNotification) {
      [weak self] note in
      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
      if app?.processIdentifier != getpid() { self?.s.tourStepAside() }
    }
    watch(.default, NSApplication.didBecomeActiveNotification) { [weak self] _ in self?.s.tourReturn() }
    let escape: (NSEvent) -> Bool = { [weak self] event in
      guard event.keyCode == 53 else { return false }
      self?.s.tourEscape()
      return true
    }
    // While it runs Esc ends it, whichever app has the keyboard. The question only takes its own.
    if let global = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
      MainActor.assumeIsolated {
        if self?.s.tourShowing == true { _ = escape(event) }
      }
    }) { monitors.append(global) }
    if let local = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { event in
      MainActor.assumeIsolated { _ = escape(event) }
      return event
    }) { monitors.append(local) }
  }
  /// Several changes come together, and the views have to hear of them first.
  private func followSoon() {
    guard !pending else { return }
    pending = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.pending = false
      if self.screen != nil { self.follow() }
    }
  }
  private func close() {
    guard screen != nil else { return }
    screen = nil
    changes = nil
    observers.forEach { $0.0.removeObserver($0.1) }
    observers = []
    monitors.forEach(NSEvent.removeMonitor)
    monitors = []
    for panel in [dim, practice, card, demo] {
      panel?.orderOut(nil)
      panel?.close()
    }
    (dim, practice, card, demo) = (nil, nil, nil, nil)
    (asking, demoShows) = (false, nil)
    bar()?.level = .floating
  }
}

/// Takes no keyboard by itself, so the app in front keeps it.
private final class TourPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
