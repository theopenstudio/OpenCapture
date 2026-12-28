import AppKit
import SwiftUI

/// Tooltips for the widget, the menu bar tray, the camera shelf and the snap picker.
/// macOS shows its own only in the app that is in front, and OpenSpeech rarely is.
@MainActor final class Tips {
  static let shared = Tips()
  static let wait = 0.35, linger = 0.4
  private struct Spot {
    weak var view: NSView?
    var text: String
  }
  private var spots = [Spot]()
  private weak var current: NSView?
  private var since = 0.0, left = -10.0, dismissed = false
  private(set) var shown: String?
  /// Whether the pointer is still on the view. Views can go away without saying so.
  var holds: (NSView) -> Bool = { view in
    guard let window = view.window, window.isVisible else { return false }
    let point = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
    return view.visibleRect.contains(point)
  }
  var present: ((String, NSView) -> Void)?
  private var panel: NSPanel?
  private var timer: Timer?, clicks: Any?
  /// Left out of every snap, like the widget it belongs to.
  var window: CGWindowID? {
    guard let panel, panel.windowNumber > 0 else { return nil }
    return CGWindowID(panel.windowNumber)
  }

  func enter(_ view: NSView, _ text: String) {
    leave(view)
    spots.append(Spot(view: view, text: text))
    watch()
  }
  func leave(_ view: NSView) { spots.removeAll { $0.view === view || $0.view == nil } }
  /// A button can change its meaning under the pointer, as Pause does.
  func change(_ view: NSView, to text: String) {
    guard let index = spots.firstIndex(where: { $0.view === view }), spots[index].text != text
    else { return }
    spots[index].text = text
    if current === view, shown != nil { show(spots[index]) }
  }
  /// Gone once the person clicks or scrolls, until the pointer is on something else.
  func dismiss() {
    dismissed = true
    hide()
  }
  func tick(_ now: Double) {
    spots.removeAll { $0.view.map { !holds($0) } ?? true }
    // A button on a row has its own words. The smallest one under the pointer speaks.
    let area = { (spot: Spot) in spot.view.map { $0.bounds.width * $0.bounds.height } ?? 0 }
    guard let spot = spots.min(by: { area($0) < area($1) }), let view = spot.view else {
      if shown != nil { left = now }
      current = nil
      return hide()
    }
    if view !== current {
      if shown != nil { left = now }
      hide()
      (current, since, dismissed) = (view, now, false)
    }
    // Moving along a row of buttons does not wait again for each of them.
    if shown == nil, !dismissed, now - since >= Self.wait || now - left < Self.linger {
      show(spot)
    }
  }

  private func show(_ spot: Spot) {
    guard let view = spot.view else { return }
    shown = spot.text
    if let present { present(spot.text, view) } else { open(spot.text, over: view) }
  }
  private func hide() {
    shown = nil
    panel?.orderOut(nil)
  }
  private func watch() {
    guard timer == nil, present == nil else { return }
    let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.tick(ProcessInfo.processInfo.systemUptime)
        if self.spots.isEmpty { self.rest() }
      }
    }
    // Also while a menu is open or a list scrolls.
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
    clicks = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .scrollWheel]
    ) { [weak self] event in
      MainActor.assumeIsolated { self?.dismiss() }
      return event
    }
  }
  private func rest() {
    timer?.invalidate()
    timer = nil
    if let clicks { NSEvent.removeMonitor(clicks) }
    clicks = nil
  }
  private func open(_ text: String, over view: NSView) {
    guard let window = view.window, let screen = window.screen ?? NSScreen.main else { return }
    let panel = self.panel ?? Self.makePanel()
    self.panel = panel
    let host = NSHostingView(rootView: TipView(text: text))
    host.sizingOptions = []
    panel.contentView = host
    let anchor = window.convertToScreen(view.convert(view.visibleRect, to: nil))
    // Above whatever it explains, including the picker that covers the screen.
    panel.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
    panel.setFrame(
      TipPlace.frame(TipView.size(text), over: anchor, in: screen.frame), display: true)
    panel.orderFrontRegardless()
  }
  private static func makePanel() -> NSPanel {
    let panel = NSPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: true)
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hidesOnDeactivate = false
    // It must never take the click or the hover meant for what is under it.
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    return panel
  }
}

enum TipPlace {
  static let gap: CGFloat = 5, edge: CGFloat = 4
  /// Toward the middle of the screen: over the widget, under the menu bar tray.
  static func frame(_ size: NSSize, over anchor: NSRect, in screen: NSRect) -> NSRect {
    let above = anchor.midY < screen.midY
    let x = min(
      max(anchor.midX - size.width / 2, screen.minX + edge), screen.maxX - size.width - edge)
    return NSRect(
      x: x.rounded(), y: (above ? anchor.maxY + gap : anchor.minY - gap - size.height).rounded(),
      width: size.width, height: size.height)
  }
}

struct TipView: View {
  static let most: CGFloat = 240
  let text: String
  static func size(_ text: String) -> NSSize {
    let box = (text as NSString).boundingRect(
      with: NSSize(width: most, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .medium)])
    return NSSize(width: box.width.rounded(.up) + 20, height: box.height.rounded(.up) + 10)
  }
  var body: some View {
    let size = Self.size(text)
    Text(text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 8).frame(width: size.width, height: size.height)
      .background(night, in: RoundedRectangle(cornerRadius: 7))
      .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.22)))
      .environment(\.colorScheme, .dark)
  }
}

extension View {
  /// Says what a control does when the pointer rests on it, whichever app is in front.
  func tip(_ text: String) -> some View {
    background(TipArea(text: text).accessibilityHidden(true)).accessibilityHint(text)
  }
}
private struct TipArea: NSViewRepresentable {
  let text: String
  func makeNSView(context: Context) -> PointerView { PointerView() }
  func updateNSView(_ view: PointerView, context: Context) {
    let text = text
    view.changed = { [weak view] inside in
      guard let view else { return }
      if inside { Tips.shared.enter(view, text) } else { Tips.shared.leave(view) }
    }
    Tips.shared.change(view, to: text)
  }
}
