import AppKit
import DictationCore
import SwiftUI

final class DockPanel: NSPanel {
  /// Only the Transform box takes typing. The app in front stays active.
  var takesTyping = false
  override var canBecomeKey: Bool { takesTyping }
  override var canBecomeMain: Bool { false }
  /// Without an active app there is no Edit menu to route these.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let actions = ["v": "paste:", "c": "copy:", "x": "cut:", "a": "selectAll:", "z": "undo:"]
    if takesTyping, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let action = actions[event.charactersIgnoringModifiers ?? ""],
      NSApp.sendAction(NSSelectorFromString(action), to: nil, from: self)
    {
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}
/// Sizes of the Transform box. It wraps long requests and never grows wider.
enum TransformBox {
  static let width: CGFloat = 340
  static let textWidth: CGFloat = 290
  static let lineHeight: CGFloat = 17
  static let maxLines = 4
  static func lines(_ text: String) -> Int {
    guard !text.isEmpty else { return 1 }
    let box = (text as NSString).boundingRect(
      with: NSSize(width: textWidth - 6, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: 13)])
    return min(maxLines, max(1, Int((box.height / 16).rounded())))
  }
  static func size(_ text: String) -> NSSize {
    NSSize(width: width, height: 58 + CGFloat(lines(text)) * lineHeight)
  }
}
final class WidgetHost<Content: View>: NSHostingView<Content> {
  var onHover: ((Bool) -> Void)?
  private var inside = false
  private var tracking: NSTrackingArea?
  private var pendingExit: DispatchWorkItem?
  override func updateTrackingAreas() {
    if let tracking { removeTrackingArea(tracking) }
    super.updateTrackingAreas()
    let area = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self,
      userInfo: nil)
    addTrackingArea(area)
    tracking = area
    // A panel that shrinks away from the pointer gets no exit of its own.
    if inside { leave() }
  }
  override func mouseEntered(with event: NSEvent) {
    pendingExit?.cancel()
    inside = true
    onHover?(true)
  }
  override func mouseExited(with event: NSEvent) { leave() }
  private func leave() {
    pendingExit?.cancel()
    let task = DispatchWorkItem { [weak self] in
      guard let self, let window = self.window, !window.frame.contains(NSEvent.mouseLocation) else {
        return
      }
      self.inside = false
      self.onHover?(false)
    }
    pendingExit = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: task)
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  /// Buttons leave the keyboard with the app in front. Text fields ask for it themselves.
  override var needsPanelToBecomeKey: Bool { false }
}

let jade = Color(red: 0.75, green: 0.94, blue: 0.78)
let night = Color(red: 0.075, green: 0.115, blue: 0.108)
let cancelRed = Color(red: 1, green: 0.42, blue: 0.40)

