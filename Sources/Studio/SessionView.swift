import AVFoundation
import AppKit
import DictationCore
import SwiftUI

/// Sizes of the working space, so the panel can be sized before it is drawn.
@MainActor enum SpaceBox {
  static let tile = CGSize(width: 113, height: 73), gap: CGFloat = 7, side: CGFloat = 16
  /// Seven side by side at most. More scroll.
  static let most = tile.width * 7 + gap * 6 + side * 2
  static let hint = "or drag them into any app", video = "add ⌘ for video"
  static let height: CGFloat = 172
  static let large = CGSize(width: 560, height: 342), foot: CGFloat = 42
  /// Between the large one, the space and the pill.
  static let apart: CGFloat = 8
  static func wide(_ text: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular)
    -> CGFloat
  {
    (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)])
      .width.rounded(.up) + 1
  }
  /// The three picture keys, with or without their names. A video of its own has none.
  private static func keys(_ s: Studio, names: Bool) -> CGFloat {
    guard s.takesPictures else { return 0 }
    var width: CGFloat = names ? 8 + 14 * 3 + wide(video, 12) : 8 + 14 * 2
    for pick in SessionShortcut.Pick.allCases {
      let label: String = SessionShortcut.key(pick).label
      // The symbol, and the cap of its keys with their spacing.
      let cap: CGFloat = wide(label, 11, .medium) + CGFloat(label.count) + 10
      width += 16 + 6 + cap
      if names { width += 6 + wide(pick.rawValue.capitalized, 12, .medium) }
    }
    return width
  }
  /// The strip is as wide as its tiles and its row of buttons need. The keys get their names, and
  /// the row its hint, only where the tiles leave room for them.
  static func fit(_ s: Studio) -> (width: CGFloat, names: Bool, hint: Bool) {
    let count = CGFloat(min(s.captured.count, 7))
    let tiles: CGFloat = count * tile.width + max(0, count - 1) * gap + side * 2
    // Three buttons with their padding, and the space between them.
    var buttons: CGFloat = side * 2 + 92
    for name in ["Paste all", "Copy", "Delete all"] { buttons += wide(name, 12, .semibold) }
    let said: String? = s.sessionPasting ? "Pasting" : s.sessionNote
    if let said { buttons += wide(said, 12) + 12 }
    let names = tiles >= buttons + keys(s, names: true)
    let row: CGFloat = buttons + keys(s, names: names)
    let hints = said == nil && tiles >= row + wide(hint, 12) + 12
    return (min(most, max(tiles, row)).rounded(.up), names, hints)
  }
  static func size(_ s: Studio) -> NSSize {
    let pill = WidgetSize.recording(s)
    guard s.trayShown else { return pill }
    var height = pill.height + apart + Self.height
    var width = fit(s).width
    if s.shownCapture != nil {
      height += apart + large.height + foot
      width = max(width, large.width)
    }
    return NSSize(width: max(pill.width, width + 6), height: height)
  }
}
extension Studio {
  /// What the tray would say, while it is closed.
  var foldedNote: String? {
    (speaking || snapState == .filming) && !trayShown ? sessionNote : nil
  }
  /// The one under the pointer, once it can be shown.
  var shownCapture: Captured? {
    guard trayShown, let largeCapture else { return nil }
    return captured.first { $0.number == largeCapture && $0.url != nil }
  }
}

/// What this recording captured, in order, over the pill. It opens from the small stack.
struct CaptureSpace: View {
  @ObservedObject var s: Studio
  @ViewState private var leaving: DispatchWorkItem?

  var body: some View {
    VStack(spacing: SpaceBox.apart) {
      if let shown = s.shownCapture {
        large(shown).onHover { rest(on: $0 ? shown.number : nil) }
      }
      full.buttonStyle(.plain).frame(width: SpaceBox.fit(s).width).onNight(16)
    }
    .onDisappear { s.largeCapture = nil }
  }
  /// Large at once. Leaving waits a moment, so the pointer can go from the small one to the large one.
  private func rest(on number: Int?) {
    leaving?.cancel()
    leaving = nil
    if let number {
      s.largeCapture = number
      return
    }
    let work = DispatchWorkItem { [weak s] in s?.largeCapture = nil }
    leaving = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
  }

