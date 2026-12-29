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
  private struct Named: ViewModifier {
    let tip: Tip?
    func body(content: Content) -> some View {
      if let tip { content.tip(tip) } else { content }
    }
  }
  var body: some View {
    let on = s.recordsJob || s.highlightOn || s.highlightHeld, switches = s.circleSwitches
    Button {
      s.clickHighlight()
    } label: {
      ModeIcon(mode: .magic, size: 18)
        .foregroundStyle(on ? AnyShapeStyle(night) : AnyShapeStyle(.white.opacity(0.85)))
        .frame(width: size, height: size)
        .background(.white.opacity(lit && !on ? 0.12 : 0), in: Circle())
        .background(on ? highlightGreen : night, in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(on ? 0.35 : 0.17)))
        .contentShape(Circle())
    }.buttonStyle(.plain).modifier(Named(tip: tips ? s.highlightTip : nil))
      .accessibilityLabel(switches ? "Highlight" : s.highlightClick)
      .accessibilityValue(switches ? (on ? "On" : "Off") : "")
      .accessibilityAddTraits(switches ? .isToggle : [])
  }
}
extension View {
  /// The pill stays in the middle, and the circle sits at its right.
  func besideHighlight(_ s: Studio) -> some View {
    overlay(alignment: .trailing) {
      HighlightCircle(s: s, size: WidgetSize.pill).offset(x: HighlightCircle.gap + WidgetSize.pill)
    }
    // What the recording captured sits at its left, no taller than the pill.
    .overlay(alignment: .leading) {
      if s.showsStack {
        // The pill keeps room at its left for the eyes while they are closed.
        CaptureStack(s: s).offset(
          x: RecordingPill.room(s) - RecordingPill.width(s) - HighlightCircle.gap - CaptureStack.width)
      }
    }
  }
}

/// What highlighting has to know about the recording that runs.
@MainActor final class Highlighter {
  /// The old Magic Capture keys began this take, so they end it too.
  var byAgent = false
  /// Those highlight from beginning to end, unless the circle turns it off.
  var whole = false
  /// The circle was clicked at rest, so the recording it starts highlights.
  var wanted = false
  /// The circle was clicked to say a job, for the recording it is about to start.
  var job: AddOn?
  /// The same while that recording waits for its turn. It counts only while one waits.
  var waitingJob: AddOn?
  /// A video of one window is made from that window alone, so nothing over it can be in it.
  var oneWindow = false
  let hint = PointerHint()
}

