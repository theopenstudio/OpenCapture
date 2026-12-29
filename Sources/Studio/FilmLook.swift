import CoreImage
import DictationCore
import SwiftUI

/// Small pictures of what is being recorded, a few a second and only while somebody looks.
/// Frames come in on the recorder's queue. The work is done on one of its own, at low priority.
final class FilmLook: @unchecked Sendable {
  /// The longest side in pixels, and the seconds between two pictures.
  static let side: CGFloat = 480, pace = 0.2
  private let lock = NSLock()
  private let work = DispatchQueue(label: "opencapture.snap.look", qos: .utility)
  private lazy var context = CIContext(options: [
    .workingColorSpace: NSNull(), .priorityRequestLow: true, .cacheIntermediates: false,
  ])
  private var show: (@MainActor (CGImage) -> Void)?
  private var kept: CVPixelBuffer?, last = -1.0, busy = false

  /// Nil stops it.
  func watch(_ show: (@MainActor (CGImage) -> Void)?) {
    let first: CVPixelBuffer? = lock.withLock {
      self.show = show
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
      guard show != nil, !busy, now - last >= Self.pace else { return false }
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

/// The preview over the recording pill. Resting the pointer on the pill shows it. Clicking it, or
/// its shortcut, keeps it open or puts it away.
extension Studio {
  var previewPinned: Bool { library.preferences.filmPreview == true }
  var showsPreview: Bool {
    snapState == .filming && !snapAsks && (previewPinned || previewNear)
  }
  /// The pointer came to the widget or left it. A moment each way, so passing over it to Finish
  /// opens nothing, and the way from the pill to the picture closes nothing.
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
  /// The shortcut: away when it shows, and otherwise open until it is put away.
  func togglePreview() {
    guard snapState == .filming else { return }
    keepPreview(!showsPreview)
  }
  /// A click on it: keep it open, or put it away.
  func clickPreview() { keepPreview(!previewPinned) }
  private func keepPreview(_ on: Bool) {
    previewWait?.cancel()
    previewWait = nil
    library.preferences.filmPreview = on ? true : nil
    // Put away, it stays away until the pointer comes back.
    previewNear = false
    save()
    syncPreview()
  }
  /// Pictures are made only while it shows.
  func syncPreview() {
    let shows = showsPreview
    if shows != previewRuns {
      previewRuns = shows
      if shows {
        snapFilm?.look { [weak self] in
          guard let self, previewRuns else { return }
          filmPicture.image = $0
        }
      } else {
        snapFilm?.look(nil)
        filmPicture.image = nil
      }
    }
    onHUD(true)
  }
}

struct FilmPreview: View {
  @ObservedObject var s: Studio
  @ObservedObject var picture: FilmPicture
  static let width: CGFloat = 232, height: CGFloat = 138

  var body: some View {
    let pinned = s.previewPinned, keys = s.pressShortcuts[.preview].map { " · " + $0.label } ?? ""
    Button {
      s.clickPreview()
    } label: {
      ZStack(alignment: .topTrailing) {
        Group {
          if let image = picture.image {
            Image(decorative: image, scale: 2).resizable().interpolation(.medium).scaledToFit()
          } else {
            Color.clear
          }
        }.frame(width: Self.width - 8, height: Self.height - 8)
          .clipShape(RoundedRectangle(cornerRadius: 9)).frame(width: Self.width, height: Self.height)
        Image(systemName: pinned ? "pin.fill" : "pin").font(.system(size: 10, weight: .medium))
          .foregroundStyle(.white.opacity(0.9)).frame(width: 22, height: 22)
          .background(.black.opacity(0.55), in: Circle()).padding(9)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).onNight(13)
      .tip((pinned ? "Hide the preview" : "Keep the preview open") + keys)
      .accessibilityLabel(pinned ? "Hide the preview" : "Keep the preview open")
  }
}