/// Layered curves driven by measured signal energy. They are drawn with shape
/// layers because redrawing a SwiftUI canvas every frame kept a CPU core busy.
private struct Ribbon: NSViewRepresentable {
  let meter: LevelMeter
  func makeNSView(context: Context) -> RibbonView { RibbonView(meter: meter) }
  func updateNSView(_ view: RibbonView, context: Context) {}
}
final class RibbonView: NSView {
  private let meter: LevelMeter
  private var timer: Timer?
  private let waves: [CAShapeLayer]
  init(meter: LevelMeter) {
    self.meter = meter
    let colors: [Color] = [jade, .cyan.opacity(0.52), jade.opacity(0.28)]
    waves = colors.enumerated().map { index, color in
      let wave = CAShapeLayer()
      wave.fillColor = nil
      wave.strokeColor = NSColor(color).cgColor
      wave.lineWidth = index == 0 ? 1.9 : 1.2
      wave.lineCap = .round
      wave.lineJoin = .round
      return wave
    }
    super.init(frame: .zero)
    wantsLayer = true
    waves.forEach { layer?.addSublayer($0) }
    setAccessibilityElement(false)
  }
  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
  deinit { timer?.invalidate() }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    timer?.invalidate()
    timer = nil
    guard window != nil else { return }
    let next = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.draw() }
    }
    RunLoop.main.add(next, forMode: .common)
    timer = next
  }
  override func layout() {
    super.layout()
    draw()
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    waves.forEach { $0.contentsScale = window?.backingScaleFactor ?? 2 }
  }
  private func draw() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let t = Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 80)
    for (index, wave) in waves.enumerated() {
      wave.path = Self.path(levels: meter.levels, size: bounds.size, time: t, layer: index)
    }
    CATransaction.commit()
  }
  static func path(levels: [Double], size: CGSize, time t: Double, layer: Int) -> CGPath {
    let wave = CGMutablePath()
    for i in 0...80 {
      let x = Double(i) / 80
      let position = x * Double(levels.count - 1)
      let left = Int(position)
      let right = min(levels.count - 1, left + 1)
      let energy = levels[left] + (levels[right] - levels[left]) * (position - Double(left))
      let envelope = pow(max(0, sin(.pi * x)), 0.65)
      let height = (0.8 + energy * size.height * 0.48) * envelope
      let phase = 2 * Double(layer)
      let y =
        size.height / 2 + height
        * (0.72 * sin(x * 13.8 - t * 6.8 + phase) + 0.28 * cos(x * 23 + t * 3.1 + phase))
      let point = CGPoint(x: x * size.width, y: y)
      if i == 0 { wave.move(to: point) } else { wave.addLine(to: point) }
    }
    return wave
  }
}
struct Indicator: View {
  @ObservedObject var s: Studio
  /// Shows one icon's name without a pointer, for pictures of the widget.
  var tip: WidgetTip? = nil
  var body: some View {
    let shows = WidgetSize.shows(s)
    Group {
      switch shows {
      case .cancelling: SavePill(s: s)
      case .asking: TransformField(s: s)
      case .picking: Color.clear.accessibilityHidden(true)
      case .filming, .recording:
        VStack(spacing: 6) {
          if shows == .filming, let note = s.faceNote { FaceNotePill(note: note) }
          if let quiet = s.quietMicrophone { QuietPill(s: s, microphone: quiet) }
          RecordingPill(s: s)
        }.padding(.bottom, 3)
      case .snapping:
        pill {
          ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16, height: 16)
            .accessibilityLabel("Saving the snap")
        }.padding(.bottom, 3)
      case .pasting:
        pill {
          ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16, height: 16)
          Text("Pasting").font(.system(size: 12, weight: .medium))
        }.padding(.bottom, 3)
      case .result: ResultCard(s: s)
      case .tossed:
        pill {
          Image(systemName: "trash").foregroundStyle(jade)
          Text(s.receipt).font(.system(size: 12, weight: .medium))
          Button("Undo") { s.undoToss() }.font(.system(size: 12, weight: .semibold))
            .foregroundStyle(jade).tip("Bring the snap back")
        }.padding(.bottom, 3)
      case .drafted:
        pill {
          Image(systemName: s.receiptIcon).foregroundStyle(jade)
          Text(s.receipt).font(.system(size: 12, weight: .medium))
          Button("See drafts") {
            s.dismissReceipt()
            s.openFromWidget(.drafts)
          }.font(.system(size: 12, weight: .semibold)).foregroundStyle(jade)
            .tip("Play it, save it or delete it")
        }.padding(.bottom, 3)
      case .shelf: ShelfView(s: s)
      case .note: NoteView(s: s)
      case .open:
        VStack(spacing: 6) {
          // Over the icons, which sit to the right while a prompt is held.
          if s.showsQuickSettings { QuickSettings(s: s).offset(x: s.shelf == nil ? 0 : 53) }
          OpenWidget(s: s, preset: tip)
        }.padding(.bottom, 3)
      case .held: heldPrompt.padding(.bottom, 3)
      case .rest: resting.padding(.bottom, 4)
      case .busy:
        pill {
          ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16, height: 16)
          Text(s.phase == .transcribing ? "Transcribing" : "Cleaning up").font(
            .system(size: 12, weight: .medium))
          CancelButton(s: s)
        }.padding(.bottom, 3)
      case .receipt:
        pill {
          Image(systemName: s.receiptIcon).foregroundStyle(jade)
          Text(s.receipt).font(.system(size: 12, weight: .medium))
        }.padding(.bottom, 3)
      }
    }.contextMenu {
      if s.remaining > 0 { Button("Undo Last Paste") { s.undo() } }
      if s.pastedShelf != nil { Button("Bring Back Last Prompt") { s.bringBack() } }
      Button("Give Feedback…") { s.openNote() }
      Button("Settings…") { s.openFromWidget(.settings) }
      Button("Quit OpenSpeech") { NSApp.terminate(nil) }
    }.foregroundStyle(.white).preferredColorScheme(.dark).frame(
      maxWidth: .infinity, maxHeight: .infinity,
      // The panel grows upward, so the widget stays at its foot.
      alignment: shows == .shelf || shows == .asking || shows == .note ? .center : .bottom)
  }
  private func pill<T: View>(@ViewBuilder _ content: () -> T) -> some View {
    HStack(spacing: 9) { content() }.buttonStyle(.plain).lineLimit(1).fixedSize()
      .padding(.horizontal, 14).frame(height: 36).background(night, in: Capsule())
      .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.8).allowsHitTesting(false))
  }
  private var resting: some View {
    Button {
      s.act(.lock)
    } label: {
      HStack(spacing: 3) {
        ForEach(0..<5) { i in
          Capsule().fill(i == 2 ? jade.opacity(0.8) : .white.opacity(0.48)).frame(
            width: 3, height: CGFloat([3, 5, 7, 5, 3][i]))
        }
      }.frame(width: 48, height: 12).background(night.opacity(0.9), in: Capsule()).overlay(
        Capsule().stroke(.white.opacity(0.17), lineWidth: 0.75))
    }.buttonStyle(.plain).tip("Start hands-free dictation").accessibilityLabel(
      "Start OpenSpeech dictation")
  }
  /// The folded shelf: only an icon with a dot until the pointer is on it.
  private var heldPrompt: some View {
    Button {
      s.openShelf()
    } label: {
      TrayIcon(size: 16).heldDot().frame(width: 36, height: 24).background(night, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.8))
        .contentShape(Capsule())
    }.buttonStyle(.plain).tip("Open the held prompt. \(s.pasteLabel) pastes it.")
      .accessibilityLabel("Prompt held. \(s.pasteLabel) pastes it.")
  }
}

