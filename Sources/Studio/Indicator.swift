import AppKit
import DictationCore
import SwiftUI

final class DockPanel: NSPanel {
  /// Only the Transform box takes typing. The app in front stays active.
  var takesTyping = false
  override var canBecomeKey: Bool { takesTyping }
  override var canBecomeMain: Bool { false }
  /// What a right-click or Control-click opens, wherever it lands.
  var menuForRightClick: (() -> NSMenu?)?
  var openMenu: (NSMenu, NSEvent, NSView) -> Void = { NSMenu.popUpContextMenu($0, with: $1, for: $2) }
  override func sendEvent(_ event: NSEvent) {
    let right = event.type == .rightMouseDown
      || event.type == .leftMouseDown && event.modifierFlags.contains(.control)
    // Text that is being edited keeps its own menu, with Paste.
    if right, let view = contentView, !(view.hitTest(event.locationInWindow) is NSText),
      let menu = menuForRightClick?()
    {
      return openMenu(menu, event, view)
    }
    super.sendEvent(event)
  }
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

/// The widget's own colors. They are fixed, so it stays dark when the window is light.
/// `jade` is only for sound coming in, `waitAmber` for what waits, `cancelRed` for stop and video.
let jade = hud(0xA9E8B6), waitAmber = hud(0xEBB973), cancelRed = hud(0xFF6E68)
let night = hud(0x0E1312), nightCard = hud(0x151A18)
/// The one light button of a pill or a card.
let paleFill = hud(0xEDF1EC), paleInk = hud(0x141817)
private func hud(_ hex: Int) -> Color {
  Color(
    .sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
    blue: Double(hex & 255) / 255)
}
extension View {
  /// The box every card of the widget sits in.
  func onNight(_ radius: CGFloat = 16) -> some View {
    background(nightCard, in: RoundedRectangle(cornerRadius: radius))
      .overlay(
        RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.15))
          .allowsHitTesting(false))
  }
  func onNightPill(_ edge: Color = .white.opacity(0.17)) -> some View {
    background(night, in: Capsule())
      .overlay(Capsule().strokeBorder(edge).allowsHitTesting(false))
  }
}
extension View {
  /// Where the green button has no room, a green dot still says that jobs are on.
  func jobsDot(_ on: Bool) -> some View {
    overlay(alignment: .topLeading) {
      if on {
        Circle().fill(highlightGreen).frame(width: 8, height: 8).padding(2)
          .accessibilityLabel("Taking jobs")
      }
    }
  }
}
struct PaleButton: ButtonStyle {
  static let height: CGFloat = 26, side: CGFloat = 10
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 12, weight: .semibold)).foregroundStyle(paleInk)
      .lineLimit(1).fixedSize().padding(.horizontal, Self.side).frame(height: Self.height)
      .background(paleFill, in: RoundedRectangle(cornerRadius: 7))
      .contentShape(RoundedRectangle(cornerRadius: 7))
      .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.7 : 1)
  }
}
extension ButtonStyle where Self == PaleButton { static var pale: PaleButton { PaleButton() } }

