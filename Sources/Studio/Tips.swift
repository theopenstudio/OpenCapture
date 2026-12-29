import AppKit
import SwiftUI

/// What a control is called, and the person's own keys for it.
struct Tip: Equatable, ExpressibleByStringInterpolation {
  var name: String
  var keys = ""
  /// The keys are held down, not pressed.
  var hold = false
  init(_ name: String, keys: String? = nil, hold: Bool = false) {
    (self.name, self.keys, self.hold) = (name, keys ?? "", hold && keys != nil)
  }
  init(stringLiteral name: String) { self.init(name) }
  /// One key cap for each modifier, and one for the key itself.
  var caps: [String] {
    var rest = Substring(keys), caps = [String]()
    while let first = rest.first, "⌃⌥⇧⌘".contains(first) {
      caps.append(String(first))
      rest = rest.dropFirst()
    }
    if rest.hasPrefix("fn") {
      caps.append("fn")
      rest = rest.dropFirst(2)
    }
    return rest.isEmpty ? caps : caps + [String(rest)]
  }
  /// For VoiceOver.
  var spoken: String { keys.isEmpty ? name : "\(name), \(hold ? "hold " : "")\(keys)" }
}

/// Tooltips for the widget, the menu bar tray, the camera shelf and the snap picker.
/// macOS shows its own only in the app that is in front, and OpenCapture rarely is.
@MainActor final class Tips {
  static let shared = Tips()
  /// Short enough to feel at once, long enough that a pointer passing over shows nothing.
  static let wait = 0.1
  /// Right after a tip, the next one does not wait.
  static let linger = 0.4
  /// A tip stays this long over the gap between two controls, so it does not blink.
  static let grace = 0.08
  static let fadeIn = 0.09, fadeOut = 0.08
  private struct Spot {
    weak var view: NSView?
    var tip: Tip
  }
  private var spots = [Spot]()
  private weak var current: NSView?
  private var since = 0.0, left = -10.0, gone: Double?, dismissed = false
  private(set) var shown: Tip?
  /// Whether the pointer is still on the view. Views can go away without saying so.
  var holds: (NSView) -> Bool = { view in
    guard let window = view.window, window.isVisible else { return false }
    let point = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
    return view.visibleRect.contains(point)
  }
  /// With Reduce Motion a tip is simply there, and then not.
  var still: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  var present: ((Tip, NSView) -> Void)?
  private var panel: NSPanel?
  private var timer: Timer?, clicks: Any?
  /// Left out of every snap, like the widget it belongs to.
  var window: CGWindowID? {
    guard let panel, panel.windowNumber > 0 else { return nil }
    return CGWindowID(panel.windowNumber)
  }

  func enter(_ view: NSView, _ tip: Tip) {
    leave(view)
    spots.append(Spot(view: view, tip: tip))
    watch()
  }
  func leave(_ view: NSView) { spots.removeAll { $0.view === view || $0.view == nil } }
  /// A button can change its meaning under the pointer, as Pause does.
  func change(_ view: NSView, to tip: Tip) {
    guard let index = spots.firstIndex(where: { $0.view === view }), spots[index].tip != tip
    else { return }
    spots[index].tip = tip
    if current === view, shown != nil { show(spots[index]) }
  }
  /// Gone once the person clicks or scrolls, until the pointer is on something else.
  func dismiss() {
    dismissed = true
    hide(fading: false)
  }
  func tick(_ now: Double) {
    spots.removeAll { $0.view.map { !holds($0) } ?? true }
    // A button on a row has its own words. The smallest one under the pointer speaks.
    let area = { (spot: Spot) in spot.view.map { $0.bounds.width * $0.bounds.height } ?? 0 }
    guard let spot = spots.min(by: { area($0) < area($1) }), let view = spot.view else {
      current = nil
      guard shown != nil else { return }
      let start = gone ?? now
      gone = start
      if now - start >= Self.grace {
        left = now
        hide(fading: true)
      }
      return
    }
    gone = nil
    let moved = view !== current
    if moved { (current, since, dismissed) = (view, now, false) }
    // Moving along a row of buttons does not wait again for each of them.
    let warm = shown != nil || now - left < Self.linger
    if !dismissed, shown == nil ? warm || now - since >= Self.wait : moved { show(spot) }
  }

