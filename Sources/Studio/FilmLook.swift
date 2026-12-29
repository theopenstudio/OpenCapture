import CoreImage
import DictationCore
import SwiftUI

/// Small pictures of what is being recorded, a few a second and only while somebody looks.
/// Frames come in on the recorder's queue. The work is done on one of its own, at low priority.
final class FilmLook: @unchecked Sendable {
  /// The longest side in pixels, and the seconds between two pictures.
  static let side: CGFloat = 480, pace = 0.2
  /// While only the top of the preview looks out over the pill.
  static let peekPace = 1.0
  private let lock = NSLock()
  private let work = DispatchQueue(label: "opencapture.snap.look", qos: .utility)
  private lazy var context = CIContext(options: [
    .workingColorSpace: NSNull(), .priorityRequestLow: true, .cacheIntermediates: false,
  ])
  private var show: (@MainActor (CGImage) -> Void)?
  private var kept: CVPixelBuffer?, last = -1.0, busy = false
  private var every = FilmLook.pace

  /// Nil stops it.
  func watch(_ show: (@MainActor (CGImage) -> Void)?, every: Double = FilmLook.pace) {
    let first: CVPixelBuffer? = lock.withLock {
      self.show = show
      self.every = every
      last = -1
      return kept
    }
    // A still screen sends nothing new, so it begins with the last picture there was.
    if show != nil, let first { offer(first) }
  }
  /// `keep` holds on to it for someone who starts looking later.
  func offer(_ frame: CVPixelBuffer, keep: Bool = false) {
    let now = ProcessInfo.processInfo.systemUptime
    let wanted = lock.withLock {
      if keep { kept = frame }
      guard show != nil, !busy, now - last >= every else { return false }
      busy = true
      last = now
      return true
    }
    guard wanted else { return }
    work.async { [self] in
      let picture = small(frame)
      let show = lock.withLock {
        busy = false
        return self.show
      }
      guard let picture, let show else { return }
      Task { @MainActor in show(picture) }
    }
  }
  /// The recording is over.
  func forget() { lock.withLock { kept = nil } }

  func small(_ frame: CVPixelBuffer) -> CGImage? {
    let image = CIImage(cvPixelBuffer: frame, options: [.colorSpace: NSNull()])
    let scale = min(1, Self.side / max(image.extent.width, image.extent.height, 1))
    let less = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
    return context.createCGImage(
      less, from: less.extent.integral, format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
  }
}

/// The newest small picture. Apart from Studio, so only the preview is drawn again for each one.
@MainActor final class FilmPicture: ObservableObject {
  @Published var image: CGImage?
}

/// Where the pointer can rest to let the preview grow.
enum PreviewPart { case bar, picture }

/// The preview over the recording pill. Only its top looks out, as if the picture were tucked behind
/// the pill. Resting the pointer on it or on the pill lets it grow, and leaving lets it go back.
/// Clicking the grown one, or its shortcut, pins it open.
extension Studio {
  var previewPinned: Bool { library.preferences.filmPreview == true }
  /// The strip of captures takes this place while it is open.
  private var previewFree: Bool { snapState == .filming && !snapAsks && !trayShown }
  var showsPreview: Bool { previewFree && (previewPinned || previewNear) }
  /// Not in the tour, which has the room for its own words.
  var showsPeek: Bool { previewFree && !showsPreview && !tourShowing }
  func previewPointer(_ part: PreviewPart, inside: Bool) {
    if inside { previewParts.insert(part) } else { previewParts.remove(part) }
    hoverPreview(!previewParts.isEmpty)
  }
  /// The pointer came or left. A moment each way, so passing over to Finish opens nothing, and the
  /// way from the pill to the picture closes nothing.
  func hoverPreview(_ on: Bool) {
    previewWait?.cancel()
    previewWait = nil
    guard previewNear != on else { return }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self, !on || self.snapState == .filming else { return }
        self.previewNear = on
        self.syncPreview()
      }
    }
    previewWait = work
    DispatchQueue.main.asyncAfter(deadline: .now() + (on ? 0.15 : 0.3), execute: work)
  }
  /// The shortcut pins it and lets it go. With the strip open, it takes the strip's place.
  func togglePreview() {
    guard snapState == .filming else { return }
    let strip = trayShown
    if strip { closeTray() }
    keepPreview(strip || !previewPinned)
  }
  /// A click on the peek lets it grow at once. On the grown one it pins, and again lets it go.
  func clickPreview() {
    guard showsPreview else {
      previewWait?.cancel()
      previewWait = nil
      previewNear = true
      return syncPreview()
    }
    keepPreview(!previewPinned)
  }
  private func keepPreview(_ on: Bool) {
    previewWait?.cancel()
    previewWait = nil
    library.preferences.filmPreview = on ? true : nil
    // Let go, it stays small until the pointer comes back.
    previewNear = false
    save()
    syncPreview()
  }
  /// Pictures are made only while some of it shows, and less often while it only peeks.
  func syncPreview() {
    let pace = showsPreview ? FilmLook.pace : showsPeek ? FilmLook.peekPace : nil
    let shrinks = previewPace == FilmLook.pace && pace == FilmLook.peekPace
    if pace != previewPace {
      previewPace = pace
      if let pace {
        snapFilm?.look(
          { [weak self] in
            guard let self, previewPace != nil else { return }
            filmPicture.image = $0
          }, every: pace)
      } else {
        snapFilm?.look(nil, every: FilmLook.pace)
        filmPicture.image = nil
      }
    }
    if shrinks, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      settlePreview()
    } else if pace != FilmLook.peekPace {
      previewSettle?.cancel()
      previewSettling = false
    }
    onHUD(true)
  }
  private func settlePreview() {
    previewSettle?.cancel()
    previewSettling = true
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        self?.previewSettling = false
        self?.onHUD(true)
      }
    }
    previewSettle = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
  }
}

