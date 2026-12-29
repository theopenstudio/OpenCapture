import AVFoundation
import AppKit
import ImageIO
import SwiftUI

/// Copy, Path, Pin and Toss for one snap. Used by the widget, the camera shelf and the menu bar.
struct SnapActions: View {
  @ObservedObject var s: Studio
  @ObservedObject var store: SnapStore
  let snap: Snap
  var compact: Bool
  /// Off for a picture that is no snap of its own, so it cannot be pinned or tossed.
  var keeps: Bool
  /// Told what was copied, where no result card says so.
  var copied: (String) -> Void
  /// On the shelf there is Archive too, and both leave the list at once.
  var shelf: ShelfRemoval?
  init(
    s: Studio, snap: Snap, compact: Bool = false, keeps: Bool = true, shelf: ShelfRemoval? = nil,
    copied: @escaping (String) -> Void = { _ in }
  ) {
    self.s = s
    store = s.snaps
    self.snap = snap
    self.compact = compact
    self.keeps = keeps
    self.copied = copied
    self.shelf = shelf
  }
  private var pinned: Bool { store.snaps.first { $0.id == snap.id }?.pinned ?? snap.pinned }
  var body: some View {
    HStack(spacing: compact ? 3 : 5) {
      // The result card has Copy as its light button.
      if compact {
        action("Copy", "doc.on.doc", "Copy the snap") {
          if s.copySnap(snap) { copied("Copied") }
        }
      }
      action("Path", "link", "Copy where the file is") {
        if s.copyPath(snap) { copied("Path copied") }
      }
      // The shelf keeps the room, so Copy and Path never move under the pointer.
      if keeps || shelf != nil {
        Group {
          action(
            pinned ? "Unpin" : "Pin", pinned ? "pin.fill" : "pin",
            pinned ? "Unpin" : "Pin it, to find it fast", on: pinned
          ) { s.pinSnap(snap, !pinned) }
          if let shelf {
            action("Archive", "archivebox", ShelfRemoval.archiveHelp, shelf.archive)
          }
          action("Toss", "trash", "Move to the Trash") {
            if let shelf { shelf.trash() } else { s.tossSnap(snap) }
          }
        }.opacity(keeps ? 1 : 0).disabled(!keeps).accessibilityHidden(!keeps)
      }
    }.buttonStyle(.plain)
  }
  private func action(
    _ word: String, _ icon: String, _ help: String, on: Bool = false, _ run: @escaping () -> Void
  ) -> some View {
    Button(action: run) {
      CardIcon(symbol: icon, size: compact ? 26 : 28, on: on)
    }.tip(help).accessibilityLabel(word)
  }
}
/// A quiet square button.
struct CardIcon: View {
  let symbol: String
  var size: CGFloat = 28, on = false
  var body: some View {
    Image(systemName: symbol).font(.system(size: 11.5, weight: .medium))
      .foregroundStyle(.white.opacity(on ? 1 : 0.88)).frame(width: size, height: size)
      .background(.white.opacity(on ? 0.26 : 0.09), in: RoundedRectangle(cornerRadius: 8))
      .contentShape(Rectangle())
  }
}
extension View {
  /// Drags the snap's file into other apps.
  func dragsSnap(_ snap: Snap) -> some View {
    onDrag { NSItemProvider(contentsOf: snap.url) ?? NSItemProvider() }
  }
}

/// Pictures for the card, read off the main thread so a long video never stalls the widget.
@MainActor enum SnapPictures {
  private static let cache = NSCache<NSURL, NSImage>()
  static func ready(_ snap: Snap) -> NSImage? { cache.object(forKey: snap.url as NSURL) }
  static func keep(_ image: CGImage, for snap: Snap) {
    cache.setObject(NSImage(cgImage: image, size: .zero), forKey: snap.url as NSURL)
  }
  /// Read on the spot, for the few small pictures of a prompt.
  static func now(_ url: URL) -> NSImage? {
    let snap = Snap(
      url: url, kind: Snap.Kind(rawValue: url.pathExtension.lowercased()) ?? .picture, made: .distantPast)
    if let ready = ready(snap) { return ready }
    guard let image = SnapStore.read(snap) else { return nil }
    keep(image, for: snap)
    return ready(snap)
  }
  static func load(_ snap: Snap) async -> NSImage? {
    if let ready = ready(snap) { return ready }
    let url = snap.url, side = 1000
    var image: CGImage?
    switch snap.kind {
    case .picture:
      image = await Task.detached { () -> CGImage? in
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
      }.value
    case .video:
      let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
      maker.appliesPreferredTrackTransform = true
      maker.maximumSize = CGSize(width: side, height: side)
      image = try? await maker.image(at: .zero).image
    }
    if let image { keep(image, for: snap) }
    return ready(snap)
  }
}