/// Bars driven by measured signal energy. They are one shape layer because redrawing
/// a SwiftUI canvas every frame kept a CPU core busy.
private struct Wave: NSViewRepresentable {
  let meter: LevelMeter, color: Color
  func makeNSView(context: Context) -> WaveView { WaveView(meter: meter, color: color) }
  func updateNSView(_ view: WaveView, context: Context) { view.color = color }
}
final class WaveView: NSView {
  private let meter: LevelMeter
  private var timer: Timer?
  private let bars = CAShapeLayer()
  var color: Color { didSet { bars.fillColor = NSColor(color).cgColor } }
  init(meter: LevelMeter, color: Color) {
    (self.meter, self.color) = (meter, color)
    super.init(frame: .zero)
    bars.fillColor = NSColor(color).cgColor
    wantsLayer = true
    layer?.addSublayer(bars)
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
    bars.contentsScale = window?.backingScaleFactor ?? 2
  }
  private func draw() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    bars.path = Self.path(
      levels: meter.levels, size: bounds.size,
      time: Date().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 80))
    CATransaction.commit()
  }
  static let bar: CGFloat = 2.4, gap: CGFloat = 2.3
  static func path(levels: [Double], size: CGSize, time: Double) -> CGPath {
    let path = CGMutablePath(), count = Int((size.width + gap) / (bar + gap))
    guard count > 1, levels.count > 1, size.height > bar else { return path }
    let side = (size.width - CGFloat(count) * (bar + gap) + gap) / 2
    for i in 0..<count {
      let x = Double(i) / Double(count - 1), position = x * Double(levels.count - 1)
      let left = min(levels.count - 2, Int(position))
      let energy = levels[left] + (levels[left + 1] - levels[left]) * (position - Double(left))
      // Neighbours differ a little, and it breathes while there is no sound.
      let lively = 0.72 + 0.28 * sin(Double(i) * 2.4 - time * 7)
      let height = min(size.height, max(bar, 3.4 + 0.8 * lively + energy * size.height * lively))
      path.addRoundedRect(
        in: CGRect(
          x: side + CGFloat(i) * (bar + gap), y: (size.height - height) / 2, width: bar,
          height: height), cornerWidth: bar / 2, cornerHeight: bar / 2)
    }
    return path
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
      // Where the pill was, so a second tap on Cancel lands on it.
      case .command:
        pill {
          Image(systemName: "mic.fill").foregroundStyle(highlightGreen)
          Text(s.commandWords.isEmpty ? "Listening…" : s.commandWords)
            .font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.head)
            .frame(width: 247, alignment: .leading)
          HighlightCircle(s: s, size: 28)
        }.padding(.bottom, 3)
      case .cancelling: SavePill(s: s).padding(.bottom, s.keysLineRoom)
      case .asking: TransformField(s: s)
      case .picking: Color.clear.accessibilityHidden(true)
      case .filming, .recording, .session:
        VStack(spacing: 6) {
          if let gone = s.deleted { UndoPill(said: gone.said) { s.undoDelete() } }
          if let prompt = s.circlePrompt { SmallNote(text: prompt) }
          if let note = s.foldedNote { FaceNotePill(note: note, icon: "info.circle") }
          if s.snapState == .filming, let note = s.faceNote { FaceNotePill(note: note) }
          if s.snapState == .filming, let note = s.filmNote {
            FaceNotePill(note: note, icon: s.filmNoteIcon)
          }
          if let quiet = s.quietMicrophone { QuietPill(s: s, microphone: quiet) }
          // The strip of captures takes the preview's place, so there is never both.
          if s.trayShown {
            CaptureSpace(s: s).padding(.bottom, SpaceBox.apart - 6)
          } else if s.showsPreview || s.showsPeek {
            FilmPreview(s: s, picture: s.filmPicture, grown: s.showsPreview)
              // Peeking, it sits on the pill.
              .padding(.bottom, s.showsPreview ? 0 : -6)
          }
          VStack(spacing: KeysLine.gap) {
            RecordingPill(s: s)
              .pointerWatched { s.previewPointer(.bar, inside: $0) }
              .onDisappear { s.previewPointer(.bar, inside: false) }
              .besideHighlight(s)
            if let line = s.keysLine { KeysLine(text: line) }
          }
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
      case .kept:
        VStack(spacing: 6) {
          KeptSpace(s: s)
          resting
        }.padding(.bottom, 4)
      case .tossed: if s.receipt == Studio.archived { archived } else { tossed }
      case .drafted: drafted
      case .shelf: ShelfView(s: s)
      case .note: NoteView(s: s)
      case .open:
        VStack(spacing: 6) {
          if s.showsQuickSettings { QuickSettings(s: s).offset(x: OpenWidget.boxShift(s)) }
          OpenWidget(s: s, preset: tip)
        }.padding(.bottom, 3)
      case .held: heldPrompt.padding(.bottom, 3)
      case .rest: resting.padding(.bottom, 4)
      case .busy:
        pill {
          ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16, height: 16)
          if s.phase == .idle && s.transcribingCommands > 0 {
            Text("Transcribing…").font(.system(size: 12, weight: .medium))
          } else {
            Text(s.phase == .transcribing ? "Transcribing" : "Cleaning up").font(
              .system(size: 12, weight: .medium))
            CancelButton(s: s)
          }
        }.padding(.bottom, 3)
      case .receipt:
        pill(36) {
          Image(systemName: s.receiptIcon).foregroundStyle(.white.opacity(0.85))
          Text(s.receipt).font(.system(size: 12, weight: .medium))
        }.padding(.bottom, 3)
      }
    }.jobsDot(s.jobsShown && ![.rest, .open, .held, .command].contains(shows))
    .foregroundStyle(.white).environment(\.colorScheme, .dark).preferredColorScheme(.dark).frame(
      maxWidth: .infinity, maxHeight: .infinity,
      // The panel grows upward, so the widget stays at its foot.
      alignment: shows == .shelf || shows == .asking || shows == .note ? .center : .bottom)
  }
  private func pill<T: View>(
    _ height: CGFloat = WidgetSize.pill, @ViewBuilder _ content: () -> T
  ) -> some View {
    HStack(spacing: 9) { content() }.buttonStyle(.plain).lineLimit(1).fixedSize()
      .padding(.horizontal, 14).frame(height: height).onNightPill()
  }
  private var tossed: some View {
    let name = s.snaps.tossed.map { s.names.addedName(.snap($0.snap)) ?? $0.snap.name }
    return SlimCard(
      title: s.receipt,
      detail: s.snaps.tossedRun.count > 1 ? "\(s.snaps.tossedRun.count) snaps" : name ?? "",
      button: "Undo", help: "Bring the snap back"
    ) {
      s.undoToss()
    } icon: {
      SlimIcon(symbol: "trash")
    }
  }
  private var archived: some View {
    let count = s.snaps.lastArchived.count
    return SlimCard(
      title: s.receipt, detail: count == 1 ? "Off the shelf" : "\(count) off the shelf",
      button: "Undo", help: "Put it back on the shelf"
    ) {
      s.undoArchive()
    } icon: {
      SlimIcon(symbol: "archivebox")
    }
  }
  private var drafted: some View {
    let said = SlimBox.drafted(s.receipt, s.drafts.drafts.first)
    return SlimCard(
      title: said.title, detail: said.detail,
      button: "See drafts", help: "Play it, save it or delete it"
    ) {
      s.dismissReceipt()
      s.openFromWidget(.drafts)
    } icon: {
      SlimIcon(symbol: "tray.and.arrow.down", color: waitAmber)
    }
  }
  private var resting: some View {
    restingMark.overlay(alignment: .trailing) {
      // While jobs are on, the green button stays in sight.
      if s.jobsShown {
        HighlightCircle(s: s, size: 24).offset(x: HighlightCircle.gap + 24)
      }
    }
  }
  private var restingMark: some View {
    Button {
      s.act(.lock)
    } label: {
      BrandMark(height: 11).foregroundStyle(.white.opacity(0.92))
        .frame(width: 44, height: 20).onNightPill().contentShape(Capsule())
    }.buttonStyle(.plain).tip(Tip("Speech", keys: s.keys.bindings[.toggle]?.label)).accessibilityLabel(
      "Start OpenCapture dictation")
  }
  /// The folded shelf: only an icon with a dot until the pointer is on it.
  private var heldPrompt: some View {
    Button {
      s.openShelf()
    } label: {
      TrayIcon(size: 16).heldDot().jobsDot(s.jobsShown).frame(width: 36, height: 24).onNightPill()
        .contentShape(Capsule())
    }.buttonStyle(.plain).tip(Tip("Prompt held", keys: s.pasteLabel))
      .accessibilityLabel("Prompt held. \(s.pasteLabel) pastes it.")
  }
}