  private var full: some View {
    VStack(spacing: 0) {
      ScrollViewReader { scroll in
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: SpaceBox.gap) {
            ForEach(s.captured) { item in
              CaptureTile(s: s, item: item) { rest(on: $0 ? item.number : nil) }.id(item.number)
            }
          }.padding(.horizontal, SpaceBox.side).padding(.vertical, 3)
        }
        .onChange(of: s.captured.last?.number) { _, last in
          if let last { scroll.scrollTo(last, anchor: .trailing) }
        }
      }.frame(height: SpaceBox.tile.height + 28).padding(.top, 11)
      Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.horizontal, SpaceBox.side)
        .padding(.top, 8)
      HStack(spacing: 8) {
        let count = s.pickedFiles.count
        let some = !s.picked.isEmpty
        Button(some ? "Paste \(count)" : count > 1 ? "Paste all" : "Paste") { s.pasteCaptured() }
          .buttonStyle(.pale).disabled(count == 0 || s.sessionPasting)
          .tip("Paste into the text box you are in. Recording goes on.")
        Button { s.copyCaptured(s.pickedFiles) } label: {
          Text("Copy").font(.system(size: 12, weight: .semibold)).padding(.horizontal, 10)
            .frame(height: PaleButton.height)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }.disabled(count == 0).tip(some ? "Copy the chosen ones" : "Copy them all")
        Button { s.deleteCaptured() } label: {
          Text(some ? "Delete \(count)" : "Delete all").font(.system(size: 12, weight: .semibold))
            .lineLimit(1).fixedSize().padding(.horizontal, 10).frame(height: PaleButton.height)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }.disabled(count == 0 || s.sessionPasting).tip("To the Trash. You can undo it.")
        said(SpaceBox.hint).padding(.leading, 4)
        Spacer(minLength: 0)
        // A video of its own has only its camera.
        if s.takesPictures { keys }
      }.padding(.horizontal, SpaceBox.side).frame(maxHeight: .infinity)
    }.frame(height: SpaceBox.height)
  }
  private func said(_ usual: String) -> some View {
    Text(s.sessionPasting ? "Pasting" : s.sessionNote ?? (SpaceBox.fit(s).hint ? usual : "")).font(.system(size: 12)).lineLimit(1)
      .foregroundStyle(.white.opacity(s.sessionNote == nil ? 0.6 : 0.95))
  }
  private var keys: some View {
    let names = SpaceBox.fit(s).names
    return HStack(spacing: 14) {
      key(.area, "Area", "viewfinder", "Drag an area", names)
      key(.window, "Window", "macwindow", "The window under the pointer", names)
      key(.screen, "Screen", "display", "The display the pointer is on", names)
      if names {
        Text(SpaceBox.video).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
      }
    }.fixedSize()
  }
  private func key(
    _ pick: SessionShortcut.Pick, _ name: String, _ symbol: String, _ help: String, _ named: Bool
  ) -> some View {
    Button {
      s.capture(pick, video: NSEvent.modifierFlags.contains(.command), byButton: true)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: symbol).font(.system(size: 12, weight: .medium))
        if named { Text(name).font(.system(size: 12, weight: .medium)) }
        Text(SessionShortcut.key(pick).label).font(.system(size: 11, weight: .medium)).kerning(1)
          .foregroundStyle(.white.opacity(0.65)).padding(.horizontal, 5).frame(height: 18)
          .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
      }.frame(height: 26).contentShape(Rectangle())
    }.tip((named ? "" : name + ": ") + help + ". With ⌘ it is a video.").accessibilityLabel(name + " picture")
  }

  private func large(_ item: Captured) -> some View {
    let place = (s.captured.firstIndex(of: item) ?? 0) + 1
    return VStack(spacing: 0) {
      CapturePicture(item: item, large: true)
        .frame(width: SpaceBox.large.width - 2, height: SpaceBox.large.height - 1)
        .background(.black.opacity(0.45)).clipped()
        .overlay { CaptureGrip(s: s, files: { item.url.map { [$0] } ?? [] }) }
      HStack(spacing: 8) {
        Text(item.name + " at " + Captured.clock(item.start)).font(.system(size: 12.5, weight: .semibold))
        Text("\(place) of \(s.captured.count)").font(.system(size: 12.5)).foregroundStyle(.white.opacity(0.6))
        Spacer()
        icon("square.on.square", "Copy") { if let url = item.url { s.copyCaptured([url]) } }
        icon("trash", item.kind == .circle ? "Remove" : "Move to Trash") { s.dropCaptured(item.number) }
      }.padding(.leading, 14).padding(.trailing, 8).frame(height: SpaceBox.foot)
    }.buttonStyle(.plain).frame(width: SpaceBox.large.width)
      .clipShape(RoundedRectangle(cornerRadius: 14)).onNight(14)
      .accessibilityElement(children: .contain).accessibilityLabel("Large view")
  }
  private func icon(_ symbol: String, _ name: String, _ run: @escaping () -> Void) -> some View {
    Button(action: run) {
      Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.white.opacity(0.75))
        .frame(width: 30, height: 30).contentShape(Rectangle())
    }.tip(name).accessibilityLabel(name)
  }
}