private struct CancelButton: View {
  let s: Studio
  var body: some View {
    Button {
      s.act(.cancel)
    } label: {
      Image(systemName: "xmark.circle.fill")
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(cancelRed)
        .frame(width: 24, height: 28)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel("Cancel dictation").tip("Cancel · Esc")
  }
}

/// The same pill for every recording: what it hears or films, for how long, and how to end it.
struct RecordingPill: View {
  @ObservedObject var s: Studio
  private static let spacing: CGFloat = 8, leading: CGFloat = 13, trailing: CGFloat = 7
  /// Each part has a set width, so the panel can be sized before it is drawn.
  static func width(_ s: Studio) -> CGFloat {
    let video = s.snapState == .filming, full = video || s.recordingLocked
    var parts: [CGFloat] = [full ? 56 : 70, 18, 36]
    if !video, s.agentTake, s.circles > 0 { parts.append(28) }
    if video, s.filmsFace { parts.append(16) }
    if full { parts += video ? [22, 22] : [20, 22, 22] }
    parts.append(24)
    return parts.reduce(leading + trailing, +) + CGFloat(parts.count - 1) * spacing
  }
  var body: some View {
    let video = s.snapState == .filming, full = video || s.recordingLocked
    let seconds = video ? s.snapSeconds : s.elapsedSeconds
    let mode: CaptureMode = video ? .snap : s.agentTake ? .magic : .speech
    HStack(spacing: Self.spacing) {
      wave(video: video).frame(width: full ? 56 : 70, height: 24)
      ModeIcon(mode: mode, size: 18).foregroundStyle(jade)
        .tip(video ? "Recording a video" : "Recording \(mode.rawValue)")
        .accessibilityElement().accessibilityLabel(mode.rawValue)
      if video, s.filmsFace {
        Image(systemName: "video.fill").font(.system(size: 10, weight: .semibold))
          .foregroundStyle(jade).frame(width: 16).tip("Your camera is on")
          .accessibilityElement().accessibilityLabel("Your camera is on")
      }
      if !video, s.agentTake, s.circles > 0 {
        HStack(spacing: 3) {
          Image(systemName: "photo").font(.system(size: 10, weight: .semibold))
          Text("\(s.circles)").font(.system(size: 11, weight: .bold)).monospacedDigit()
        }.foregroundStyle(jade).frame(width: 28)
          .tip(s.circles == 1 ? "1 circled picture so far" : "\(s.circles) circled pictures so far")
          .accessibilityElement().accessibilityLabel("\(s.circles) pictures")
      }
      Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .foregroundStyle(.white.opacity(0.82)).lineLimit(1).frame(width: 36)
      if full {
        if !video {
          button(s.phase == .paused ? "Resume" : "Pause", width: 20) {
            s.act(.pause)
          } label: {
            Image(systemName: s.phase == .paused ? "play.fill" : "pause.fill")
          }
        }
        button("Add a prompt", width: 22) {
          wand(video: video)
        } label: {
          Image(systemName: "wand.and.stars").font(.system(size: 13, weight: .semibold))
        }
        button(video || s.agentTake ? "Finish" : "Finish and insert", width: 22) {
          if video { s.finishSnap() } else { s.act(.toggle) }
        } label: {
          Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(jade)
        }
      }
      if video {
        button("Cancel the video", width: 24) {
          s.cancelSnap()
        } label: {
          Image(systemName: "xmark.circle.fill").font(.system(size: 16, weight: .semibold))
            .foregroundStyle(cancelRed)
        }
      } else {
        CancelButton(s: s)
      }
    }.buttonStyle(.plain).padding(.leading, Self.leading).padding(.trailing, Self.trailing)
      .frame(width: Self.width(s), height: 36).background(night, in: Capsule())
      .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.8).allowsHitTesting(false))
  }
  @ViewBuilder private func wave(video: Bool) -> some View {
    if !video, s.phase == .paused {
      Image(systemName: "pause.fill").foregroundStyle(jade).accessibilityLabel("Paused")
    } else if !video, s.openingMicrophone {
      // Words are lost until the microphone is on, so do not look ready.
      ProgressView().controlSize(.small).scaleEffect(0.7)
        .accessibilityLabel("Starting the microphone")
    } else {
      Ribbon(meter: s.meter).accessibilityHidden(true)
    }
  }
  private func wand(video: Bool) {
    if video {
      s.finishSnap(adding: true)
    } else if s.agentTake {
      s.addToMagic()
    } else {
      s.transform()
    }
  }
  private func button<L: View>(
    _ name: String, width: CGFloat, _ run: @escaping () -> Void, @ViewBuilder label: () -> L
  ) -> some View {
    Button(action: run) { label().frame(width: width, height: 28).contentShape(Rectangle()) }
      .tip(name).accessibilityLabel(name)
  }
}