/// The small card: an icon or a picture, a title, one grey line and one light button.
@MainActor enum SlimBox {
  nonisolated static let width: CGFloat = 368, height: CGFloat = 56
  /// With 3 points around the card.
  nonisolated static let panel = NSSize(width: width + 6, height: height + 6)
  static let picture = CGSize(width: 44, height: 30)
  /// What is said about a recording kept in Drafts: the microphone when nothing was heard, or its length.
  static func drafted(_ receipt: String, _ newest: Draft?, now: Date = Date()) -> (title: String, detail: String) {
    let parts = receipt.components(separatedBy: " · ")
    if parts.count > 1 { return (parts[0], parts.dropFirst().joined(separator: ", ")) }
    // An older draft that was tried again is not the newest one.
    guard let newest, abs(now.timeIntervalSince(newest.made)) < 30 else { return (receipt, "") }
    return (receipt, length(newest))
  }
  /// "2 min 14 s of speech"
  static func length(_ draft: Draft) -> String {
    let seconds = Int(draft.seconds.rounded())
    let time = seconds < 60 ? "\(seconds) s" : "\(seconds / 60) min \(seconds % 60) s"
    switch draft.kind {
    case .speech: return time + " of speech"
    case .magic: return time + " of Magic Capture"
    case .video: return time + " of video"
    }
  }
}
struct SlimIcon: View {
  var symbol = "", mode: CaptureMode?, color = Color.white
  var body: some View {
    Group {
      if let mode { ModeIcon(mode: mode, size: 16) } else {
        Image(systemName: symbol).font(.system(size: 13, weight: .medium))
      }
    }.foregroundStyle(color.opacity(0.92)).frame(width: 30, height: 30)
      .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 9)).accessibilityHidden(true)
  }
}
struct SlimWords: View {
  let title: String, detail: String
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
      if !detail.isEmpty {
        Text(detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
          .truncationMode(.tail)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
/// A slim card with nothing more to open: a tossed snap, or a recording kept in Drafts.
struct SlimCard<Icon: View>: View {
  let title: String, detail: String, button: String, help: String
  let run: () -> Void
  @ViewBuilder let icon: Icon
  var body: some View {
    HStack(spacing: 11) {
      HStack(spacing: 11) {
        icon
        SlimWords(title: title, detail: detail)
      }.accessibilityElement(children: .combine)
      Button(button, action: run).buttonStyle(.pale).tip(help)
    }.padding(.leading, 12).padding(.trailing, 10)
      .frame(width: SlimBox.width, height: SlimBox.height).onNight().padding(3)
  }
}

/// Sizes of the result card. The views use the same numbers, so the panel fits them exactly.
@MainActor enum ResultBox {
  nonisolated static let width = SlimBox.width, side: CGFloat = 12, gap: CGFloat = 9
  nonisolated static let inner = width - side * 2
  /// The foot is as high as the slim card, so its light button stays where it was.
  static let header: CGFloat = 40, foot = SlimBox.height
  /// Beside the words of a video is a button to copy them.
  static let spoken = inner - 34
  static let line: CGFloat = 18, pictures: CGFloat = 54, working: CGFloat = 22
  static func lines(_ text: String, width: CGFloat = inner, max most: Int) -> Int {
    let box = (text as NSString).boundingRect(
      with: NSSize(width: width - 4, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: 13)])
    return min(most, Swift.max(1, Int((box.height / 16).rounded())))
  }
  private static func real(_ snap: Snap) -> NSSize {
    SnapPictures.ready(snap)?.size ?? NSSize(width: 460, height: 288)
  }
  /// As wide as the card, and no higher than looks good above the Dock.
  static func picture(_ snap: Snap) -> NSSize {
    let real = real(snap)
    let height = (width * real.height / max(1, real.width)).rounded()
    return NSSize(width: width, height: min(206, max(96, height)))
  }
  /// The large picture, up to 460 by 320 in its own shape.
  static func large(_ snap: Snap) -> NSSize {
    let real = real(snap)
    let scale = min(460 / max(1, real.width), 320 / max(1, real.height), 2)
    return NSSize(
      width: (real.width * scale).rounded(), height: max(40, (real.height * scale).rounded()))
  }
  static func field(_ text: String) -> CGFloat {
    32 + CGFloat(lines(text, width: inner - 20, max: 4) - 1) * 16
  }
  static func words(_ s: Studio) -> String { s.shownPrompt?.words ?? s.previewText }
  /// The panel, with 3 points around the card.
  static func size(_ s: Studio) -> NSSize {
    guard s.showsFullResult else { return SlimBox.panel }
    var rows = [CGFloat](), across = width, height = header + foot
    if let snap = s.shownSnap {
      let picture = s.largeSnap ? large(snap) : picture(snap)
      across = max(width, picture.width)
      height += picture.height
      if let said = s.filmWords.text(snap.url) {
        rows.append(CGFloat(lines(said, width: spoken, max: 3)) * line)
      }
    } else if let prompt = s.shownPrompt {
      if !prompt.shots.isEmpty { rows.append(pictures) }
      if !prompt.words.isEmpty { rows.append(CGFloat(lines(prompt.words, max: 3)) * line) }
    } else {
      rows.append(CGFloat(lines(s.previewText, max: 4)) * line)
    }
    if s.working { rows.append(working) } else if s.adding { rows.append(field(s.addition)) }
    height += rows.reduce(0, +) + CGFloat(max(0, rows.count - 1)) * gap
    if s.shownSnap != nil, !rows.isEmpty { height += gap }
    return NSSize(width: across + 6, height: height + 6)
  }
}
extension Studio {
  /// The card is open: under the pointer, by hand, or because something is being typed or changed.
  var showsFullResult: Bool { showsResult && (fullResult || largeSnap || adding || working) }
  /// `byHand` is a press, as VoiceOver does it. There is no pointer to wait for then, so it stays longer.
  func openResult(byHand: Bool = false) {
    guard showsResult else { return }
    fullResult = true
    if byHand { return startCountdown(max(receiptSpan, 20)) }
    onHUD(true)
  }
  func foldResult() {
    guard fullResult || largeSnap else { return }
    fullResult = false
    largeSnap = false
    onHUD(true)
  }
}

/// What just finished: words, a pasted prompt or a snap. It starts slim, and opens upward to
/// everything that can be done with it when the pointer rests on it.
struct ResultCard: View {
  static let rest = 0.18, linger = 0.25, settle = 0.35
  @ObservedObject var s: Studio
  @ObservedObject var store: SnapStore
  @ObservedObject var names: CaptureNames
  @ObservedObject var filmWords: FilmWords
  @ViewState private var waiting: Task<Void, Never>?
  @ViewState private var inside = false
  /// The buttons appear where the name was. A click that was meant for the name must not press one.
  @ViewState private var settled = false
  init(s: Studio) {
    self.s = s
    store = s.snaps
    names = s.names
    filmWords = s.filmWords
  }
  var body: some View {
    let size = ResultBox.size(s), full = s.showsFullResult
    VStack(alignment: .leading, spacing: 0) {
      if full {
        header
        if let snap = s.shownSnap { SnapBody(s: s, snap: snap) }
        rows
      }
      HStack(spacing: 11) {
        if full {
          actions.allowsHitTesting(settled)
          Spacer(minLength: 0)
        } else {
          summary
        }
        light
      }.padding(.leading, ResultBox.side).padding(.trailing, 10).frame(height: ResultBox.foot)
    }.frame(width: size.width - 6, height: size.height - 6, alignment: .bottom)
      .overlay(alignment: .bottomLeading) { countdown(size.width - 6) }
      .clipShape(RoundedRectangle(cornerRadius: 16)).onNight()
      .pointerWatched(moved)
      .padding(3)
      .onDisappear { waiting?.cancel() }
      .task(id: full) {
        settled = false
        guard full else { return }
        try? await Task.sleep(nanoseconds: UInt64(Self.settle * 1e9))
        if !Task.isCancelled { settled = true }
      }
  }
  private func moved(_ inside: Bool) {
    self.inside = inside
    waiting?.cancel()
    waiting = Task {
      try? await Task.sleep(nanoseconds: UInt64((inside ? Self.rest : Self.linger) * 1e9))
      // A click or a drag that has started keeps the card as it is.
      while !Task.isCancelled, NSEvent.pressedMouseButtons != 0 {
        try? await Task.sleep(nanoseconds: 80_000_000)
      }
      guard !Task.isCancelled else { return }
      if inside { s.openResult() } else { s.foldResult() }
    }
  }
  private var mode: CaptureMode {
    s.shownSnap != nil ? .snap : s.shownPrompt != nil ? .magic : .speech
  }
  private var detail: String {
    if let snap = s.shownSnap {
      if !s.showsFullResult, let said = filmWords.text(snap.url) { return said }
      return names.addedName(.snap(snap)) ?? snap.name
    }
    return ResultBox.words(s).split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  // MARK: Slim

  /// A press opens the card too, for those without a pointer.
  private var summary: some View {
    Button {
      s.openResult(byHand: !inside)
    } label: {
      HStack(spacing: 11) {
        if let snap = s.shownSnap {
          SnapThumb(snap: snap, size: SlimBox.picture).id(snap.id)
        } else if let shot = s.shownPrompt?.shots.first {
          Image(nsImage: shot.thumbnail).resizable().aspectRatio(contentMode: .fill)
            .frame(width: SlimBox.picture.width, height: SlimBox.picture.height)
            .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
          SlimIcon(mode: mode)
        }
        SlimWords(title: s.receipt, detail: detail)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel("\(s.receipt). \(detail)")
      .accessibilityHint("Shows everything you can do with it")
  }
  @ViewBuilder private var light: some View {
    if let snap = s.shownSnap {
      Button("Copy") { s.copySnap(snap) }.buttonStyle(.pale).tip("Copy the snap")
    } else if s.shownPrompt != nil {
      Button("Bring back") { s.bringBack() }.buttonStyle(.pale).tip("Open this prompt again")
    } else {
      Button("Copy") { s.copyPreview() }.buttonStyle(.pale).tip("Copy the words")
    }
  }

  // MARK: Full

  private var header: some View {
    HStack(spacing: 9) {
      Text(s.receipt).font(.system(size: 13, weight: .semibold)).lineLimit(1).layoutPriority(1)
      if s.shownSnap != nil {
        Text(detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
          .truncationMode(.middle)
      }
      Spacer(minLength: 4)
      Button {
        s.dismissReceipt()
      } label: {
        Image(systemName: "xmark").font(.system(size: 11, weight: .medium))
          .frame(width: 24, height: 24).contentShape(Rectangle())
      }.buttonStyle(.plain).tip("Close").accessibilityLabel("Close")
    }.padding(.leading, ResultBox.side).padding(.trailing, 8).frame(height: ResultBox.header)
  }
  @ViewBuilder private var rows: some View {
    VStack(alignment: .leading, spacing: ResultBox.gap) {
      if let prompt = s.shownPrompt {
        if !prompt.shots.isEmpty { shots(prompt.shots) }
        if !prompt.words.isEmpty {
          Text(prompt.words).font(.system(size: 13)).lineSpacing(2)
            .lineLimit(3).truncationMode(.tail)
            .frame(
              width: ResultBox.inner,
              height: CGFloat(ResultBox.lines(prompt.words, max: 3)) * ResultBox.line,
              alignment: .topLeading)
        }
      } else if let snap = s.shownSnap {
        if let said = filmWords.text(snap.url) { spoken(said, snap) }
      } else {
        ScrollView {
          Text(s.previewText).font(.system(size: 13)).lineSpacing(2).frame(
            maxWidth: .infinity, alignment: .leading)
        }.frame(height: CGFloat(ResultBox.lines(s.previewText, max: 4)) * ResultBox.line)
      }
      if s.working {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small).scaleEffect(0.8).frame(width: 16, height: 16)
          Text("Working on it").font(.system(size: 12, weight: .medium))
        }.frame(height: ResultBox.working).accessibilityElement(children: .combine)
      } else if s.adding {
        PromptField(s: s)
      }
    }.padding(.horizontal, ResultBox.side)
      .padding(.top, s.shownSnap.map { s.adding || s.working || filmWords.text($0.url) != nil } == true ? ResultBox.gap : 0)
  }
  /// What was said in the video.
  private func spoken(_ said: String, _ snap: Snap) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Text(said).font(.system(size: 13)).lineSpacing(2).lineLimit(3).truncationMode(.tail)
        .frame(
          width: ResultBox.spoken,
          height: CGFloat(ResultBox.lines(said, width: ResultBox.spoken, max: 3)) * ResultBox.line,
          alignment: .topLeading)
      Button {
        s.copyWords(snap)
      } label: {
        Image(systemName: "text.quote").font(.system(size: 11.5, weight: .medium)).frame(width: 26, height: 20)
          .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
      }.buttonStyle(.plain).tip("Copy what you said").accessibilityLabel("Copy what you said")
    }
  }
  private var actions: some View {
    HStack(spacing: 5) {
      // A pasted prompt is brought back to change it.
      if s.shownPrompt == nil {
        Button {
          if s.adding { s.closeWords() } else { s.addWords() }
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "wand.and.stars").symbolRenderingMode(.monochrome)
              .font(.system(size: 11.5, weight: .medium))
            Text("Add a prompt").font(.system(size: 12, weight: .medium))
          }.padding(.horizontal, 10).frame(height: 28)
            .background(.white.opacity(s.adding ? 0.2 : 0.09), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Add a prompt").disabled(s.working)
          .tip(s.shownSnap != nil ? "Say what should happen with it" : "Say what should change")
      }
      if let snap = s.shownSnap { SnapActions(s: s, snap: snap) }
    }
  }
  private func shots(_ shots: [Shot]) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(shots) { shot in
          Image(nsImage: shot.thumbnail).resizable().aspectRatio(contentMode: .fill)
            .frame(width: 84, height: ResultBox.pictures)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.2)))
            .overlay {
              if shot.isVideo {
                Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(.white)
                  .frame(width: 22, height: 22).background(.black.opacity(0.55), in: Circle())
              }
            }.accessibilityLabel(shot.label)
        }
      }
    }.frame(height: ResultBox.pictures)
  }
  /// How long it stays, along the foot of the card.
  private func countdown(_ width: CGFloat) -> some View {
    Rectangle().fill(.white.opacity(0.28)).frame(width: width * s.previewFraction, height: 2)
      .allowsHitTesting(false).accessibilityHidden(true)
  }
}

