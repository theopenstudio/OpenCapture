import AVFoundation
import DictationCore
import SwiftUI

/// Plays one draft at a time, sound or video.
@MainActor final class DraftPlayer: ObservableObject {
  @Published private(set) var playing: UUID?
  @Published private(set) var fraction = 0.0
  let player = AVPlayer()
  private var ticks: Any?, ended: NSObjectProtocol?
  func toggle(_ draft: Draft, _ url: URL) { toggle(draft.id, draft.seconds, url) }
  func toggle(_ id: UUID, _ length: Double, _ url: URL) {
    guard playing != id else { return stop() }
    stop()
    let item = AVPlayerItem(url: url)
    player.replaceCurrentItem(with: item)
    playing = id
    let seconds = max(0.1, length)
    ticks = player.addPeriodicTimeObserver(
      forInterval: CMTime(value: 1, timescale: 15), queue: .main
    ) { [weak self] time in
      MainActor.assumeIsolated { self?.fraction = min(1, time.seconds / seconds) }
    }
    ended = NotificationCenter.default.addObserver(
      forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } }
    player.play()
  }
  func stop() {
    if let ticks { player.removeTimeObserver(ticks) }
    if let ended { NotificationCenter.default.removeObserver(ended) }
    (ticks, ended) = (nil, nil)
    player.pause()
    player.replaceCurrentItem(with: nil)
    if playing != nil { playing = nil }
    fraction = 0
  }
}
private struct VideoPeek: NSViewRepresentable {
  let player: AVPlayer
  func makeNSView(context: Context) -> NSView {
    let view = NSView(), layer = AVPlayerLayer(player: player)
    layer.videoGravity = .resizeAspect
    view.layer = layer
    view.wantsLayer = true
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {}
}

/// The drafts, for the tray and for the window. Colors come from where it is shown.
struct DraftList: View {
  @ObservedObject var s: Studio
  @ObservedObject var store: DraftStore
  let accent: Color, onAccent: Color
  /// Runs before something appears in the widget, so the tray can get out of the way.
  let leave: @MainActor (@escaping @MainActor () -> Void) -> Void
  @StateObject private var player = DraftPlayer()
  init(
    s: Studio, accent: Color, onAccent: Color,
    leave: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void = { $0() }
  ) {
    (self.s, store, self.accent, self.onAccent, self.leave) = (s, s.drafts, accent, onAccent, leave)
  }
  var body: some View {
    LazyVStack(alignment: .leading, spacing: 8) {
      ForEach(store.drafts) { draft in
        DraftCard(
          s: s, draft: draft, store: store, player: player, accent: accent, onAccent: onAccent,
          leave: leave)
      }
      Text(store.drafts.isEmpty
        ? "No drafts. A recording you cancel or lose waits here."
        : "Drafts stay on this Mac and are deleted after 7 days.")
        .font(.system(size: 11.5)).opacity(0.7).padding(.vertical, 4)
    }
    .onDisappear { player.stop() }
    // It should not be heard by the microphone.
    .onChange(of: s.phase) { player.stop() }
  }
}

private struct DraftCard: View {
  @ObservedObject var s: Studio
  let draft: Draft, store: DraftStore
  @ObservedObject var player: DraftPlayer
  let accent: Color, onAccent: Color
  let leave: @MainActor (@escaping @MainActor () -> Void) -> Void
  @ViewState private var sure = false
  /// The store keeps both, so drawing again does not read the files again.
  private var levels: [Double] { store.levels(draft) }
  private var image: NSImage? { store.thumbnail(draft) }
  init(
    s: Studio, draft: Draft, store: DraftStore, player: DraftPlayer, accent: Color,
    onAccent: Color, leave: @escaping @MainActor (@escaping @MainActor () -> Void) -> Void
  ) {
    (self.s, self.draft, self.store, self.player) = (s, draft, store, player)
    (self.accent, self.onAccent, self.leave) = (accent, onAccent, leave)
  }
  private var on: Bool { player.playing == draft.id }
  private var length: String {
    String(format: "%d:%02d", Int(draft.seconds) / 60, Int(draft.seconds) % 60)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Text(Self.name(draft)).font(.system(size: 12.5, weight: .semibold))
        Spacer(minLength: 6)
        Text(Self.when(draft.made)).font(.system(size: 11.5)).opacity(0.7).lineLimit(1)
      }
      if draft.kind == .video {
        ZStack {
          if on {
            VideoPeek(player: player.player)
          } else if let image {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
          }
        }.frame(maxWidth: .infinity).frame(height: 150)
          .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 7))
          .clipShape(RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true)
        HStack(spacing: 8) {
          play
          Text(length).font(.system(size: 11.5, design: .monospaced)).opacity(0.8)
        }
      } else {
        HStack(spacing: 8) {
          play
          sound
          Text(length).font(.system(size: 11.5, design: .monospaced)).opacity(0.8)
        }
        if draft.kind == .magic, let image {
          HStack(spacing: 8) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
              .frame(width: 84, height: 52).clipShape(RoundedRectangle(cornerRadius: 6))
            Text(draft.pictures.count == 1 ? "1 circled picture" : "\(draft.pictures.count) circled pictures")
              .font(.system(size: 11.5)).opacity(0.8)
          }.accessibilityElement(children: .combine)
        }
      }
      HStack(spacing: 12) {
        Button {
          player.stop()
          leave { s.salvage(draft) }
        } label: {
          Text(Self.command(draft.kind)).font(.system(size: 12, weight: .semibold))
            .foregroundStyle(onAccent).padding(.horizontal, 10).frame(height: 24)
            .background(accent, in: RoundedRectangle(cornerRadius: 7))
        }.disabled(!s.canSalvage).opacity(s.canSalvage ? 1 : 0.5).tip(Self.help(draft.kind))
        Spacer(minLength: 0)
        // Asks in place, because the tray cannot show an alert.
        if sure {
          Text("Delete for good?").font(.system(size: 12)).opacity(0.8)
          Button("Keep") { sure = false }.font(.system(size: 12, weight: .semibold))
            .foregroundStyle(accent)
        }
        Button("Delete") {
          guard sure else { return sure = true }
          if on { player.stop() }
          store.delete(draft)
        }.font(.system(size: 12, weight: .semibold)).foregroundStyle(sure ? .red : accent)
          .tip(sure ? "It cannot be brought back" : "Delete this draft")
      }.frame(height: 26)
    }
    .buttonStyle(.plain).padding(10).frame(maxWidth: .infinity, alignment: .leading)
    .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
    .accessibilityElement(children: .contain).accessibilityLabel("\(Self.name(draft)), \(length)")
  }
  private var play: some View {
    Button {
      player.toggle(draft, store.file(draft))
    } label: {
      Image(systemName: on ? "stop.fill" : "play.fill").font(.system(size: 11, weight: .bold))
        .foregroundStyle(accent).frame(width: 28, height: 28)
        .background(accent.opacity(0.16), in: Circle()).contentShape(Circle())
    }.disabled(s.phase != .idle).tip(on ? "Stop" : "Play it")
      .accessibilityLabel(on ? "Stop" : "Play")
  }
  private var sound: some View {
    HStack(spacing: 2) {
      ForEach(Array(levels.enumerated()), id: \.offset) { index, level in
        Capsule().fill(
          accent.opacity(on && Double(index) / Double(DraftStore.bars) <= player.fraction ? 1 : 0.45)
        ).frame(maxWidth: 4).frame(height: 3 + level * 23)
      }
    }.frame(maxWidth: 260).frame(height: 28).accessibilityHidden(true)
  }
  static func name(_ draft: Draft) -> String {
    let what = draft.kind == .speech ? "Speech" : draft.kind == .magic ? "Magic Capture" : "Video"
    switch draft.reason {
    case .cancelled: return what + ", cancelled"
    case .noWords: return what + ", no words heard"
    case .interrupted: return what + ", microphone lost"
    case .failed: return what + ", could not be transcribed"
    case .leftOpen: return what + ", cut off when OpenSpeech closed"
    }
  }
  static func when(_ date: Date) -> String {
    let day = SnapList.day(date)
    return day == "Today" ? SnapList.caption(date) : day + ", " + date.formatted(date: .omitted, time: .shortened)
  }
  static func command(_ kind: Draft.Kind) -> String {
    switch kind {
    case .speech: return "Turn into words"
    case .magic: return "Turn into a prompt"
    case .video: return "Save the video"
    }
  }
  static func help(_ kind: Draft.Kind) -> String {
    switch kind {
    case .speech: return "Transcribe it, copy the words and add them to History"
    case .magic: return "Transcribe it and hold it with its pictures, ready to paste"
    case .video: return "Move it to your snaps"
    }
  }
}