/// Over the recording pill when a video goes on without the face that was asked for.
struct FaceNotePill: View {
  let note: String
  static let height: CGFloat = 32
  private static let side: CGFloat = 13, icon: CGFloat = 18, spacing: CGFloat = 8
  /// Measured, so the panel can be sized before it is drawn.
  static func width(_ note: String) -> CGFloat {
    let text = (note as NSString).size(
      withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .medium)]
    ).width.rounded(.up) + 1
    return side * 2 + icon + spacing + text
  }
  var body: some View {
    HStack(spacing: Self.spacing) {
      Image(systemName: "video.slash").foregroundStyle(.orange).frame(width: Self.icon)
        .accessibilityHidden(true)
      Text(note).fontWeight(.medium).lineLimit(1).fixedSize()
    }.font(.system(size: 11.5)).frame(width: Self.width(note), height: Self.height)
      .background(night, in: Capsule())
      .overlay(Capsule().stroke(.orange.opacity(0.55), lineWidth: 0.8).allowsHitTesting(false))
  }
}

/// Over the recording pill while the microphone hears nothing.
struct QuietPill: View {
  let s: Studio, microphone: String
  static let height: CGFloat = 32
  private static let button = "Sound Settings", spacing: CGFloat = 8, side: CGFloat = 13, icon: CGFloat = 15
  static func words(_ microphone: String) -> String {
    microphone.isEmpty ? "Can't hear you" : "Can't hear you · " + microphone.prefix(30)
  }
  /// Measured, so the panel can be sized before it is drawn.
  static func width(_ microphone: String) -> CGFloat {
    func wide(_ text: String, _ weight: NSFont.Weight) -> CGFloat {
      (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: weight)])
        .width.rounded(.up) + 1
    }
    return side * 2 + icon + spacing * 2 + wide(words(microphone), .medium) + wide(button, .semibold)
  }
  var body: some View {
    HStack(spacing: Self.spacing) {
      Image(systemName: "mic.slash").foregroundStyle(.orange).frame(width: Self.icon)
        .accessibilityHidden(true)
      Text(Self.words(microphone)).fontWeight(.medium).lineLimit(1).fixedSize()
        .accessibilityLabel("The microphone hears nothing. \(microphone)")
      Button(Self.button) { s.openSoundSettings() }.buttonStyle(.plain).fontWeight(.semibold)
        .foregroundStyle(jade).fixedSize().tip("Choose another microphone. Recording goes on.")
    }.font(.system(size: 11.5)).frame(width: Self.width(microphone), height: Self.height)
      .background(night, in: Capsule())
      .overlay(Capsule().stroke(.orange.opacity(0.55), lineWidth: 0.8).allowsHitTesting(false))
  }
}