/// Highlighting is a switch inside a recording. In words, what you circle makes the recording a
/// prompt with pictures. In a video the line itself is recorded.
extension Studio {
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
    keys.onHighlight = { [weak self] in
      self?.followPointer()
      // A capital letter holds ⇧ for a moment, and that is nothing to explain.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
        if self?.keys.highlighting == true { self?.explainHighlight() }
      }
    }
  }
  /// Speech or a video of the screen is being recorded, so highlighting has something to be in.
  var recordsNow: Bool {
    !cancelling && (phase == .recording || phase == .paused || snapState == .filming)
  }
  /// The circle's tooltip. During a recording it also names the key to hold instead.
  var highlightTip: Tip {
    guard circleSwitches, !(highlightOn || highlightHeld) else { return Tip(highlightClick) }
    return Tip("Highlight", keys: highlightShortcut?.label, hold: true)
  }
  /// What a click on the circle does now.
  var highlightClick: String {
    if recordsJob { return "Do it" }
    guard recordsNow else {
      guard helper != nil else { return "Speak and highlight" }
      return helperBusy ? "Show the job" : "Say a job"
    }
    return highlightOn || highlightHeld ? "Stop highlighting" : "Highlight"
  }
  /// The add-on that takes jobs. There is none during the tour.
  var helper: AddOn? { tourShowing ? nil : addOns?.helper }
  private var helperBusy: Bool {
    guard let helper, let state = addOns?.states[helper.id] else { return false }
    return state != .ready
  }
  /// This recording is a job for the add-on.
  var recordsJob: Bool { takesJob != nil && speaking }
  var circleSwitches: Bool { recordsNow && !recordsJob }
  /// Nothing but words belongs to a note or a job: no pictures, circles or video.
  var wordsOnly: Bool { takesNote || takesJob != nil }
  /// At rest with such an add-on the circle takes a job. While it is on one, it shows that one.
  private func askForJob(_ helper: AddOn) {
    if helperBusy {
      Task { await addOns?.open(helper) }
      return
    }
    highlight.wanted = false
    highlight.job = helper
    act(.lock)
    highlight.job = nil
  }
  /// The words are in History by now, so nothing is lost if the add-on does not take them.
  func handOver(_ words: String, to helper: AddOn, take: UUID, seconds: Double, model: String) {
    Task {
      let result = await addOns?.job(words, helper) ?? .unreachable
      let (outcome, said, icon): (String, String?, String) =
        switch result {
        case .sent: ("job", nil, "")
        case .busy: ("jobBusy", "Still busy with a job", "hourglass")
        case .tooLong: ("jobTooLong", "That job is too long", "text.badge.xmark")
        case .unreachable: ("jobUnreachable", "\(helper.name) did not answer", "exclamationmark.circle")
        }
      log(.delivery, session: take, seconds: seconds, model: model, outcome: outcome)
      if let said { held.append(HeldReceipt(text: said + " · words are in History", icon: icon)) }
    }
  }
  /// The circle. During a job recording it finishes it. During any other it switches highlighting
  /// for that recording, also for a take that highlights throughout. At rest it starts a
  /// hands-free one: a job for an add-on that takes them, else with highlighting on.
  func clickHighlight() {
    if recordsJob { return act(.toggle) }
    guard recordsNow else {
      if let helper { return askForJob(helper) }
      highlight.wanted = true
      act(.lock)
      // It may have to wait for a paste or a save. Otherwise it began, or it could not.
      if afterPaste == nil { highlight.wanted = false }
      return
    }
    highlightOn = !(highlightOn || highlightHeld && highlight.whole)
    highlight.whole = false
    followPointer()
    explainHighlight()
    onHUD(true)
  }
  /// The switch belongs to one recording. Nothing that records, so it is off.
  func endHighlight() {
    guard highlightOn, phase != .recording, phase != .paused, snapState != .filming else { return }
    highlightOn = false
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
    if held != highlightHeld {
      highlightHeld = held
      onHUD(true)
    }
    guard speaking, salvaging == nil else { return }
    // Holding the key is not enough: a prompt begins with the first circle.
    let prompt = !wordsOnly && (highlightOn || highlight.whole || hasCaptures)
    // Something is being picked for it right now.
    guard prompt != agentTake, prompt || snapState == .off else { return }
    agentTake = prompt
    onHUD(true)
  }
  var pointerLine: PointerTrail.Line {
    switch phase {
    case .recording:
      guard !cancelling, !wordsOnly, snapState != .picking else { return .gone }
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
    let speaking = phase == .recording && !cancelling && !wordsOnly && snapState != .picking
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

/// A small tip at the pointer while you record: which key highlights.
struct HighlightHint: View {
  let key: String
  static func text(_ key: String) -> String { "Hold \(key) to highlight" }
  /// Its own, smaller than a tooltip: it follows the pointer over what the person is doing.
  var body: some View { SmallNote(text: Self.text(key)) }
}

/// One small line in the dark, at the pointer or over the pill.
struct SmallNote: View {
  let text: String
  static let height: CGFloat = 24, side: CGFloat = 8
  static func width(_ text: String) -> CGFloat {
    (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium)])
      .width.rounded(.up) + 2 * side
  }
  var body: some View {
    Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
      .lineLimit(1).fixedSize().padding(.horizontal, Self.side).frame(height: Self.height)
      .onNight(7)
      .environment(\.colorScheme, .dark)
  }
}

extension Studio {
  /// With highlighting switched on and nothing circled yet, the pill says what to do.
  var circlePrompt: String? {
    if recordsJob { return sessionNote == nil ? "Say what to do, then click again" : nil }
    guard phase == .recording || phase == .paused, !cancelling, !wordsOnly, highlights,
      captured.isEmpty, circles == 0, !missedCircles, sessionNote == nil, snapState != .picking
    else { return nil }
    return "Draw a circle around something"
  }
}
