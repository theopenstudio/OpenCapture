import AVFoundation
import AppKit
import Combine
import SwiftUI
import DictationCore

/// What the shelf needs of a player. Tests answer with one that makes no sound.
@MainActor protocol ShelfClip: AnyObject {
  var isMuted: Bool { get set }
  /// What to draw, when there is something to draw.
  var picture: AVPlayer? { get }
  func play()
  func pause()
}
extension AVPlayer: ShelfClip {
  var picture: AVPlayer? { self }
}

/// Plays the one video the pointer rests on. A player is made when it starts and let go when it
/// stops, so it always starts at the beginning.
@MainActor final class ShelfPlayer: ObservableObject {
  static let mutedKey = "shelfVideoMuted"
  /// The place on the shelf that plays. A video can be on it twice: small and large.
  @Published private(set) var playing: String?
  /// What the person chose. It is remembered.
  @Published private(set) var muted: Bool
  private(set) var clip: ShelfClip?
  /// How long the pointer rests before a video plays.
  var delay = 0.25
  var make: (URL) -> ShelfClip = { AVPlayer(url: $0) }
  /// With Reduce Motion nothing starts by itself.
  var still: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
  private unowned let s: Studio
  private var waiting: (spot: String, work: DispatchWorkItem)?
  private var watching: AnyCancellable?
  init(_ s: Studio) {
    self.s = s
    muted = s.defaults.bool(forKey: Self.mutedKey)
    // Published values arrive before they are set, so these are the new ones.
    watching = s.$phase.combineLatest(s.$snapState)
      .map { Self.hears($0, $1) }
      .removeDuplicates().dropFirst().filter { $0 }
      .sink { [weak self] _ in self?.stop() }
  }
  private static func hears(_ phase: Phase, _ snap: SnapState) -> Bool {
    phase == .recording || phase == .paused || snap == .taking || snap == .filming
  }
  /// The microphone would hear a video.
  var hears: Bool { Self.hears(s.phase, s.snapState) }
  var silent: Bool { muted || hears }
  /// The pointer came to rest on it.
  func rest(_ snap: Snap, at spot: String) {
    guard snap.kind == .video, playing != spot, !still() else { return }
    waiting?.work.cancel()
    let work = DispatchWorkItem { [weak self] in self?.play(snap, at: spot) }
    waiting = (spot, work)
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }
  func leave(_ spot: String) {
    if waiting?.spot == spot {
      waiting?.work.cancel()
      waiting = nil
    }
    if playing == spot { stop() }
  }
  func play(_ snap: Snap, at spot: String) {
    stop()
    let clip = make(snap.url)
    clip.isMuted = silent
    self.clip = clip
    playing = spot
    clip.play()
  }
  func stop() {
    waiting?.work.cancel()
    waiting = nil
    clip?.pause()
    clip = nil
    if playing != nil { playing = nil }
  }
  func toggleMute() {
    muted.toggle()
    s.defaults.set(muted, forKey: Self.mutedKey)
    clip?.isMuted = silent
  }
}

/// The moving picture alone. Clicks and drags pass through to the thumbnail under it.
struct ClipView: NSViewRepresentable {
  let player: AVPlayer
  final class Surface: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
  func makeNSView(context: Context) -> Surface {
    let view = Surface()
    let layer = AVPlayerLayer(player: player)
    layer.videoGravity = .resizeAspect
    layer.backgroundColor = NSColor.black.cgColor
    view.layer = layer
    view.wantsLayer = true
    return view
  }
  func updateNSView(_ view: Surface, context: Context) {
    (view.layer as? AVPlayerLayer)?.player = player
  }
  static func dismantleNSView(_ view: Surface, coordinator: ()) {
    (view.layer as? AVPlayerLayer)?.player = nil
  }
}

extension Studio {
  static let archived = "Archived"
  /// Off the shelf, and nowhere else: no file is moved or deleted.
  func archiveSnaps(_ list: [Snap], run: Bool = false) {
    guard snaps.archive(list, run: run) > 0, phase == .idle, snapState == .off, !showsResult else { return }
    toast(Self.archived, "archivebox")
    receiptUntil = uptime + 5
  }
  func undoArchive() {
    snaps.undoArchive()
    guard receipt == Self.archived else { return }
    receipt = ""
    clearResult()
    onHUD(false)
    onMenu()
  }
}
