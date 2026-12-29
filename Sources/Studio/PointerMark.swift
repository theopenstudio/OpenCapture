import AppKit
import DictationCore
import SwiftUI

/// What the round mark beside the pointer shows while something records.
struct PointerMark: Equatable {
  /// The microphone is listening.
  var wave: Bool
  /// A video records.
  var dot: Bool
  var paused = false

  static let circle: CGFloat = 20, red: CGFloat = 12, gap: CGFloat = 3
  var size: CGSize {
    let parts = (dot ? [Self.red] : []) + (wave ? [Self.circle] : [])
    return CGSize(
      width: parts.reduce(0, +) + CGFloat(max(0, parts.count - 1)) * Self.gap,
      height: Self.circle)
  }
}

extension Studio {
  var pointerMark: PointerMark? {
    guard library.preferences.pointerMark ?? true, !cancelling, demo == nil, snapState != .picking
    else { return nil }
    let speaking = phase == .recording || phase == .paused
    let filming = snapState == .filming && snapFilmRunning
    let mark = PointerMark(
      wave: speaking || filming && filmSound, dot: filming, paused: phase == .paused)
    return mark.wave || mark.dot ? mark : nil
  }
  func setPointerMark(_ on: Bool) {
    library.preferences.pointerMark = on ? nil : false
    save()
    followPointer()
  }
}

/// The red dot and the wave, drawn in layers: it moves thirty times a second.
final class PointerMarkView: NSView {
  static let bars = 4
  static let bar: CGFloat = 2, gap: CGFloat = 1.6, tallest: CGFloat = 12
  private let meter: LevelMeter?
  private var timer: Timer?
  private let dot = CALayer(), disc = CALayer(), wave = CAShapeLayer()
  var shows: PointerMark { didSet { if shows != oldValue { arrange() } } }

  init(_ shows: PointerMark, meter: LevelMeter?) {
    (self.shows, self.meter) = (shows, meter)
    super.init(frame: NSRect(origin: .zero, size: shows.size))
    wantsLayer = true
    let night = CGColor(red: 0x0E / 255, green: 0x13 / 255, blue: 0x12 / 255, alpha: 1)
    let edge = CGColor(gray: 1, alpha: 0.3)
    disc.backgroundColor = night
    disc.borderColor = edge
    disc.borderWidth = 1
    disc.cornerRadius = PointerMark.circle / 2
    dot.backgroundColor = CGColor(red: 1, green: 0.27, blue: 0.23, alpha: 1)
    dot.borderColor = night
    dot.borderWidth = 2
    dot.cornerRadius = PointerMark.red / 2
    wave.fillColor = CGColor(red: 0xA9 / 255, green: 0xE8 / 255, blue: 0xB6 / 255, alpha: 1)
    for part in [dot, disc] { layer?.addSublayer(part) }
    disc.addSublayer(wave)
    setAccessibilityElement(false)
    arrange()
  }
  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
  deinit { timer?.invalidate() }

  private func arrange() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    frame.size = shows.size
    dot.isHidden = !shows.dot
    disc.isHidden = !shows.wave
    dot.frame = CGRect(
      x: 0, y: (PointerMark.circle - PointerMark.red) / 2, width: PointerMark.red,
      height: PointerMark.red)
    disc.frame = CGRect(
      x: shows.dot ? PointerMark.red + PointerMark.gap : 0, y: 0, width: PointerMark.circle,
      height: PointerMark.circle)
    wave.frame = disc.bounds
    alphaValue = shows.paused ? 0.5 : 1
    CATransaction.commit()
    draw()
    run()
  }
  /// Only while it listens and is on a window. It does not breathe on its own, so Reduce Motion
  /// has nothing to take away.
  private func run() {
    let moves = window != nil && shows.wave && !shows.paused
    guard moves != (timer != nil) else { return }
    timer?.invalidate()
    timer = nil
    guard moves else { return }
    let next = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.draw() }
    }
    RunLoop.main.add(next, forMode: .common)
    timer = next
  }
  var isRunning: Bool { timer != nil }
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    run()
  }
  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    let scale = window?.backingScaleFactor ?? 2
    for part in [dot, disc, wave] { part.contentsScale = scale }
  }
  private func draw() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    wave.path = Self.path(levels: shows.paused ? [] : meter?.levels ?? [])
    CATransaction.commit()
  }
  /// The newest levels, tallest in the middle. A quiet room lies flat.
  static func heights(_ levels: [Double]) -> [CGFloat] {
    let weights: [CGFloat] = [0.7, 1, 0.85, 0.55]
    return (0..<bars).map { i in
      let level = levels.count > i ? levels[levels.count - 1 - i] : 0
      let energy = CGFloat(min(1, max(0, (level - 0.22) / 0.5)))
      return bar + energy * (tallest - bar) * weights[i]
    }
  }
  static func path(levels: [Double]) -> CGPath {
    let path = CGMutablePath()
    let width = CGFloat(bars) * (bar + gap) - gap, side = (PointerMark.circle - width) / 2
    for (i, height) in heights(levels).enumerated() {
      path.addRoundedRect(
        in: CGRect(
          x: side + CGFloat(i) * (bar + gap), y: (PointerMark.circle - height) / 2, width: bar,
          height: height), cornerWidth: bar / 2, cornerHeight: bar / 2)
    }
    return path
  }
}