  private func show(_ spot: Spot) {
    guard let view = spot.view else { return }
    let fresh = shown == nil
    shown = spot.tip
    if let present { present(spot.tip, view) } else { open(spot.tip, over: view, fading: fresh) }
  }
  private func hide(fading: Bool) {
    shown = nil
    gone = nil
    guard let panel, panel.isVisible else { return }
    guard fading, !still() else { return panel.orderOut(nil) }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = Self.fadeOut
      panel.animator().alphaValue = 0
    } completionHandler: { [weak self] in
      MainActor.assumeIsolated { if self?.shown == nil { panel.orderOut(nil) } }
    }
  }
  private func watch() {
    guard timer == nil, present == nil else { return }
    // Often enough that a tip is not late by more than one frame. It runs only over a control.
    let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.tick(ProcessInfo.processInfo.systemUptime)
        if self.spots.isEmpty, self.shown == nil { self.rest() }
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
  private func open(_ tip: Tip, over view: NSView, fading: Bool) {
    guard let window = view.window, let screen = window.screen ?? NSScreen.main else { return }
    let panel = self.panel ?? Self.makePanel()
    self.panel = panel
    let host = NSHostingView(rootView: TipView(tip: tip))
    host.sizingOptions = []
    panel.contentView = host
    let anchor = window.convertToScreen(view.convert(view.visibleRect, to: nil))
    // Above whatever it explains, including the picker that covers the screen.
    panel.level = NSWindow.Level(rawValue: window.level.rawValue + 1)
    panel.setFrame(
      TipPlace.frame(TipView.size(tip), over: anchor, in: screen.frame), display: true)
    // Only a tip that was not there fades in. From one control to the next it just moves.
    let fade = fading && !still()
    panel.alphaValue = fade ? 0 : 1
    panel.orderFrontRegardless()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = fade ? Self.fadeIn : 0
      panel.animator().alphaValue = 1
    }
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

/// The widget's night, its hairline and its round ends, with keys as keys.
struct TipView: View {
  static let most: CGFloat = 240, height: CGFloat = 26
  private static let side: CGFloat = 11, apart: CGFloat = 8, between: CGFloat = 3, cap: CGFloat = 17
  let tip: Tip
  private static func words(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight) -> NSSize {
    let box = (text as NSString).boundingRect(
      with: NSSize(width: most, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)])
    return NSSize(width: box.width.rounded(.up), height: box.height.rounded(.up))
  }
  private static func capWidth(_ key: String) -> CGFloat {
    max(cap, words(key, 11, .medium).width + 9)
  }
  /// Everything right of the name, with the room before it.
  private static func keysWidth(_ tip: Tip) -> CGFloat {
    guard !tip.caps.isEmpty else { return 0 }
    let hold = tip.hold ? words("hold", 11, .medium).width + 5 : 0
    return apart + hold + tip.caps.map(capWidth).reduce(0, +) + between * CGFloat(tip.caps.count - 1)
  }
  static func size(_ tip: Tip) -> NSSize {
    let name = words(tip.name, 12, .semibold)
    // Keys reach nearer to the round end than words do.
    let right = tip.caps.isEmpty ? side : 5
    return NSSize(
      width: name.width + keysWidth(tip) + side + right, height: max(height, name.height + 10))
  }
  var body: some View {
    let size = Self.size(tip), name = Self.words(tip.name, 12, .semibold)
    let round = min(size.height / 2, 13)
    HStack(spacing: 0) {
      Text(tip.name).font(.system(size: 12, weight: .semibold))
        .fixedSize(horizontal: false, vertical: true).frame(width: name.width, alignment: .leading)
      if !tip.caps.isEmpty {
        HStack(spacing: Self.between) {
          if tip.hold {
            Text("hold").font(.system(size: 11, weight: .medium))
              .foregroundStyle(.white.opacity(0.62)).fixedSize().padding(.trailing, 2)
          }
          ForEach(Array(tip.caps.enumerated()), id: \.offset) { _, key in
            Text(key).font(.system(size: 11, weight: .medium)).fixedSize()
              .foregroundStyle(.white.opacity(0.85))
              .frame(width: Self.capWidth(key), height: Self.cap)
              .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 5))
          }
        }.padding(.leading, Self.apart)
      }
    }.foregroundStyle(.white)
      .padding(.leading, Self.side).padding(.trailing, tip.caps.isEmpty ? Self.side : 5)
      .frame(width: size.width, height: size.height)
      .background(night, in: RoundedRectangle(cornerRadius: round))
      .overlay(RoundedRectangle(cornerRadius: round).strokeBorder(.white.opacity(0.17)))
      .environment(\.colorScheme, .dark)
  }
}

extension View {
  /// Says what a control does when the pointer rests on it, whichever app is in front.
  func tip(_ name: String) -> some View { tip(Tip(name)) }
  func tip(_ tip: Tip) -> some View {
    background(TipArea(tip: tip).accessibilityHidden(true)).accessibilityHint(tip.spoken)
  }
}
private struct TipArea: NSViewRepresentable {
  let tip: Tip
  func makeNSView(context: Context) -> PointerView { PointerView() }
  func updateNSView(_ view: PointerView, context: Context) {
    let tip = tip
    view.changed = { [weak view] inside in
      guard let view else { return }
      if inside { Tips.shared.enter(view, tip) } else { Tips.shared.leave(view) }
    }
    Tips.shared.change(view, to: tip)
  }
}