enum WidgetTip: CaseIterable { case held, speech, magic, snap, settings, feedback }

/// Icons only. The name and shortcut of the one under the pointer show above it.
private struct OpenWidget: View {
  @ObservedObject var s: Studio
  var preset: WidgetTip?
  @ViewState private var hovered: WidgetTip?
  private static let button: CGFloat = 40, circle: CGFloat = 36, gap: CGFloat = 6
  private var items: [WidgetTip] {
    var items: [WidgetTip] = s.shelf == nil ? [.speech] : [.held, .speech]
    if s.agentShortcut != nil { items.append(.magic) }
    if s.library.preferences.snapOff != true { items.append(.snap) }
    return items + [.settings]
  }
  private var width: CGFloat { CGFloat(items.count) * Self.button + 11 }
  /// From the middle of the pill to the middle of an icon.
  private func center(_ item: WidgetTip) -> CGFloat {
    if item == .feedback { return -width / 2 - Self.gap - Self.circle / 2 }
    let index = CGFloat(items.firstIndex(of: item) ?? 0)
    return -width / 2 + 5 + index * Self.button + Self.button / 2 + (item == .settings ? 1 : 0)
  }
  var body: some View {
    let shift = s.shelf == nil ? 0 : -center(.held)
    VStack(spacing: 6) {
      if !s.showsQuickSettings {
        let item = preset ?? hovered ?? (s.shelf == nil ? nil : .held)
        ZStack {
          if let item { name(item, at: shift + center(item)) }
        }.frame(height: 26)
      }
      HStack(spacing: 0) {
        ForEach(items, id: \.self) { item in
          if item == .settings {
            Rectangle().fill(.white.opacity(0.18)).frame(width: 1, height: 14)
              .accessibilityHidden(true)
          }
          icon(item)
        }
      }.buttonStyle(.plain).padding(.horizontal, 5).frame(height: 36)
        .background(night, in: Capsule())
        .overlay(
          Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.8).allowsHitTesting(false))
        .overlay(alignment: .leading) { feedback.offset(x: -Self.gap - Self.circle) }
        .offset(x: shift)
    }.frame(width: WidgetSize.openWidth(held: s.shelf != nil))
  }
  private func words(_ item: WidgetTip) -> (name: String, keys: String) {
    switch item {
    case .held: return ("Prompt held", s.pasteLabel)
    case .speech:
      let label = s.keys.bindings[.toggle]?.label ?? ""
      return ("Speech", label.isEmpty ? "" : (s.keys.usesHold ? "hold " : "tap ") + label)
    case .magic: return ("Magic Capture", s.agentShortcut.map { "hold " + $0.label } ?? "")
    case .snap: return ("Snap", s.snapShortcut.map { "press " + $0.label } ?? "")
    case .settings: return ("Settings", "")
    case .feedback: return ("Feedback", "")
    }
  }
  private func name(_ item: WidgetTip, at x: CGFloat) -> some View {
    let (name, keys) = words(item)
    func length(_ text: String, _ size: CGFloat) -> CGFloat {
      (text as NSString).size(withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .semibold)
      ]).width.rounded(.up)
    }
    let wide = length(name, 12) + (keys.isEmpty ? 0 : length(keys, 11) + 8) + 22
    let room = max(0, (WidgetSize.openWidth(held: s.shelf != nil) - wide) / 2 - 2)
    return HStack(spacing: 8) {
      Text(name).font(.system(size: 12, weight: .semibold))
      if !keys.isEmpty {
        Text(keys).font(.system(size: 11, weight: .semibold)).foregroundStyle(jade)
      }
    }.lineLimit(1).fixedSize().padding(.horizontal, 10).frame(height: 24)
      .background(night, in: RoundedRectangle(cornerRadius: 9))
      .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white.opacity(0.18)))
      .offset(x: min(room, max(-room, x))).allowsHitTesting(false).accessibilityHidden(true)
  }
  /// Its own circle, because it is about OpenSpeech and not a way to capture.
  private var feedback: some View {
    Button {
      s.openNote()
    } label: {
      Image(systemName: "lightbulb").font(.system(size: 14, weight: .medium))
        .foregroundStyle(.white.opacity(0.85))
        .frame(width: Self.circle, height: Self.circle)
        .background(.white.opacity((preset ?? hovered) == .feedback ? 0.12 : 0), in: Circle())
        .background(night, in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 0.8))
        .contentShape(Circle())
    }.buttonStyle(.plain).pointerWatched { inside in
      if inside { hovered = .feedback } else if hovered == .feedback { hovered = nil }
    }.accessibilityLabel("Feedback")
      .accessibilityHint("Leave an idea or a problem about OpenSpeech")
  }
  private func icon(_ item: WidgetTip) -> some View {
    let (name, keys) = words(item)
    let spoken = keys.isEmpty ? name : "\(name), \(keys)"
    return Button {
      switch item {
      case .held: s.openShelf()
      case .speech: s.act(.lock)
      case .magic: s.agentGesture(.lock)
      case .snap: s.snap()
      case .settings:
        if s.showsQuickSettings { s.stopLearning() }
        s.showsQuickSettings.toggle()
      case .feedback: s.openNote()
      }
    } label: {
      Group {
        switch item {
        case .held: TrayIcon().heldDot()
        case .speech: ModeIcon(mode: .speech)
        case .magic: ModeIcon(mode: .magic)
        case .snap: ModeIcon(mode: .snap)
        case .settings: SettingsIcon().foregroundStyle(.white.opacity(0.85))
        case .feedback: EmptyView()
        }
      }.frame(width: Self.button, height: 30)
        .background(
          .white.opacity((preset ?? hovered) == item ? 0.12 : 0), in: Capsule()
        ).contentShape(Rectangle())
    }.pointerWatched { inside in
      if inside { hovered = item } else if hovered == item { hovered = nil }
    }.accessibilityLabel(spoken)
  }
}

