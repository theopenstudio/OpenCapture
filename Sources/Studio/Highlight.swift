import AppKit
import DictationCore
import SwiftUI

/// The green of the line, the closed circle and its number.
let highlightGreen = Color(red: 0.20, green: 0.84, blue: 0.45)

/// The switch for highlighting, right next to the pill. Green says it is on.
struct HighlightCircle: View {
  @ObservedObject var s: Studio
  let size: CGFloat
  var lit = false
  /// Off where the widget already shows the name itself.
  var tips = true
  static let small: CGFloat = 36, gap: CGFloat = 6
  private var tip: Tip {
    s.highlightOn || s.highlightHeld
      ? Tip("Stop highlighting")
      : Tip("Highlight", keys: s.highlightShortcut?.label, hold: true)
  }
  private struct Named: ViewModifier {
    let tip: Tip?
    func body(content: Content) -> some View {
      if let tip { content.tip(tip) } else { content }
    }
  }
  var body: some View {
    let on = s.highlightOn || s.highlightHeld
    Button {
      s.toggleHighlight()
    } label: {
      ModeIcon(mode: .magic, size: 18)
        .foregroundStyle(on ? AnyShapeStyle(night) : AnyShapeStyle(.white.opacity(0.85)))
        .frame(width: size, height: size)
        .background(.white.opacity(lit && !on ? 0.12 : 0), in: Circle())
        .background(on ? highlightGreen : night, in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(on ? 0.35 : 0.17)))
        .contentShape(Circle())
    }.buttonStyle(.plain).modifier(Named(tip: tips ? tip : nil))
      .accessibilityLabel("Highlight").accessibilityValue(on ? "On" : "Off")
      .accessibilityAddTraits(.isToggle)
  }
}
extension View {
  /// The pill stays in the middle, and the circle sits at its right.
  func besideHighlight(_ s: Studio) -> some View {
    overlay(alignment: .trailing) {
      HighlightCircle(s: s, size: WidgetSize.pill).offset(x: HighlightCircle.gap + WidgetSize.pill)
    }
  }
}

/// What highlighting has to know about the recording that runs.
@MainActor final class Highlighter {
  /// The old Magic Capture keys began this take, so they end it too.
  var byAgent = false
  /// Those highlight from beginning to end, unless the circle turns it off.
  var whole = false
  /// A video of one window is made from that window alone, so nothing over it can be in it.
  var oneWindow = false
  let hint = PointerHint()
}

/// Highlighting is a switch inside a recording. In words, what you circle makes the recording a
/// prompt with pictures. In a video the line itself is recorded.
extension Studio {
  static let highlightKept = "highlightOn"
  /// The keys Magic Capture had: a hold that highlights from beginning to end.
  static let agentTitle = "Speech with highlighting"
  var highlights: Bool { highlightOn || highlightHeld }
  /// Something was circled, or a picture or video was taken, so the words become a prompt.
  var hasCaptures: Bool {
    !captured.isEmpty || missedCircles || lostCircles || salvaging?.kind == .magic
  }
  var highlightShortcut: BindingKey? {
    HighlightShortcut.resolve(chosen: library.preferences.highlightBinding, bindings: keys.bindings)
  }
  /// The key the person picked, while it is in use. Others may not take it.
  var chosenHighlightKey: BindingKey? {
    let own = library.preferences.highlightBinding
    return own == highlightShortcut ? own : nil
  }
  func setUpHighlight() {
    highlightOn = defaults.bool(forKey: Self.highlightKept)
    keys.onHighlight = { [weak self] in
      self?.followPointer()
      self?.explainHighlight()
    }
  }
  /// The circle. During a take that highlights throughout it turns that off as well.
  func toggleHighlight() {
    highlightOn = !(highlightOn || highlightHeld && highlight.whole)
    highlight.whole = false
    defaults.set(highlightOn, forKey: Self.highlightKept)
    followPointer()
    explainHighlight()
  }
  private func explainHighlight() {
    guard highlights, snapState == .filming, phase == .idle, highlight.oneWindow else { return }
    pictureNote("The line can't be in a video of one window", icon: "macwindow")
  }
  func beginHighlight(agent: Bool) {
    highlight.byAgent = agent
    highlight.whole = agent
    agentTake = agent
    startSession()
  }
  /// Keeps `highlightHeld` and `agentTake` true to what is going on.
  func followHighlight() {
    let speaking = phase == .recording || phase == .paused
    let held =
      (speaking || snapState == .filming) && keys.highlighting || speaking && highlight.whole
    if held != highlightHeld { highlightHeld = held }
    guard speaking, salvaging == nil else { return }
    // Holding the key is not enough: a prompt begins with the first circle.
    let prompt = !takesNote && (highlightOn || highlight.whole || hasCaptures)
    // Something is being picked for it right now.
    guard prompt != agentTake, prompt || snapState == .off else { return }
    agentTake = prompt
    onHUD(true)
  }
  var pointerLine: PointerTrail.Line {
    switch phase {
    case .recording:
      guard !cancelling, !takesNote, snapState != .picking else { return .gone }
      // The last ring fades after the key came up.
      return highlights ? .drawn : trail.windows.isEmpty ? .gone : .ready
    case .idle:
      guard snapState == .filming, snapFilmRunning, !highlight.oneWindow else { return .gone }
      // macOS needs a moment to let a window into a video, so they are there from the start.
      return highlights ? .drawn : .ready
    default: return .gone
    }
  }
  /// The key to name under the pointer, or nil when that would be of no use now.
  var hintedKey: String? {
    guard library.preferences.highlightHint ?? true, !highlights, demo == nil else { return nil }
    let speaking = phase == .recording && !cancelling && !takesNote && snapState != .picking
    let filming = phase == .idle && snapState == .filming && snapFilmRunning && !highlight.oneWindow
    return speaking || filming ? highlightShortcut?.label : nil
  }
  func learnHighlight() {
    guard keysReady, phase == .idle else {
      message = "Enable Accessibility and keyboard access before recording a shortcut."
      return
    }
    stopLearning()
    learningHighlight = true
    keys.learn = { [weak self] chord in
      guard let self else { return }
      self.learningHighlight = false
      guard chord != .escape else { return }
      guard chord.key == nil else {
        self.message = "Highlighting needs a key that types nothing. Choose ⌃, ⌥, ⇧, ⌘ or fn."
        return
      }
      guard HighlightShortcut.isFree(chord, self.keys.bindings) else {
        self.message =
          "\(chord.label) is part of the keys for Speech. Choose another one to highlight."
        return
      }
      self.library.preferences.highlightBinding = chord
      self.updateAgentKey()
      self.save()
    }
  }
  func setHighlightHint(_ on: Bool) {
    library.preferences.highlightHint = on ? nil : false
    save()
  }
}