private struct CancelButton: View {
  let s: Studio
  var body: some View {
    Button {
      s.act(.cancel)
    } label: {
      Image(systemName: "xmark").font(.system(size: 13, weight: .medium))
        .frame(width: RecordingPill.button, height: 34).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel("Cancel dictation").tip(Tip("Cancel", keys: "Esc"))
  }
}

/// The same pill for every recording: what it hears or films, for how long, and how to end it.
struct RecordingPill: View {
  @ObservedObject var s: Studio
  @Environment(\.accessibilityReduceMotion) private var still
  static let spacing: CGFloat = 10, leading: CGFloat = 14, trailing: CGFloat = 7, button: CGFloat = 28
  /// Your face and the arrow to the cameras, while the screen is recorded.
  static let faceWide = button + CameraArrow.width
  /// The button of the eyes is wider than the others, as its drawing is.
  static let eyesWide: CGFloat = 34
  private static let wave: CGFloat = 56, time: CGFloat = 38
  private static func pictures(_ count: Int) -> String { count == 1 ? "1 picture" : "\(count) pictures" }
  /// The chip that counts circled pictures.
  static func chip(_ count: Int) -> CGFloat {
    (pictures(count) as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11.5)])
      .width.rounded(.up) + 15
  }
  /// A video that began with Screen, before its voice became a recording of its own.
  private static func isVideo(_ s: Studio) -> Bool { s.snapState == .filming && s.phase == .idle }
  /// One without sound records nothing but the screen.
  private static func hasVoice(_ s: Studio) -> Bool { !isVideo(s) || s.filmVoice != nil || s.filmSound }
  /// The room it takes at most. It grows to the left when the screen is added, so that its buttons
  /// stay where they are and a second tap lands on the same one.
  static func room(_ s: Studio) -> CGFloat {
    width(s) + (s.canMoveEyes && !s.eyesOpen ? RecordingIcon.pair + RecordingIcon.gap + faceWide : 0)
  }
  /// Each part has a set width, so the panel can be sized before it is drawn.
  static func width(_ s: Studio) -> CGFloat {
    let video = isVideo(s), full = video || s.recordingLocked
    var parts = [RecordingIcon.width(voice: hasVoice(s), eyes: s.eyesOpen), wave, time]
    // What a session captured is in the stack beside it.
    if !s.inSession, !video, s.agentTake, s.circles > 0 { parts.append(chip(s.circles)) }
    // A dictation has a camera of its own, except for a note.
    let camera: CGFloat = !video && !s.takesNote ? 1 : 0
    let buttons = ((full ? 4 : 1) + camera) * button + (s.canMoveEyes ? eyesWide : 0) + (s.eyesOpen ? faceWide : 0)
    return parts.reduce(leading + trailing, +) + CGFloat(parts.count - 1) * spacing + 6
      + buttons
  }
  /// The middle of Cancel, from the left of a pill in the middle of its room.
  static func cancelCenter(_ s: Studio) -> CGFloat {
    let after: CGFloat = isVideo(s) || s.recordingLocked ? 1 : 0  // Finish
    return (room(s) + width(s)) / 2 - trailing - button * (after + 0.5)
  }
  var body: some View {
    let video = Self.isVideo(s), full = video || s.recordingLocked, eyes = s.eyesOpen
    let seconds = video ? s.snapSeconds : s.elapsedSeconds
    HStack(spacing: 6) {
      HStack(spacing: Self.spacing) {
        RecordingIcon(voice: Self.hasVoice(s), eyes: eyes)
        if !video, s.openingMicrophone, s.phase != .paused {
          // Words are lost until sound arrives, so there is no line and no time yet.
          MicrophoneStarting().frame(width: Self.wave + Self.spacing + Self.time, height: 22)
        } else {
          wave(eyes: eyes).frame(width: Self.wave, height: 22)
          Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
            .font(.system(size: 13, weight: .medium)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.7).frame(width: Self.time)
        }
        if !s.inSession, !video, s.agentTake, s.circles > 0 {
          Text(Self.pictures(s.circles)).font(.system(size: 11.5)).lineLimit(1)
            .foregroundStyle(.white.opacity(0.9))
            .frame(width: Self.chip(s.circles), height: 20)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            .tip(s.circles == 1 ? "1 circled picture so far" : "\(s.circles) circled pictures so far")
            .accessibilityElement().accessibilityLabel("\(s.circles) pictures")
        }
      }
      HStack(spacing: 0) {
        // First, so nothing under the pointer moves when it comes with the screen.
        myCamera(eyes)
        if s.canMoveEyes { eyesButton(eyes) }
        if full {
          button("Add a prompt", "wand.and.stars") { wand(video: video) }
          if video {
            button(s.cameraTip.name, "photo", keys: s.cameraTip.keys) { s.quickPicture() }
          } else {
            let paused = s.phase == .paused
            button(
              paused ? "Resume" : "Pause", paused ? "play.fill" : "pause.fill",
              keys: s.keys.bindings[.pause]?.label
            ) { s.act(.pause) }
          }
        }
        if !video, !s.takesNote {
          button(s.cameraTip.name, "photo", keys: s.cameraTip.keys) { s.quickPicture() }
        }
        if video { button("Cancel the video", "xmark") { s.cancelSnap() } } else { CancelButton(s: s) }
        if full {
          button(
            video || s.hasCaptures ? "Finish" : "Finish and insert", "checkmark",
            keys: video ? s.pressShortcuts[.record]?.label : s.keys.bindings[.toggle]?.label
          ) {
            if video { s.finishSnap() } else { s.act(.toggle) }
          }
        }
      }.foregroundStyle(.white.opacity(0.92))
    }.buttonStyle(.plain).padding(.leading, Self.leading).padding(.trailing, Self.trailing)
      .frame(width: Self.width(s), height: WidgetSize.pill).onNightPill()
      .frame(width: Self.room(s), alignment: .trailing)
      .animation(still ? nil : .easeOut(duration: 0.18), value: eyes)
  }
  private func eyesButton(_ on: Bool) -> some View {
    Button {
      s.clickEyes()
    } label: {
      ModeIcon(mode: .snap, size: 16, closed: !on).frame(width: Self.eyesWide - 3, height: 26)
        .background(.white.opacity(on ? 0.2 : 0), in: RoundedRectangle(cornerRadius: 8))
        .frame(width: Self.eyesWide, height: 34).contentShape(Rectangle())
    }.tip(
      Tip(
        on ? "Stop the screen. Your voice goes on." : "Add the screen",
        // While the screen is on the record keys end it all, so they are not this button's.
        keys: on ? nil : s.pressShortcuts[.record]?.label))
      .accessibilityLabel("Screen").accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isToggle)
  }
  /// Your face in the video, and the arrow to the cameras, while the screen is recorded.
  @ViewBuilder private func myCamera(_ eyes: Bool) -> some View {
    if eyes {
      faceButton
      CameraArrow(s: s)
    }
  }
  private var faceButton: some View {
    let on = s.faceOn, starting = s.faceStarting
    return Button {
      s.toggleFace()
    } label: {
      Group {
        if starting {
          ProgressView().controlSize(.small).scaleEffect(0.65)
        } else {
          Image(systemName: "person.crop.square").font(.system(size: 14, weight: .medium))
        }
      }.frame(width: Self.button - 3, height: 26)
        .background(.white.opacity(on ? 0.2 : 0), in: RoundedRectangle(cornerRadius: 8))
        .frame(width: Self.button, height: 34).contentShape(Rectangle())
    }.tip(Tip(starting ? "Starting your camera" : on ? "Hide my camera" : "Show my camera"))
      .accessibilityLabel("My camera").accessibilityValue(starting ? "Starting" : on ? "On" : "Off")
      .accessibilityAddTraits(.isToggle)
  }
  @ViewBuilder private func wave(eyes: Bool) -> some View {
    if s.phase == .paused {
      Image(systemName: "pause.fill").foregroundStyle(waitAmber).accessibilityLabel("Paused")
    } else {
      Wave(meter: s.meter, color: eyes ? cancelRed : jade).accessibilityHidden(true)
    }
  }
  private func wand(video: Bool) {
    if video {
      s.finishSnap(adding: true)
    } else if s.hasCaptures {
      s.addToMagic()
    } else {
      s.transform()
    }
  }
  private func button(
    _ name: String, _ symbol: String, keys: String? = nil, _ run: @escaping () -> Void
  ) -> some View {
    Button(action: run) {
      Image(systemName: symbol).symbolRenderingMode(.monochrome)
        .font(.system(size: 13, weight: .medium))
        .frame(width: Self.button, height: 34).contentShape(Rectangle())
    }.tip(Tip(name, keys: keys)).accessibilityLabel(name)
  }
}