/// A small one with what it is and when it was made.
private struct CaptureTile: View {
  @ObservedObject var s: Studio
  let item: Captured, hover: (Bool) -> Void
  var body: some View {
    let on = s.picked.contains(item.number), size = SpaceBox.tile
    let filming = item.url == nil && item.video
    VStack(spacing: 6) {
      ZStack {
        RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.07))
        if item.url != nil {
          CapturePicture(item: item, large: false)
        } else if filming {
          Image(systemName: "video.fill").font(.system(size: 15)).foregroundStyle(cancelRed)
        } else {
          ProgressView().controlSize(.small).scaleEffect(0.8)
        }
      }
      .frame(width: size.width, height: size.height).clipShape(RoundedRectangle(cornerRadius: 8))
      .overlay(
        RoundedRectangle(cornerRadius: 8)
          .strokeBorder(filming ? cancelRed.opacity(0.7) : .white.opacity(0.16)))
      .overlay {
        if on {
          RoundedRectangle(cornerRadius: 10).stroke(paleFill, lineWidth: 1.75).padding(-2)
        }
      }
      .overlay(alignment: .topTrailing) {
        if on {
          Image(systemName: "checkmark").font(.system(size: 8.5, weight: .bold)).foregroundStyle(paleInk)
            .frame(width: 18, height: 18).background(paleFill, in: Circle()).padding(5)
        }
      }
      .overlay {
        if item.url != nil {
          CaptureGrip(s: s, files: { s.dragged(item.number) }) { s.pick(item.number) }
        }
      }
      .onHover(perform: hover)
      HStack(spacing: 4) {
        Text(filming ? "Recording" : item.name).foregroundStyle(.white.opacity(0.95))
        Spacer(minLength: 0)
        Text(Captured.clock(item.start)).foregroundStyle(.white.opacity(0.55)).monospacedDigit()
      }.font(.system(size: 11)).lineLimit(1).frame(width: size.width, height: 14)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(filming ? "Recording a video" : item.name) at \(Captured.clock(item.start))")
    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    .accessibilityAction { if item.url != nil { s.pick(item.number) } }
    .accessibilityAction(named: "Remove") { s.dropCaptured(item.number) }
  }
}