/// Carries the note about the highlight key under the pointer. Clicks pass through it.
@MainActor final class PointerHint {
  /// Over the widget it would cover what the person came for.
  var isOurs: (CGPoint) -> Bool = { _ in false }
  private(set) var key: String?
  private var note = HighlightNote(), timer: Timer?, panel: NSPanel?
  /// Left out of every picture and video.
  var windows: [CGWindowID] { [panel?.captureID].compactMap { $0 } }
  /// Nil takes it away at once.
  func follow(_ key: String?) {
    guard key != self.key else { return }
    self.key = key
    note = HighlightNote()
    timer?.invalidate()
    timer = nil
    panel?.close()
    panel = nil
    guard key != nil else { return }
    let next = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.move() }
    }
    RunLoop.main.add(next, forMode: .common)
    timer = next
  }
  private func move() {
    guard let key else { return }
    let pointer = NSEvent.mouseLocation, now = ProcessInfo.processInfo.systemUptime
    guard note.see(pointer, at: now, wanted: !isOurs(pointer)),
      let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
    else {
      if panel?.isVisible == true { panel?.orderOut(nil) }
      return
    }
    let panel = panel ?? Self.make(key)
    self.panel = panel
    panel.setFrame(
      HighlightNote.place(panel.frame.size, pointer: pointer, screen: screen.frame), display: false)
    if !panel.isVisible { panel.orderFrontRegardless() }
  }
  static func make(_ key: String) -> NSPanel {
    let view = NSHostingView(rootView: HighlightHint(key: key))
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: view.fittingSize),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.level = TourLevel.line
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    panel.contentView = view
    return panel
  }
}

/// Large, right under the pointer while you record: which key highlights.
struct HighlightHint: View {
  let key: String
  static let names = ["⌃": "control", "⌥": "option", "⌘": "command", "⇧": "shift"]
  var body: some View {
    HStack(spacing: 10) {
      Text("Hold")
      HStack(spacing: 5) {
        Text(key).font(.system(size: 17, weight: .semibold))
        if let name = Self.names[key] { Text(name).font(.system(size: 14, weight: .medium)) }
      }.foregroundStyle(paleInk).padding(.horizontal, 11).frame(height: 32)
        .background(paleFill, in: RoundedRectangle(cornerRadius: 8))
        .background(Color(white: 0.55), in: RoundedRectangle(cornerRadius: 8).offset(y: 2.5))
        .padding(.bottom, 2)
      Text("to highlight")
    }.font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).lineLimit(1).fixedSize()
      .padding(.leading, 18).padding(.trailing, 20).frame(height: 56)
      .onNight(18)
  }
}