/// In place of the line and the time until the first sound arrives. It takes the same room, so
/// nothing moves when they come. A quick start shows no words that would only flash.
private struct MicrophoneStarting: View {
  @State private var slow = false
  var body: some View {
    HStack(spacing: 7) {
      ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 16, height: 16)
      Text("Starting…").font(.system(size: 12.5, weight: .medium)).lineLimit(1)
        .foregroundStyle(.white.opacity(0.8))
    }.opacity(slow ? 1 : 0)
      .onAppear { withAnimation(.linear(duration: 0.1).delay(0.15)) { slow = true } }
      .accessibilityElement().accessibilityLabel("Starting the microphone")
  }
}

/// Over the recording pill when a video goes on without the face that was asked for, or when a
/// session has something to say while its working space is folded away.
struct FaceNotePill: View {
  let note: String
  var icon = "video.slash"
  static let height: CGFloat = 32
  private static let side: CGFloat = 13, iconWidth: CGFloat = 18, spacing: CGFloat = 8
  /// Measured, so the panel can be sized before it is drawn.
  static func width(_ note: String) -> CGFloat {
    let text = (note as NSString).size(
      withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .medium)]
    ).width.rounded(.up) + 1
    return side * 2 + iconWidth + spacing + text
  }
  var body: some View {
    HStack(spacing: Self.spacing) {
      Image(systemName: icon).foregroundStyle(waitAmber).frame(width: Self.iconWidth)
        .accessibilityHidden(true)
      Text(note).fontWeight(.medium).lineLimit(1).fixedSize()
    }.font(.system(size: 11.5)).frame(width: Self.width(note), height: Self.height)
      .onNightPill(waitAmber.opacity(0.5))
  }
}

