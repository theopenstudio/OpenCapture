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
  /// Told what was copied, where no result card says so.
  var copied: (String) -> Void
  init(
    s: Studio, snap: Snap, compact: Bool = false, copied: @escaping (String) -> Void = { _ in }
  ) {
    self.s = s
    store = s.snaps
    self.snap = snap
    self.compact = compact
    self.copied = copied
  }
  private var pinned: Bool { store.snaps.first { $0.id == snap.id }?.pinned ?? snap.pinned }
  var body: some View {
    HStack(spacing: 3) {
      action("Copy", "doc.on.doc", "Copy the snap") {
        if s.copySnap(snap) { copied("Copied") }
      }
      action("Path", "link", "Copy where the file is") {
        if s.copyPath(snap) { copied("Path copied") }
      }
      action(
        pinned ? "Pinned" : "Pin", pinned ? "pin.fill" : "pin",
        pinned ? "Unpin" : "Pin it, to find it fast", on: pinned
      ) { s.pinSnap(snap, !pinned) }
      action("Toss", "trash", "Move to the Trash", color: cancelRed) { s.tossSnap(snap) }
    }.buttonStyle(.plain)
  }
  private func action(
    _ word: String, _ icon: String, _ help: String, on: Bool = false, color: Color = .white,
    _ run: @escaping () -> Void
  ) -> some View {
    Button(action: run) {
      HStack(spacing: 5) {
        Image(systemName: icon).font(.system(size: 11, weight: .semibold))
        if !compact { Text(word).font(.system(size: 11.5, weight: .semibold)).lineLimit(1) }
      }.foregroundStyle(on ? night : color)
        .frame(maxWidth: compact ? nil : .infinity)
        .frame(width: compact ? 26 : nil, height: compact ? 26 : 30)
        .background(on ? jade : .white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }.tip(help).accessibilityLabel(word == "Pinned" ? "Unpin" : word)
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

/// Sizes of the result card. The views use the same numbers, so the panel fits them exactly.
@MainActor enum ResultBox {
  nonisolated static let width: CGFloat = 326, inner: CGFloat = 304, gap: CGFloat = 9
  static let header: CGFloat = 24, line: CGFloat = 18, pictures: CGFloat = 54
  static let thumbnail = NSSize(width: 118, height: 74)
  static let actions: CGFloat = 30, working: CGFloat = 22
  static func lines(_ text: String, width: CGFloat = inner, max most: Int) -> Int {
    let box = (text as NSString).boundingRect(
      with: NSSize(width: width - 4, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: 13)])
    return min(most, Swift.max(1, Int((box.height / 16).rounded())))
  }
  /// The large picture, up to 460 by 320 in its own shape.
  static func large(_ snap: Snap) -> NSSize {
    let real = SnapPictures.ready(snap)?.size ?? NSSize(width: 460, height: 288)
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
    var rows = [header]
    var across = width
    if let snap = s.shownSnap {
      if s.largeSnap {
        let picture = large(snap)
        across = max(width, picture.width + width - inner)
        rows.append(picture.height)
      } else {
        rows.append(thumbnail.height)
      }
      rows.append(actions)
    } else if let prompt = s.shownPrompt {
      if !prompt.shots.isEmpty { rows.append(pictures) }
      if !prompt.words.isEmpty { rows.append(CGFloat(lines(prompt.words, max: 3)) * line) }
    } else {
      rows.append(CGFloat(lines(s.previewText, max: 4)) * line)
    }
    if s.working { rows.append(working) } else if s.adding { rows.append(field(s.addition)) }
    rows.append(2)
    let height = rows.reduce(0, +) + CGFloat(rows.count - 1) * gap + 22
    return NSSize(width: across + 6, height: height + 6)
  }
}

/// What just finished: words, a pasted prompt or a snap, and what can be done with it.
struct ResultCard: View {
  @ObservedObject var s: Studio
  @ObservedObject var store: SnapStore
  init(s: Studio) {
    self.s = s
    store = s.snaps
  }
  var body: some View {
    let size = ResultBox.size(s)
    VStack(alignment: .leading, spacing: ResultBox.gap) {
      header
      if let snap = s.shownSnap {
        SnapBody(s: s, snap: snap)
        SnapActions(s: s, snap: snap)
      } else if let prompt = s.shownPrompt {
        if !prompt.shots.isEmpty { shots(prompt.shots) }
        if !prompt.words.isEmpty {
          Text(prompt.words).font(.system(size: 13)).lineSpacing(2)
            .lineLimit(3).truncationMode(.tail)
            .frame(
              width: ResultBox.inner,
              height: CGFloat(ResultBox.lines(prompt.words, max: 3)) * ResultBox.line,
              alignment: .topLeading)
        }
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
      countdown
    }.padding(11).frame(width: size.width - 6, height: size.height - 6, alignment: .top)
      .background(night, in: RoundedRectangle(cornerRadius: 16))
      .overlay(
        RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.17)).allowsHitTesting(false))
      .pointerWatched { inside in if !inside { s.largeSnap = false } }
      .padding(3)
  }
  private var mode: CaptureMode {
    s.shownSnap != nil ? .snap : s.shownPrompt != nil ? .magic : .speech
  }
  private var header: some View {
    HStack(spacing: 8) {
      ModeIcon(mode: mode, size: 17).foregroundStyle(jade)
      Text(s.receipt).font(.system(size: 12, weight: .semibold)).lineLimit(1)
      Spacer(minLength: 4)
      if s.shownPrompt != nil {
        Button("Bring back") { s.bringBack() }.font(.system(size: 12, weight: .semibold))
          .foregroundStyle(jade).frame(height: 24).tip("Open this prompt again")
      } else {
        Button {
          if s.adding { s.closeWords() } else { s.addWords() }
        } label: {
          Image(systemName: "wand.and.stars").font(.system(size: 13, weight: .semibold))
            .frame(width: 24, height: 24).contentShape(Rectangle())
        }.foregroundStyle(jade).tip("Add a prompt").accessibilityLabel("Add a prompt")
          .disabled(s.working)
      }
      // A snap has its own Copy below.
      if s.shownSnap == nil && s.shownPrompt == nil {
        Button("Copy") { s.copyPreview() }.font(.system(size: 12, weight: .semibold))
          .foregroundStyle(jade).frame(height: 24).tip("Copy the words")
      }
      Button {
        s.dismissReceipt()
      } label: {
        Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
          .frame(width: 24, height: 24).contentShape(Rectangle())
      }.tip("Close").accessibilityLabel("Close")
    }.buttonStyle(.plain).frame(height: ResultBox.header)
  }
  private func shots(_ shots: [Shot]) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(shots) { shot in
          Image(nsImage: shot.thumbnail).resizable().aspectRatio(contentMode: .fill)
            .frame(width: 84, height: ResultBox.pictures)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.25)))
            .accessibilityLabel("Picture \(shot.number)")
        }
      }
    }.frame(height: ResultBox.pictures)
  }
  private var countdown: some View {
    GeometryReader { box in
      ZStack(alignment: .leading) {
        Capsule().fill(.white.opacity(0.12))
        Capsule().fill(jade.opacity(0.75)).frame(width: box.size.width * s.previewFraction)
      }
    }.frame(height: 2).accessibilityHidden(true)
  }
}