/// The snap itself, across the card. It grows to its own shape while the pointer rests on it.
private struct SnapBody: View {
  @ObservedObject var s: Studio
  let snap: Snap
  @ViewState private var image: NSImage?
  @ViewState private var waiting: Task<Void, Never>?
  var body: some View {
    let size = s.largeSnap ? ResultBox.large(snap) : ResultBox.picture(snap)
    ZStack {
      Color.white.opacity(0.06)
      if let image = SnapPictures.ready(snap) ?? image {
        Image(nsImage: image).resizable()
          .aspectRatio(contentMode: s.largeSnap ? .fit : .fill)
          .frame(width: size.width, height: size.height)
      }
    }.frame(maxWidth: .infinity).frame(height: size.height).clipped()
      .overlay(alignment: .bottomLeading) {
        if snap.kind == .video {
          Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(paleInk)
            .frame(width: 24, height: 17).background(paleFill, in: Capsule()).padding(8)
        }
      }.contentShape(Rectangle()).dragsSnap(snap)
      .pointerWatched(rest)
      .accessibilityElement()
      .accessibilityLabel(snap.kind == .video ? "Video snap" : "Picture snap")
      .tip("Drag it into another app")
      .task(id: snap.id) {
        image = await SnapPictures.load(snap)
        // Its shape is known now.
        if s.showsFullResult { s.onHUD(true) }
      }.onDisappear { waiting?.cancel() }
  }
  private func rest(_ inside: Bool) {
    waiting?.cancel()
    guard inside, !s.largeSnap else { return }
    waiting = Task {
      try? await Task.sleep(nanoseconds: 350_000_000)
      if !Task.isCancelled, NSEvent.pressedMouseButtons == 0, s.shownSnap?.id == snap.id {
        s.largeSnap = true
      }
    }
  }
}

/// Words to add to what is on show.
private struct PromptField: View {
  @ObservedObject var s: Studio
  @FocusState private var focused: Bool
  var body: some View {
    let prompt = s.shownSnap != nil ? "What should happen with this?" : "What should I change?"
    TextField(
      "", text: $s.addition,
      prompt: Text(prompt).foregroundColor(.white.opacity(0.55)), axis: .vertical
    ).textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...4).focused($focused)
      .onSubmit { s.submitWords() }
      .onExitCommand { s.closeWords() }
      .padding(.horizontal, 10)
      .frame(width: ResultBox.inner, height: ResultBox.field(s.addition))
      .background(night, in: RoundedRectangle(cornerRadius: 9))
      .overlay(
        RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(focused ? 0.45 : 0.18))
          .allowsHitTesting(false))
      .accessibilityLabel(prompt).tip("Return to use it, Esc to close")
      .onAppear { DispatchQueue.main.async { focused = true } }
  }
}