/// The mark, and beside it on the same line the words about the highlight key.
final class PointerNoteView: NSView {
  static let gap: CGFloat = 4
  let mark: PointerMarkView?
  let words: NSView?
  private(set) var wordsShow = false

  init(key: String?, mark: PointerMark?, meter: LevelMeter?) {
    self.mark = mark.map { PointerMarkView($0, meter: meter) }
    words = key.map { NSHostingView(rootView: HighlightHint(key: $0)) }
    super.init(frame: .zero)
    for part in [self.mark, words].compactMap({ $0 }) { addSubview(part) }
    words?.frame.size = words?.fittingSize ?? .zero
    show(words: mark == nil)
  }
  @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

  /// Lays out and returns the size it needs now: with the words hidden, the mark alone.
  @discardableResult func show(words shows: Bool) -> CGSize {
    wordsShow = shows && words != nil
    words?.isHidden = !wordsShow
    let marked = mark?.shows.size ?? .zero
    let written = wordsShow ? words?.frame.size ?? .zero : .zero
    let gap = marked.width > 0 && written.width > 0 ? Self.gap : 0
    let size = CGSize(
      width: marked.width + gap + written.width, height: max(marked.height, written.height))
    mark?.setFrameOrigin(CGPoint(x: 0, y: (size.height - marked.height) / 2))
    words?.setFrameOrigin(CGPoint(x: marked.width + gap, y: (size.height - written.height) / 2))
    frame.size = size
    return size
  }
}

/// Carries the mark and the note about the highlight key under the pointer. Clicks pass through it.
/// One window for as long as there is something to show, so what leaves it out of pictures and
/// videos keeps doing so while it changes.
@MainActor final class PointerHint {
  /// Over the widget it would cover what the person came for.
  var isOurs: (CGPoint) -> Bool = { _ in false }
  var meter: LevelMeter?
  private(set) var key: String?
  private(set) var mark: PointerMark?
  private var note = HighlightNote(), timer: Timer?, panel: NSPanel?
  /// Left out of every picture and video.
  var windows: [CGWindowID] { [panel?.captureID].compactMap { $0 } }
  /// Both nil takes it away at once.
  func follow(_ key: String?, mark: PointerMark? = nil) {
    guard key != self.key || mark != self.mark else { return }
    if key != self.key { note = HighlightNote() }
    let rebuild = key != self.key || (mark == nil) != (self.mark == nil)
    (self.key, self.mark) = (key, mark)
    guard key != nil || mark != nil else {
      timer?.invalidate()
      timer = nil
      // The wave stops with its window.
      panel?.contentView = nil
      panel?.close()
      panel = nil
      return
    }
    if let panel {
      if rebuild {
        panel.contentView = PointerNoteView(key: key, mark: mark, meter: meter)
      } else if let mark {
        (panel.contentView as? PointerNoteView)?.mark?.shows = mark
      }
    }
    guard timer == nil else { return }
    let next = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.move() }
    }
    RunLoop.main.add(next, forMode: .common)
    timer = next
  }
  private func move() {
    let pointer = NSEvent.mouseLocation, now = ProcessInfo.processInfo.systemUptime
    let free = !isOurs(pointer)
    let words = note.see(pointer, at: now, wanted: free && key != nil)
    guard free, words || mark != nil,
      let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) })
    else {
      if panel?.isVisible == true { panel?.orderOut(nil) }
      return
    }
    let panel = panel ?? Self.make(key, mark: mark, meter: meter)
    self.panel = panel
    guard let view = panel.contentView as? PointerNoteView else { return }
    let size = view.show(words: words)
    let place = HighlightNote.place(size, pointer: pointer, screen: screen.frame)
    if panel.frame != place { panel.setFrame(place, display: false) }
    if !panel.isVisible { panel.orderFrontRegardless() }
  }
  static func make(_ key: String?, mark: PointerMark? = nil, meter: LevelMeter? = nil) -> NSPanel {
    let view = PointerNoteView(key: key, mark: mark, meter: meter)
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: view.frame.size),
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