/// The snap itself: small with its name, or large while the pointer is on it.
private struct SnapBody: View {
  @ObservedObject var s: Studio
  let snap: Snap
  @ViewState private var image: NSImage?
  @ViewState private var waiting: Task<Void, Never>?
  var body: some View {
    Group {
      if s.largeSnap {
        let size = ResultBox.large(snap)
        picture(size, radius: 10).frame(maxWidth: .infinity)
      } else {
        HStack(alignment: .top, spacing: 11) {
          picture(ResultBox.thumbnail, radius: 7)
            .pointerWatched { inside in rest(inside) }
          VStack(alignment: .leading, spacing: 4) {
            Text(snap.url.lastPathComponent).font(.system(size: 12, weight: .semibold))
              .lineLimit(2).truncationMode(.middle)
            Text("Drag it anywhere.").font(.system(size: 11.5))
              .foregroundStyle(.white.opacity(0.66))
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: ResultBox.thumbnail.height)
      }
    }.task(id: snap.id) {
      image = await SnapPictures.load(snap)
      if s.largeSnap { s.onHUD(true) }
    }.onDisappear { waiting?.cancel() }
  }
  private func rest(_ inside: Bool) {
    waiting?.cancel()
    guard inside else { return }
    waiting = Task {
      try? await Task.sleep(nanoseconds: 150_000_000)
      if !Task.isCancelled, s.shownSnap?.id == snap.id { s.largeSnap = true }
    }
  }
  private func picture(_ size: NSSize, radius: CGFloat) -> some View {
    ZStack {
      Color.white.opacity(0.08)
      if let image = SnapPictures.ready(snap) ?? image {
        Image(nsImage: image).resizable()
          .aspectRatio(contentMode: s.largeSnap ? .fit : .fill)
          .frame(width: size.width, height: size.height)
      }
    }.frame(width: size.width, height: size.height)
      .clipShape(RoundedRectangle(cornerRadius: radius))
      .overlay(RoundedRectangle(cornerRadius: radius).stroke(.white.opacity(0.25)))
      .overlay(alignment: .bottomLeading) {
        if snap.kind == .video {
          Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(night)
            .frame(width: 22, height: 16).background(jade, in: Capsule()).padding(5)
        }
      }.contentShape(Rectangle()).dragsSnap(snap)
      .accessibilityElement()
      .accessibilityLabel(snap.kind == .video ? "Video snap" : "Picture snap")
      .tip("Drag it into another app")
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
      prompt: Text(prompt).foregroundColor(.white.opacity(0.6)), axis: .vertical
    ).textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...4).focused($focused)
      .onSubmit { s.submitWords() }
      .onExitCommand { s.closeWords() }
      .padding(.horizontal, 10)
      .frame(width: ResultBox.inner, height: ResultBox.field(s.addition))
      .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
      .overlay(
        RoundedRectangle(cornerRadius: 9).stroke(focused ? jade : .white.opacity(0.18))
          .allowsHitTesting(false))
      .accessibilityLabel(prompt).tip("Return to use it, Esc to close")
      .onAppear { DispatchQueue.main.async { focused = true } }
  }
}
