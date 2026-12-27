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
  }
  override func mouseEntered(with event: NSEvent) {
    pendingExit?.cancel()
    onHover?(true)
  }
  override func mouseExited(with event: NSEvent) {
    pendingExit?.cancel()
    let task = DispatchWorkItem { [weak self] in
      guard let self, let window = self.window, !window.frame.contains(NSEvent.mouseLocation) else {
        return
      }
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
private let cancelRed = Color(red: 1, green: 0.42, blue: 0.40)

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
  var body: some View {
    Group {
      if s.cancelling {
        cancelling
      } else if s.asking {
        TransformField(s: s)
      } else if s.phase == .idle && s.pasting {
        pill {
          ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16, height: 16)
          Text("Pasting").font(.system(size: 12, weight: .medium))
        }
      } else if s.phase == .idle && s.receipt == Studio.promptPasted {
        pill {
          Image(systemName: "checkmark").foregroundStyle(jade)
          Text(s.receipt).font(.system(size: 12, weight: .medium))
          Button("Bring back") { s.bringBack() }.font(.system(size: 12, weight: .semibold))
            .foregroundStyle(jade)
        }
      } else if s.phase == .idle && s.receipt.isEmpty && s.previewText.isEmpty && s.shelf != nil {
        if s.shelfOpen { ShelfView(s: s) } else { heldPrompt }
      } else if s.phase == .idle && !s.previewText.isEmpty {
        preview
      } else if s.phase == .idle && s.receipt.isEmpty && s.widgetHovered {
        HStack(spacing: 0) {
          Button {
            s.act(.lock)
          } label: {
            HStack(spacing: 7) {
              ZStack {
                Circle().strokeBorder(.white.opacity(0.55), lineWidth: 1)
                Circle().fill(Color(red: 1, green: 0.52, blue: 0.47)).padding(3)
              }.frame(width: 14, height: 14)
              Text("Record").font(.system(size: 12, weight: .semibold))
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }.frame(width: 81, height: 32).contentShape(Rectangle())
          }.help("Start hands-free recording").accessibilityLabel("Record")
          Rectangle().fill(.white.opacity(0.16)).frame(width: 1, height: 13)
            .accessibilityHidden(true)
          Button {
            s.openFromWidget(.settings)
          } label: {
            Image(systemName: "gearshape").font(.system(size: 12, weight: .medium))
              .foregroundStyle(.white.opacity(0.8)).frame(width: 32, height: 32)
              .contentShape(Rectangle())
          }.help("Settings").accessibilityLabel("Settings")
        }.buttonStyle(.plain).padding(.horizontal, 4).fixedSize()
          .background(night, in: Capsule())
          .overlay(Capsule().strokeBorder(.white.opacity(0.17), lineWidth: 0.75)
            .allowsHitTesting(false))
      } else if s.phase == .idle && s.receipt.isEmpty {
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
        }.buttonStyle(.plain).help("Start hands-free dictation").accessibilityLabel(
          "Start OpenSpeech dictation")
      } else {
        HStack(spacing: 9) {
          if s.phase == .recording || s.phase == .paused {
            if s.phase == .paused {
              Image(systemName: "pause.fill").foregroundStyle(jade)
            } else if s.openingMicrophone {
              // Words are lost until the microphone is on, so do not look ready.
              ProgressView().controlSize(.small).scaleEffect(0.7)
                .frame(width: s.recordingLocked ? 56 : 70, height: 24)
                .accessibilityLabel("Starting the microphone")
            } else {
              Ribbon(meter: s.meter).accessibilityHidden(true).frame(width: s.recordingLocked ? 56 : 70, height: 24)
            }
            if s.agentTake {
              HStack(spacing: 4) {
                Text("Agent").font(.system(size: 11, weight: .semibold))
                if s.circles > 0 {
                  Image(systemName: "photo").font(.system(size: 9, weight: .semibold))
                  Text("\(s.circles)").font(.system(size: 11, weight: .bold)).monospacedDigit()
                }
              }.foregroundStyle(night).padding(.horizontal, 7).frame(height: 18)
                .background(jade, in: Capsule()).fixedSize()
                .accessibilityLabel("Agent mode, \(s.circles) pictures")
            }
            Text(String(format: "%d:%02d", s.elapsedSeconds / 60, s.elapsedSeconds % 60)).font(
              .system(size: 11, weight: .medium, design: .monospaced)
            ).foregroundStyle(.white.opacity(0.82))
            if s.recordingLocked {
              Button {
                s.act(.pause)
              } label: {
                Image(systemName: s.phase == .paused ? "play.fill" : "pause.fill")
              }.help(s.phase == .paused ? "Resume" : "Pause")
              if !s.agentTake {
                Button {
                  s.transform()
                } label: {
                  Image(systemName: "wand.and.stars").font(.system(size: 13, weight: .semibold))
                }.help("Transform: stop and say what to do with it").accessibilityLabel("Transform")
              }
              Button {
                s.act(.toggle)
              } label: {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 16)).foregroundStyle(
                  jade)
              }.help(s.agentTake ? "Finish" : "Finish and insert")
            }
            cancelButton
          } else if s.phase == .transcribing || s.phase == .cleaning {
            ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16, height: 16)
            Text(s.phase == .transcribing ? "Transcribing" : "Cleaning up").font(
              .system(size: 12, weight: .medium))
            cancelButton
          } else {
            Image(systemName: s.receiptIcon).foregroundStyle(jade)
            Text(s.receipt).font(.system(size: 12, weight: .medium)).lineLimit(1)
          }
        }.buttonStyle(.plain).padding(.horizontal, 14).frame(height: 34).background(
          night, in: Capsule()
        ).overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.8))
      }
    }.contextMenu {
      if s.remaining > 0 { Button("Undo Last Paste") { s.undo() } }
      if s.pastedShelf != nil { Button("Bring Back Last Prompt") { s.bringBack() } }
      Button("Settings…") { s.openFromWidget(.settings) }
      Button("Quit OpenSpeech") { NSApp.terminate(nil) }
    }.foregroundStyle(.white).preferredColorScheme(.dark).frame(
      maxWidth: .infinity, maxHeight: .infinity)
  }
  private func pill<T: View>(@ViewBuilder _ content: () -> T) -> some View {
    HStack(spacing: 9) { content() }.buttonStyle(.plain).lineLimit(1).fixedSize()
      .padding(.horizontal, 14).frame(height: 34).background(night, in: Capsule())
      .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.8).allowsHitTesting(false))
  }
  /// The folded shelf. It stays small until it is pasted or opened.
  private var heldPrompt: some View {
    Button {
      s.openShelf()
    } label: {
      pill {
        Image(systemName: "tray.full.fill").font(.system(size: 12)).foregroundStyle(jade)
        Text("Prompt held").font(.system(size: 12, weight: .medium))
        Text(s.pasteLabel).font(.system(size: 11, weight: .semibold)).foregroundStyle(jade)
      }.contentShape(Capsule())
    }.buttonStyle(.plain).help("Open the held prompt. \(s.pasteLabel) pastes it.")
      .accessibilityLabel("Prompt held. \(s.pasteLabel) pastes it.")
  }
  /// The pill fills from the left; the take is discarded when it is full.
  private var cancelling: some View {
    HStack(spacing: 10) {
      Text("Cancelling").font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white.opacity(0.85))
      Button {
        s.keep()
      } label: {
        Text("Keep this recording").font(.system(size: 12, weight: .semibold))
          .foregroundStyle(night).padding(.horizontal, 10).frame(height: 24)
          .background(jade, in: Capsule()).contentShape(Capsule())
      }.help("Stop cancelling and keep what you said")
    }.buttonStyle(.plain).lineLimit(1).fixedSize()
      .padding(.leading, 14).padding(.trailing, 5).frame(height: 34)
      .background {
        ZStack(alignment: .leading) {
          night
          GeometryReader { box in
            cancelRed.opacity(0.38).frame(width: box.size.width * s.cancelFraction)
              .animation(.linear(duration: 0.1), value: s.cancelFraction)
          }
        }.clipShape(Capsule()).accessibilityHidden(true)
      }
      .overlay(
        Capsule().stroke(.white.opacity(0.18), lineWidth: 0.8).allowsHitTesting(false))
  }
  private var cancelButton: some View {
    Button {
      s.act(.cancel)
    } label: {
      Image(systemName: "xmark.circle.fill")
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(cancelRed)
        .frame(width: 24, height: 28)
        .contentShape(Rectangle())
    }.accessibilityLabel("Cancel dictation").help("Cancel · Esc")
  }
  private var preview: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        Image(systemName: "text.alignleft").foregroundStyle(jade)
        Text(s.receipt).font(.system(size: 11, weight: .semibold)).foregroundStyle(
          .white.opacity(0.8))
        Spacer()
        Button {
          s.copyPreview()
        } label: {
          Label("Copy", systemImage: "doc.on.doc").font(.system(size: 11, weight: .medium))
        }.foregroundStyle(jade)
        Button {
          s.dismissReceipt()
        } label: {
          Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).frame(
            width: 20, height: 20)
        }.accessibilityLabel("Dismiss transcript")
      }.buttonStyle(.plain)
      ScrollView {
        Text(s.previewText).font(.system(size: 13)).lineSpacing(2).frame(
          maxWidth: .infinity, alignment: .leading)
      }.frame(maxHeight: 76)
      GeometryReader { box in
        ZStack(alignment: .leading) {
          Capsule().fill(.white.opacity(0.12))
          Capsule().fill(jade.opacity(0.75)).frame(width: box.size.width * s.previewFraction)
        }
      }.frame(height: 2)
    }.padding(12).background(night, in: RoundedRectangle(cornerRadius: 16)).overlay(
      RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.17))
    ).padding(3)
  }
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
