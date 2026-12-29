import AVFoundation
import Foundation

/// Where the bubble with your face sits, as parts of the room it has: 0, 0 is the bottom left
/// and 1, 1 the top right. The same spot fits an area, a window and a whole screen.
struct FaceSpot: Codable, Equatable {
  var x: Double, y: Double
  static let standard = FaceSpot(x: 1, y: 0)
}

/// The sums of the bubble, kept apart so they are tested without a camera or a display.
/// Places are counted from the bottom left, on screen and in the video.
enum FaceLayout {
  static let part: CGFloat = 0.22
  /// On screen it is never smaller than this, so it can be seen and dragged.
  static let smallest: CGFloat = 72
  static func diameter(in size: CGSize, atLeast: CGFloat = 2) -> CGFloat {
    let short = min(size.width, size.height)
    return min(short, max(atLeast, short * part)).rounded()
  }
  /// The bubble keeps this far from the edges.
  private static func room(_ bounds: CGRect, _ d: CGFloat) -> CGRect {
    let margin = max(0, min(d * 0.12, (min(bounds.width, bounds.height) - d) / 2))
    return bounds.insetBy(dx: margin, dy: margin)
  }
  static func frame(_ spot: FaceSpot, in bounds: CGRect, diameter d: CGFloat) -> CGRect {
    let room = room(bounds, d)
    func part(_ v: Double) -> CGFloat { CGFloat(min(1, max(0, v))) }
    return CGRect(
      x: room.minX + part(spot.x) * max(0, room.width - d),
      y: room.minY + part(spot.y) * max(0, room.height - d), width: d, height: d)
  }
  /// The spot of a bubble that was dragged to `origin`. Outside the room it stays at the edge.
  static func spot(at origin: CGPoint, in bounds: CGRect, diameter d: CGFloat) -> FaceSpot {
    let room = room(bounds, d)
    func share(_ at: CGFloat, _ from: CGFloat, _ span: CGFloat, _ otherwise: Double) -> Double {
      span > 0 ? Double(min(1, max(0, (at - from) / span))) : otherwise
    }
    return FaceSpot(
      x: share(origin.x, room.minX, room.width - d, FaceSpot.standard.x),
      y: share(origin.y, room.minY, room.height - d, FaceSpot.standard.y))
  }
}

/// The newest camera picture. The camera writes it and the video reads it, on their own queues.
final class FaceFeed: @unchecked Sendable {
  /// A picture older than this is not drawn: the camera has stopped.
  static let fresh = 1.5
  private let lock = NSLock()
  private var picture: CVPixelBuffer?, at = CMTime.invalid
  private var listener: (@Sendable (CMTime) -> Void)?
  private var place = FaceSpot.standard

  /// The bubble's place, which can change while the video records.
  var spot: FaceSpot {
    get { lock.withLock { place } }
    set { lock.withLock { place = newValue } }
  }
  static var now: CMTime { CMClockGetTime(CMClockGetHostTimeClock()) }
  /// `time` is on the Mac's own clock, the one screen recording stamps sound with.
  func push(_ buffer: CVPixelBuffer, at time: CMTime) {
    let tell = lock.withLock {
      picture = buffer
      at = time
      return listener
    }
    tell?(time)
  }
  func latest(at now: CMTime) -> CVPixelBuffer? {
    lock.withLock {
      guard at.isValid, CMTimeSubtract(now, at).seconds < Self.fresh else { return nil }
      return picture
    }
  }
  func clear() {
    lock.withLock {
      picture = nil
      at = .invalid
    }
  }
  /// Called for every picture that arrives, so the video can keep its pace.
  func listen(_ heard: (@Sendable (CMTime) -> Void)?) { lock.withLock { listener = heard } }
}

/// A camera. The real one is `FaceCamera`; tests use one that only pretends.
@MainActor protocol FaceSource: AnyObject {
  /// Returns when the first picture is in the feed. `lost` are cameras that stopped giving pictures.
  func start(into feed: FaceFeed, without lost: Set<String>) async throws
  /// The camera in use. Nil while off.
  var camera: String? { get }
  /// Off at once, also while it is still starting.
  func stop()
  /// Your own picture, mirrored, for the bubble on screen. Nil while off.
  var preview: CALayer? { get }
}

/// What the video needs to draw you in.
struct FaceOverlay {
  let feed: FaceFeed
  /// The bubble on screen. It must be left out of the video, or you would be in it twice.
  var window: CGWindowID?
  /// The video is going on without you.
  var lost: @MainActor () -> Void
}