extension View {
  fileprivate func heldDot() -> some View {
    overlay(alignment: .topTrailing) {
      Circle().fill(jade).frame(width: 6, height: 6).offset(x: 3, y: -2)
    }
  }
  /// Says when the pointer is on the view. The widget's app is rarely in front.
  func pointerWatched(_ changed: @escaping (Bool) -> Void) -> some View {
    background(PointerArea(changed: changed).accessibilityHidden(true))
  }
}
private struct PointerArea: NSViewRepresentable {
  let changed: (Bool) -> Void
  func makeNSView(context: Context) -> PointerView { PointerView() }
  func updateNSView(_ view: PointerView, context: Context) { view.changed = changed }
}
final class PointerView: NSView {
  var changed: (Bool) -> Void = { _ in }
  private var area: NSTrackingArea?
  private var inside = false
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
  override func updateTrackingAreas() {
    if let area { removeTrackingArea(area) }
    super.updateTrackingAreas()
    let next = NSTrackingArea(
      rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self,
      userInfo: nil)
    addTrackingArea(next)
    area = next
    // The panel resizes under the pointer, which sends no enter or exit.
    DispatchQueue.main.async { [weak self] in self?.look() }
  }
  private func look() {
    guard let window else { return report(false) }
    let point = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
    report(visibleRect.contains(point))
  }
  private func report(_ now: Bool) {
    guard now != inside else { return }
    inside = now
    changed(now)
  }
  override func mouseEntered(with event: NSEvent) { report(true) }
  override func mouseExited(with event: NSEvent) { report(false) }
}