/// The picture, or the first moment of a video. The large one plays, without sound.
struct CapturePicture: View {
  let item: Captured, large: Bool
  /// The mark that says a picture is a video.
  private let mark: Bool
  @ViewState private var image: NSImage?
  private let snap: Snap?
  init(item: Captured, large: Bool, mark: Bool = true) {
    (self.item, self.large, self.mark) = (item, large, mark)
    snap = item.url.map { Snap(url: $0, kind: item.video ? .video : .picture, made: .distantPast) }
    _image = ViewState(initialValue: snap.flatMap(SnapPictures.ready))
  }
  var body: some View {
    ZStack {
      if let image = snap.flatMap(SnapPictures.ready) ?? image {
        Image(nsImage: image).resizable().interpolation(.high)
          .aspectRatio(contentMode: large ? .fit : .fill)
      }
      if item.video {
        if large, let url = item.url {
          SilentVideo(url: url)
        } else if mark {
          Image(systemName: "play.fill").font(.system(size: 12)).foregroundStyle(.white)
            .frame(width: 26, height: 26).background(.black.opacity(0.55), in: Circle())
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .task(id: item.url) { if let snap { image = await SnapPictures.load(snap) } }
    .accessibilityHidden(true)
  }
}
/// Without sound, because the microphone is listening.
private struct SilentVideo: NSViewRepresentable {
  let url: URL
  final class Screen: NSView {
    var loop: AVPlayerLooper?, player: AVQueuePlayer?
    override func makeBackingLayer() -> CALayer { AVPlayerLayer() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
  func makeNSView(context: Context) -> Screen {
    let view = Screen()
    view.wantsLayer = true
    let player = AVQueuePlayer()
    player.isMuted = true
    player.preventsDisplaySleepDuringVideoPlayback = false
    view.loop = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    view.player = player
    (view.layer as? AVPlayerLayer)?.player = player
    (view.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
    player.play()
    return view
  }
  func updateNSView(_ view: Screen, context: Context) {}
  static func dismantleNSView(_ view: Screen, coordinator: ()) {
    view.player?.pause()
    view.loop?.disableLooping()
  }
}

/// Takes the click and the drag. SwiftUI drags one file at a time, and this one takes several.
struct CaptureGrip: NSViewRepresentable {
  let s: Studio
  let files: () -> [URL]
  var transcript = ""
  var clicked: () -> Void = {}
  func makeNSView(context: Context) -> GripView { GripView() }
  func updateNSView(_ view: GripView, context: Context) {
    view.transcript = transcript
    (view.files, view.clicked) = (files, clicked)
    // The large one goes, so it is not in the way of where the files are going.
    view.began = { [weak s] in s?.largeCapture = nil }
  }
}
final class GripView: NSView, NSDraggingSource {
  var files: () -> [URL] = { [] }, began: () -> Void = {}, clicked: () -> Void = {}
  var transcript = ""
  private var from: NSPoint?
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) { from = event.locationInWindow }
  override func mouseUp(with event: NSEvent) {
    if from != nil { clicked() }
    from = nil
  }
  override func mouseDragged(with event: NSEvent) {
    guard let start = from,
      hypot(event.locationInWindow.x - start.x, event.locationInWindow.y - start.y) > 4
    else { return }
    from = nil
    let items = Self.items(files(), transcript: transcript, at: convert(event.locationInWindow, from: nil))
    guard !items.isEmpty else { return }
    began()
    beginDraggingSession(with: items, event: event, source: self).draggingFormation = .stack
  }
  /// One item for each file, in the order they were made.
  static func items(_ files: [URL], transcript: String = "", at point: NSPoint) -> [NSDraggingItem] {
    var items = files.enumerated().map { index, file in
      let item = NSDraggingItem(pasteboardWriter: file as NSURL)
      let picture = SnapPictures.now(file) ?? NSWorkspace.shared.icon(forFile: file.path)
      let size = picture.size, fit = min(96 / max(size.width, 1), 72 / max(size.height, 1))
      let step = CGFloat(index) * 5
      item.setDraggingFrame(
        NSRect(
          x: point.x - 30 + step, y: point.y - 20 - step, width: size.width * fit,
          height: size.height * fit), contents: picture)
      return item
    }
    if !transcript.isEmpty {
      // File-only drop targets ignore a plain string. Offer both forms on the same item.
      let writer = NSPasteboardItem()
      writer.setString(transcript, forType: .string)
      let folder = Files.fm.temporaryDirectory.appendingPathComponent("OpenCapture-" + UUID().uuidString)
      let url = folder.appendingPathComponent("Transcript.txt")
      do {
        try Files.dir(folder)
        try transcript.write(to: url, atomically: true, encoding: .utf8)
        writer.setString(url.absoluteString, forType: .fileURL)
        // Give the receiving app time to import its copy.
        DispatchQueue.main.asyncAfter(deadline: .now() + 600) { try? Files.fm.removeItem(at: folder) }
      } catch {
        try? Files.fm.removeItem(at: folder)
      }
      let words = NSDraggingItem(pasteboardWriter: writer)
      words.setDraggingFrame(NSRect(x: point.x, y: point.y, width: 28, height: 28),
                             contents: NSImage(systemSymbolName: "text.alignleft", accessibilityDescription: nil))
      items.insert(words, at: 0)
    }
    return items
  }
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation { .copy }
  func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
}
