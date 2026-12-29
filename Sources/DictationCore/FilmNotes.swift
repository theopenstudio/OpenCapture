import Foundation

/// Where the pointer was while a video recorded, and on which display. Kept with the video.
/// It never says which keys were pressed.
///
/// The numbers are flat lists, so hours of them stay small. Times are milliseconds from the first
/// picture. Places are ten thousandths of a display, counted from its top left.
public struct FilmNotes: Codable, Equatable, Sendable {
  public struct Display: Codable, Equatable, Sendable {
    public let id: UInt32, name: String, width: Int, height: Int
    public init(id: UInt32, name: String, width: Int, height: Int) {
      (self.id, self.name, self.width, self.height) = (id, name, width, height)
    }
  }
  public struct Point: Equatable, Sendable {
    public let at: Double, display: Int, x: Double, y: Double
    public init(at: Double, display: Int, x: Double, y: Double) {
      (self.at, self.display, self.x, self.y) = (at, display, x, y)
    }
  }
  public internal(set) var displays = [Display]()
  /// Time, display, and what the video shows of it: left, top, width, height.
  var shown = [Int]()
  /// Time, display, x, y. Only when the pointer had moved.
  var path = [Int]()
  /// Time, display, x, y, button.
  var clicks = [Int]()

  public var pointer: [Point] { Self.points(path, 4) }
  public var clicked: [Point] { Self.points(clicks, 5) }
  public var filmed: [(at: Double, display: Int, part: CGRect)] {
    stride(from: 0, to: shown.count - 5, by: 6).map { i in
      func part(_ n: Int) -> Double { Double(shown[i + n]) / 10_000 }
      return (
        Double(shown[i]) / 1000, shown[i + 1],
        CGRect(x: part(2), y: part(3), width: part(4), height: part(5)))
    }
  }
  private static func points(_ list: [Int], _ step: Int) -> [Point] {
    stride(from: 0, to: list.count - step + 1, by: step).map {
      Point(
        at: Double(list[$0]) / 1000, display: list[$0 + 1], x: Double(list[$0 + 2]) / 10_000,
        y: Double(list[$0 + 3]) / 10_000)
    }
  }
  /// The pointer rests where it was last seen until it moves.
  public func pointer(at time: Double) -> Point? {
    // Halving, because hours of video can hold a hundred thousand of them.
    let step = 4, wanted = Int((time * 1000).rounded(.down))
    var low = 0, high = path.count / step
    while low < high {
      let middle = (low + high) / 2
      if path[middle * step] <= wanted { low = middle + 1 } else { high = middle }
    }
    guard !path.isEmpty else { return nil }
    let at = max(0, low - 1) * step
    return Self.points(Array(path[at..<at + step]), step).first
  }
}

/// Collects the notes while a video records.
public struct PointerLog: Sendable {
  /// About ten a second.
  public static let pace = 0.08
  private struct Seen { var at: Double, display: Int, values: [Int] }
  private var displays = [FilmNotes.Display]()
  private var shown = [Seen](), path = [Seen](), clicks = [Seen]()
  public init() {}

  /// `part` is what the video shows of the display, from 0 to 1.
  public mutating func films(_ display: FilmNotes.Display, _ part: CGRect, at time: Double) {
    let values = [part.minX, part.minY, part.width, part.height].map { Self.whole($0) }
    shown.append(Seen(at: time, display: index(display), values: values))
  }
  /// It shows this from its first moment. What was filmed before the choice is not in it.
  public mutating func filmsOnly(_ display: FilmNotes.Display, _ part: CGRect) {
    shown = []
    films(display, part, at: 0)
  }
  public mutating func see(_ display: FilmNotes.Display, x: Double, y: Double, at time: Double) {
    let seen = Seen(at: time, display: index(display), values: [Self.whole(x), Self.whole(y)])
    if let last = path.last {
      guard time - last.at >= Self.pace, last.display != seen.display || last.values != seen.values
      else { return }
    }
    path.append(seen)
  }
  public mutating func click(
    _ display: FilmNotes.Display, x: Double, y: Double, button: Int, at time: Double
  ) {
    clicks.append(
      Seen(at: time, display: index(display), values: [Self.whole(x), Self.whole(y), button]))
  }
  /// `zero` is the first picture. What was seen just before it is where things stood then.
  public func notes(from zero: Double) -> FilmNotes {
    func flat(_ list: [Seen]) -> [Int] {
      list.flatMap { [max(0, Int((($0.at - zero) * 1000).rounded())), $0.display] + $0.values }
    }
    func since(_ list: [Seen]) -> ArraySlice<Seen> {
      list[(list.lastIndex { $0.at <= zero } ?? 0)...]
    }
    var notes = FilmNotes()
    notes.displays = displays
    notes.shown = flat(Array(since(shown)))
    notes.path = flat(Array(since(path)))
    notes.clicks = flat(clicks.filter { $0.at >= zero })
    return notes
  }
  private static func whole(_ part: Double) -> Int { Int((min(1, max(0, part)) * 10_000).rounded()) }
  private mutating func index(_ display: FilmNotes.Display) -> Int {
    if let at = displays.firstIndex(of: display) { return at }
    displays.append(display)
    return displays.count - 1
  }
}

/// What was said in a video, with the time of each word.
public struct FilmSpeech: Codable, Equatable, Sendable {
  private var said = [String](), times = [Int]()
  public init(_ words: [SpokenWord] = []) {
    said = words.map(\.text)
    times = words.flatMap { [Int(($0.start * 1000).rounded()), Int(($0.end * 1000).rounded())] }
  }
  public var words: [SpokenWord] {
    zip(said, stride(from: 0, to: times.count - 1, by: 2)).map {
      SpokenWord($0, Double(times[$1]) / 1000, Double(times[$1 + 1]) / 1000)
    }
  }
  public var text: String { said.joined(separator: " ") }

  public struct Line: Equatable, Sendable { public let start: Double, end: Double, text: String }
  /// One for each sentence. A long breath ends one too.
  public var lines: [Line] {
    var lines = [Line](), open = [SpokenWord]()
    func close() {
      guard let first = open.first, let last = open.last else { return }
      lines.append(
        Line(start: first.start, end: last.end, text: open.map(\.text).joined(separator: " ")))
      open = []
    }
    for word in words {
      if let last = open.last, word.start - last.end > 1.5 { close() }
      open.append(word)
      if let mark = word.text.last, ".?!…。？！".contains(mark) { close() }
    }
    close()
    return lines
  }
  /// Every line with its time, and with where the pointer was when that is known. Made for pasting
  /// into an agent, which cannot watch the video.
  public func timed(_ notes: FilmNotes?) -> String {
    let clicks = notes?.clicked ?? [], lines = lines
    return lines.enumerated().map { at, line in
      let total = Int(line.start), clock = String(format: "%d:%02d", total / 60, total % 60)
      var place = [String]()
      if let notes, let point = notes.pointer(at: line.start), notes.displays.indices.contains(point.display) {
        place.append(
          "pointer on \(notes.displays[point.display].name), "
            + "\(Int((point.x * 100).rounded()))% from the left, \(Int((point.y * 100).rounded()))% from the top")
        let next = at + 1 < lines.count ? lines[at + 1].start : .infinity
        let count = clicks.count { $0.at >= line.start && $0.at < next }
        if count > 0 { place.append(count == 1 ? "1 click" : "\(count) clicks") }
      }
      return "[\(clock)] " + line.text + (place.isEmpty ? "" : " (" + place.joined(separator: ", ") + ")")
    }.joined(separator: "\n")
  }
}