private struct TransformField: View {
  @ObservedObject var s: Studio
  @FocusState private var focused: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(alignment: .top, spacing: 8) {
        Image(systemName: "wand.and.stars").font(.system(size: 13, weight: .semibold))
          .foregroundStyle(jade)
        TextField("What should I do with it?", text: $s.ask, axis: .vertical)
          .textFieldStyle(.plain).font(.system(size: 13))
          .lineLimit(1...TransformBox.maxLines).focused($focused)
          .frame(width: TransformBox.textWidth, alignment: .leading)
          .onSubmit { s.submitTransform() }
          .onExitCommand { s.cancel() }
          .accessibilityLabel("Transform request")
      }
      Text("↩ apply · ↩ on empty keeps your words · esc cancel")
        .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
    }.padding(.horizontal, 14).padding(.vertical, 11)
      .frame(width: TransformBox.width - 6, alignment: .leading)
      .background(night, in: RoundedRectangle(cornerRadius: 16))
      .overlay(
        RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.18)).allowsHitTesting(false))
      .onAppear { DispatchQueue.main.async { focused = true } }
  }
}
/// Where the widget goes: centered, just above the Dock.
enum WidgetPlace {
  /// With several displays, macOS can keep reserving the Dock's space on the
  /// display it left. The Dock's own frame decides; `visible` is the fallback.
  static func frame(_ size: NSSize, screen: NSRect, visible: NSRect, dock: NSRect?) -> NSRect {
    var bottom = visible.minY
    if let dock, dock.width > dock.height {
      let here =
        dock.midX >= screen.minX && dock.midX < screen.maxX && dock.minY < screen.midY
        && dock.maxY > screen.minY
      bottom = here ? dock.maxY : screen.minY
    }
    return NSRect(
      x: (visible.midX - size.width / 2).rounded(), y: bottom + 5, width: size.width,
      height: size.height)
  }
  /// Accessibility measures down from the top of the main display.
  static func flip(_ rect: CGRect, mainHeight: CGFloat) -> NSRect {
    NSRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
  }
}