/// Over the recording pill while the microphone hears nothing.
struct QuietPill: View {
  let s: Studio, microphone: String
  static let height: CGFloat = 32
  static let button = "Change"
  private static let spacing: CGFloat = 8, side: CGFloat = 13, icon: CGFloat = 15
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
      Image(systemName: "mic.slash").foregroundStyle(waitAmber).frame(width: Self.icon)
        .accessibilityHidden(true)
      Text(Self.words(microphone)).fontWeight(.medium).lineLimit(1).fixedSize()
        .accessibilityLabel("The microphone hears nothing. \(microphone)")
      InputButton(s: s, kind: .microphone) { Text(Self.button) }.buttonStyle(.plain).fontWeight(.semibold)
        .foregroundStyle(paleFill).fixedSize().tip("Choose another microphone. Recording goes on.")
    }.font(.system(size: 11.5)).frame(width: Self.width(microphone), height: Self.height)
      .onNightPill(waitAmber.opacity(0.5))
  }
}

enum WidgetTip: CaseIterable { case held, speech, snap, feedback, settings, highlight }

/// Icons only. The name and shortcut of the one under the pointer show above it.
private struct OpenWidget: View {
  @ObservedObject var s: Studio
  var preset: WidgetTip?
  @ViewState private var hovered: WidgetTip?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private static let button: CGFloat = 40
  private static func items(_ s: Studio) -> [WidgetTip] {
    var items: [WidgetTip] = s.shelf == nil ? [.speech] : [.held, .speech]
    if s.library.preferences.snapOff != true { items.append(.snap) }
    return items + [.feedback, .settings]
  }
  private static func width(_ s: Studio) -> CGFloat { CGFloat(items(s).count) * button + 11 }
  /// While a prompt is held its tray stays in the middle, so the other icons sit to the right.
  private static func shift(_ s: Studio) -> CGFloat {
    s.shelf == nil ? 0 : (width(s) - button) / 2 - 5
  }
  /// The settings box stays over the icons, as far as the panel has room.
  static func boxShift(_ s: Studio) -> CGFloat {
    guard s.shelf != nil else { return 0 }
    return min(shift(s), (WidgetSize.openWidth(held: true) - QuickSettings.width) / 2 - 3)
  }
  private var items: [WidgetTip] { Self.items(s) }
  private var width: CGFloat { Self.width(s) }
  /// From the middle of the pill to the middle of an icon.
  private func center(_ item: WidgetTip) -> CGFloat {
    if item == .highlight { return width / 2 + HighlightCircle.gap + HighlightCircle.small / 2 }
    let index = CGFloat(items.firstIndex(of: item) ?? 0)
    return -width / 2 + 5 + index * Self.button + Self.button / 2 + (item == .feedback || item == .settings ? 1 : 0)
  }
  var body: some View {
    let shift = Self.shift(s)
    VStack(spacing: 6) {
      if !s.showsQuickSettings {
        let item = preset ?? hovered ?? (s.shelf == nil ? nil : .held)
        ZStack {
          if let item { name(item, at: shift + center(item)).transition(.opacity) }
        }.frame(height: TipView.height)
          .animation(reduceMotion ? nil : .easeOut(duration: Tips.fadeIn), value: item == nil)
      }
      HStack(spacing: 0) {
        ForEach(items, id: \.self) { item in
          if item == .feedback {
            Rectangle().fill(.white.opacity(0.18)).frame(width: 1, height: 14)
              .accessibilityHidden(true)
          }
          icon(item)
        }
      }.buttonStyle(.plain).padding(.horizontal, 5).frame(height: 36)
        .onNightPill()
        .overlay(alignment: .trailing) {
          HighlightCircle(
            s: s, size: HighlightCircle.small, lit: (preset ?? hovered) == .highlight, tips: false
          )
            .pointerWatched { inside in
              if inside { hovered = .highlight } else if hovered == .highlight { hovered = nil }
            }.offset(x: HighlightCircle.gap + HighlightCircle.small)
        }
        .offset(x: shift)
    }.frame(width: WidgetSize.openWidth(held: s.shelf != nil))
  }
  private func words(_ item: WidgetTip) -> Tip {
    switch item {
    case .held: return Tip("Prompt held", keys: s.pasteLabel)
    case .speech: return Tip("Speech", keys: s.keys.bindings[.toggle]?.label)
    case .snap: return Tip("Screen", keys: s.pressShortcuts[.record]?.label)
    case .feedback: return Tip("Feedback")
    case .settings: return Tip("Settings")
    case .highlight:
      return s.highlightTip
    }
  }
  private func name(_ item: WidgetTip, at x: CGFloat) -> some View {
    let tip = words(item)
    let room = max(0, (WidgetSize.openWidth(held: s.shelf != nil) - TipView.size(tip).width) / 2 - 2)
    return TipView(tip: tip)
      .offset(x: min(room, max(-room, x))).allowsHitTesting(false).accessibilityHidden(true)
  }
  private func icon(_ item: WidgetTip) -> some View {
    let spoken = words(item).spoken
    return Button {
      switch item {
      case .held: s.openShelf()
      case .speech: s.act(.lock)
      case .snap: s.record()
      case .feedback: s.openNote()
      case .settings:
        if s.showsQuickSettings { s.stopLearning() }
        s.showsQuickSettings.toggle()
      case .highlight: s.clickHighlight()
      }
    } label: {
      Group {
        switch item {
        case .held: TrayIcon().heldDot()
        case .speech: ModeIcon(mode: .speech)
        case .snap: ModeIcon(mode: .snap)
        case .feedback:
          Image(systemName: "lightbulb").font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white.opacity(0.85))
        case .settings: SettingsIcon().foregroundStyle(.white.opacity(0.85))
        case .highlight: EmptyView()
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
      Circle().fill(waitAmber).frame(width: 6, height: 6).offset(x: 3, y: -2)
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
        Image(systemName: "wand.and.stars").symbolRenderingMode(.monochrome).font(.system(size: 13, weight: .medium))
          .foregroundStyle(.white.opacity(0.85))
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
      .onNight()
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