struct DraftsPage: View {
  @ObservedObject var s: Studio
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        Text("Recordings you cancelled or lost. Play one to see what it was, then save it or delete it.")
          .fixedSize(horizontal: false, vertical: true)
        DraftList(s: s, accent: fern, onAccent: .white)
      }.padding(24).frame(maxWidth: 560, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

/// The question after Escape or the red cross. It fills up while it waits.
struct SavePill: View {
  @ObservedObject var s: Studio
  private static func width(_ text: String, _ weight: NSFont.Weight) -> CGFloat {
    (text as NSString).size(
      withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: weight)]).width.rounded(.up)
  }
  /// Each part has a set width, so the panel can be sized before it is drawn.
  static func width(_ s: Studio) -> CGFloat {
    14 + width("Save this?", .medium) + 10 + width(s.keepTitle, .semibold) + 20 + 4
      + width("Save draft", .semibold) + 18 + width("Discard", .semibold) + 18 + 5
  }
  var body: some View {
    HStack(spacing: 0) {
      Text("Save this?").font(.system(size: 12, weight: .medium))
        .frame(width: Self.width("Save this?", .medium)).padding(.trailing, 10)
      Button {
        s.keep()
      } label: {
        Text(s.keepTitle).foregroundStyle(night)
          .frame(width: Self.width(s.keepTitle, .semibold) + 20, height: 24)
          .background(jade, in: Capsule()).contentShape(Capsule())
      }.padding(.trailing, 4).tip(keepHelp)
      Button {
        s.saveDraft()
      } label: {
        Text("Save draft").foregroundStyle(jade)
          .frame(width: Self.width("Save draft", .semibold) + 18, height: 28)
          .contentShape(Rectangle())
      }.tip("Stop and keep it in Drafts. This happens by itself when the bar is full.")
      Button {
        s.discard()
      } label: {
        Text("Discard").foregroundStyle(cancelRed)
          .frame(width: Self.width("Discard", .semibold) + 18, height: 28)
          .contentShape(Rectangle())
      }.tip(s.snapAsks ? "Move the video to the Trash" : "Delete it now")
    }.font(.system(size: 12, weight: .semibold)).buttonStyle(.plain).lineLimit(1).fixedSize()
      .padding(.leading, 14).padding(.trailing, 5).frame(height: 36)
      .background {
        ZStack(alignment: .leading) {
          night
          GeometryReader { box in
            jade.opacity(0.2).frame(width: box.size.width * s.cancelFraction)
              .animation(.linear(duration: 0.1), value: s.cancelFraction)
          }
        }.clipShape(Capsule()).accessibilityHidden(true)
      }
      .overlay(Capsule().stroke(.white.opacity(0.18), lineWidth: 0.8).allowsHitTesting(false))
      .padding(.bottom, 3)
  }
  private var keepHelp: String {
    s.snapAsks
      ? "Go on with the video"
      : s.needsRetry ? "Transcribe it once more"
        : s.captureEnded ? "Transcribe what was recorded" : "Take the cancel back and go on"
  }
}
