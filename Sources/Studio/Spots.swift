import AppKit
import DictationCore

/// What a picture of the screen looked like before the circle was drawn on it, one dot for each
/// screen point. Small, so every circled place of a take can be held.
struct ScreenLook {
  let area: CGRect
  private let width: Int, height: Int, dots: [UInt8]
  init(_ image: CGImage, area: CGRect) {
    self.area = area
    let width = max(1, Int(area.width)), height = max(1, Int(area.height))
    var dots = [UInt8](repeating: 0, count: width * height * 4)
    dots.withUnsafeMutableBytes { bytes in
      CGContext(
        data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
        .draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    (self.width, self.height, self.dots) = (width, height, dots)
  }
  /// Whether both show the same inside this part of the screen. A text cursor that blinks is still
  /// the same: up to one dot in 200 may differ.
  func same(_ other: ScreenLook, in part: CGRect) -> Bool {
    let part = part.intersection(area).intersection(other.area).integral
    guard !part.isNull, part.width >= 1, part.height >= 1 else { return false }
    var all = 0, changed = 0
    for y in Int(part.minY)..<Int(part.maxY) {
      for x in Int(part.minX)..<Int(part.maxX) {
        guard let a = at(x, y), let b = other.at(x, y) else { continue }
        all += 1
        if (0..<3).contains(where: { abs(Int(dots[a + $0]) - Int(other.dots[b + $0])) > 24 }) {
          changed += 1
        }
      }
    }
    return all > 0 && changed * 200 <= all
  }
  /// Where the dot of a screen point is. The first row is the top one.
  private func at(_ x: Int, _ y: Int) -> Int? {
    let column = x - Int(area.minX), row = height - 1 - (y - Int(area.minY))
    guard column >= 0, column < width, row >= 0, row < height else { return nil }
    return (row * width + column) * 4
  }
}

/// The places one take has circled. A circle around the same thing, with the screen there
/// unchanged, is another mention of the earlier picture and not a picture of its own.
@MainActor final class CircleSpots {
  struct Spot {
    let number: Int, display: CGDirectDisplayID
    /// What a later circle here shows: the number its ring showed, or its own once it has a picture.
    var shown: Int
    var circle: CGRect
    /// Nil until the picture is in.
    var look: ScreenLook?, url: URL?, thumbnail: NSImage?
    var area: CGRect { look?.area ?? .null }
  }
  private var spots = [Spot]()
  private(set) var mentions = [Int: [Mention]]()
  /// Numbers that were given out and merged away after a later one was taken.
  var gone = Set<Int>()
  /// The latest circle, so that the next one can wait for it.
  var last: Task<Shot?, Never>?
  /// The number of the earlier picture this circle may be, if there is one.
  func expect(_ number: Int, display: CGDirectDisplayID, circle: CGRect, without removed: Set<Int>) -> Int? {
    let earlier = spots.last {
      $0.display == display && !removed.contains($0.number) && SameSpot.about($0.circle, circle)
    }?.shown
    spots.append(Spot(number: number, display: display, shown: earlier ?? number, circle: circle))
    return earlier
  }
  /// The earlier picture that shows the same thing as circle `number`. One of the two pictures has to
  /// show both circles' places, or they stay two.
  func match(_ number: Int, circle: CGRect, look: ScreenLook, without removed: Set<Int>) -> Spot? {
    guard let new = spots.first(where: { $0.number == number }) else { return nil }
    return spots.last { old in
      guard old.number < number, old.display == new.display, !removed.contains(old.number),
        let seen = old.look, old.url.map({ Files.fm.fileExists(atPath: $0.path) }) == true,
        SameSpot.about(old.circle, circle),
        SameSpot.shows(seen.area, circle) || SameSpot.shows(look.area, old.circle)
      else { return false }
      return seen.same(look, in: old.circle.union(circle).insetBy(dx: -8, dy: -8))
    }
  }
  /// It is a picture of its own.
  func keep(_ number: Int, look: ScreenLook, url: URL) {
    change(number) { ($0.look, $0.url, $0.shown) = (look, url, number) }
  }
  func replace(_ number: Int, circle: CGRect, look: ScreenLook, thumbnail: NSImage) {
    change(number) { ($0.circle, $0.look, $0.thumbnail) = (circle, look, thumbnail) }
  }
  func again(_ number: Int, _ mention: Mention, from repeated: Int) {
    mentions[number, default: []].append(mention)
    forget(repeated)
  }
  func forget(_ number: Int) { spots.removeAll { $0.number == number } }
  private func change(_ number: Int, _ edit: (inout Spot) -> Void) {
    if let at = spots.firstIndex(where: { $0.number == number }) { edit(&spots[at]) }
  }
  /// A number as the prompt says it, without gaps where circles were merged.
  func number(_ given: Int) -> Int { given - gone.count { $0 < given } }
  /// The pictures of a take as they go into its prompt. Their files stay where they are.
  func finished(_ shots: [Shot]) -> [Shot] {
    shots.map { shot in
      // A picture that was taken again brings its new thumbnail.
      var next = shot.renamed(
        number(shot.number), thumbnail: spots.first { $0.number == shot.number }?.thumbnail)
      // Ones from a draft bring their mentions along.
      next.again = shot.again + (mentions[shot.number] ?? [])
      return next
    }
  }
}