struct FilmPreview: View {
  @ObservedObject var s: Studio
  @ObservedObject var picture: FilmPicture
  /// False while only its top looks out over the pill.
  var grown = true
  @Environment(\.accessibilityReduceMotion) private var still
  static let width: CGFloat = 232, height: CGFloat = 138
  /// How much of it looks out.
  static let peek: CGFloat = 16

  var body: some View {
    let pinned = s.previewPinned
    let shape = UnevenRoundedRectangle(
      topLeadingRadius: 13, bottomLeadingRadius: grown ? 13 : 0, bottomTrailingRadius: grown ? 13 : 0,
      topTrailingRadius: 13)
    let name = !grown ? "Show the preview" : pinned ? "Let the preview go back" : "Keep the preview open"
    Button {
      s.clickPreview()
    } label: {
      ZStack(alignment: .topTrailing) {
        Group {
          if let image = picture.image {
            Image(decorative: image, scale: 2).resizable().interpolation(.medium).scaledToFit()
              .clipShape(RoundedRectangle(cornerRadius: 9))
          } else {
            Color.clear
          }
        }
        // Peeking, a wide display still reaches the top.
        .frame(width: Self.width - 8, height: Self.height - 8, alignment: grown ? .center : .top)
        .frame(width: Self.width, height: Self.height)
        if grown {
          Image(systemName: pinned ? "pin.fill" : "pin").font(.system(size: 10, weight: .medium))
            .foregroundStyle(.white.opacity(0.9)).frame(width: 22, height: 22)
            .background(.black.opacity(0.55), in: Circle()).padding(9)
        }
      }
      .frame(height: grown ? Self.height : Self.peek, alignment: .top)
      .background(nightCard).clipShape(shape)
      .overlay(shape.strokeBorder(.white.opacity(0.15)))
      .contentShape(Rectangle())
    }.buttonStyle(.plain)
      .tip(Tip(name, keys: s.pressShortcuts[.preview]?.label))
      .accessibilityLabel(name)
      .pointerWatched { s.previewPointer(.picture, inside: $0) }
      .onDisappear { s.previewPointer(.picture, inside: false) }
      .animation(still ? nil : .easeOut(duration: 0.18), value: grown)
  }
}
