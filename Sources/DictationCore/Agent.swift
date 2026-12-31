import CoreGraphics
import Foundation

/// The agent shortcut: hold it, talk and circle things on screen.
public enum AgentShortcut {
  /// ⌃⌥, or ⌥⌘ when dictation already uses ⌃⌥. Nil when dictation would start first.
  public static func standard(beside bindings: [Action: BindingKey]) -> BindingKey? {
    [BindingKey(3), BindingKey(10)].first { isFree($0, bindings) }
  }
  /// Two modifier-only chords cannot share a hold when one contains the other.
  public static func isFree(_ chord: BindingKey, _ bindings: [Action: BindingKey]) -> Bool {
    guard chord.mods != 0 else { return false }
    return !bindings.values.contains { other in
      if other == chord { return true }
      guard other.key == nil, chord.key == nil else { return false }
      let shared = other.mods & chord.mods
      return shared == other.mods || shared == chord.mods
    }
  }
  /// Space with the agent keys goes hands-free, unless another action owns that chord.
  public static func lock(for chord: BindingKey, _ bindings: [Action: BindingKey]) -> BindingKey {
    let space = BindingKey(chord.mods, 49)
    return space == chord || bindings.values.contains(space) ? BindingKey(0) : space
  }
}

/// The shortcuts of Screen Snap that are pressed once: Snap, the two that record at once, and the
/// one for the preview, which is ours only while a video records.
public enum PressShortcut: CaseIterable, Sendable {
  case snap, record, recordFace, preview
  /// ⇧⌘2, ⌥⌘2, ⌥⇧⌘2 and ⌃⌥⌘2.
  public var standard: BindingKey {
    switch self {
    case .snap: return SnapShortcut.standard
    case .record: return BindingKey(10, 19)
    case .recordFace: return BindingKey(14, 19)
    case .preview: return BindingKey(11, 19)
    }
  }
  /// The keys each one has now. What the person chose counts first, so a standard shortcut gives
  /// way to it. Without a free pair of keys a shortcut has none.
  public static func resolve(
    chosen: [PressShortcut: BindingKey], bindings: [Action: BindingKey], agent: BindingKey?
  ) -> [PressShortcut: BindingKey] {
    var keys = [PressShortcut: BindingKey]()
    func take(_ press: PressShortcut, _ chord: BindingKey?) {
      guard keys[press] == nil, let chord, !keys.values.contains(chord),
        SnapShortcut.isFree(chord, bindings, agent: agent)
      else { return }
      keys[press] = chord
    }
    for press in allCases { take(press, chosen[press]) }
    for press in allCases { take(press, press.standard) }
    return keys
  }
}

/// The Screen Snap shortcut: modifiers and one key, pressed once.
public enum SnapShortcut {
  /// ⇧⌘2
  public static let standard = BindingKey(12, 19)
  /// Escape with a hold's keys cancels that hold, so it is taken too.
  public static func isFree(
    _ chord: BindingKey, _ bindings: [Action: BindingKey], agent: BindingKey?
  ) -> Bool {
    guard chord.key != nil, chord.mods != 0 else { return false }
    var taken = Array(bindings.values)
    if let start = bindings[.toggle] { taken.append(.init(start.mods, BindingKey.escape.key)) }
    if let agent {
      taken += [agent, AgentShortcut.lock(for: agent, bindings), .init(agent.mods, BindingKey.escape.key)]
    }
    return !taken.contains(chord)
  }
}

/// Talk and send: one press starts a hands-free dictation, the next one finishes it, pastes and
/// presses Return. It can sit on a mouse button.
public enum SendShortcut {
  /// ⌃⌥⌘D
  public static let standard = BindingKey(11, 2)
  /// The person's own keys, or else the standard ones. Nil when another shortcut has them.
  public static func resolve(
    chosen: BindingKey?, bindings: [Action: BindingKey], agent: BindingKey?, taken: [BindingKey]
  ) -> BindingKey? {
    [chosen, standard].compactMap { $0 }.first {
      !taken.contains($0) && SnapShortcut.isFree($0, bindings, agent: agent)
    }
  }
}

/// Turns taking jobs for an add-on on and off. It is only ours while there is such an add-on.
public enum JobShortcut {
  /// ⌃⇧Space
  public static let standard = BindingKey(5, 49)
  public static func lock(for chord: BindingKey) -> BindingKey {
    BindingKey(chord.mods, chord.key == 49 ? 36 : 49)
  }
  public static func isFree(
    _ chord: BindingKey, _ bindings: [Action: BindingKey], agent: BindingKey?
  ) -> Bool {
    if chord.key != nil { return SnapShortcut.isFree(chord, bindings, agent: agent) }
    guard chord.mods.nonzeroBitCount >= 2, AgentShortcut.isFree(chord, bindings) else { return false }
    if let agent, !AgentShortcut.isFree(chord, [.toggle: agent]) { return false }
    return !bindings.values.contains(lock(for: chord))
  }
  public static func resolve(
    chosen: BindingKey?, bindings: [Action: BindingKey], agent: BindingKey?, taken: [BindingKey]
  ) -> BindingKey? {
    [chosen, standard].compactMap { $0 }.first {
      !taken.contains($0) && isFree($0, bindings, agent: agent)
        && ($0.key != nil || !taken.contains(lock(for: $0)))
    }
  }
}

/// A mouse button for Talk and send, besides its keys. Never the left or right one.
public struct MouseButton: Codable, Equatable, Sendable {
  /// As macOS counts them: 2 is the middle button.
  public var number: Int
  /// Mouse software posted it. That tells a remapped button from the real one of the same number.
  public var software: Bool
  public init(_ number: Int, software: Bool) {
    self.number = number
    self.software = software
  }
  public var label: String { number == 2 ? "Middle button" : "Mouse button \(number + 1)" }
}

/// The keys for pictures and videos during a hands-free Magic Capture. They are only ours while one
/// runs, so other apps keep them the rest of the time.
public enum SessionShortcut {
  public enum Pick: String, CaseIterable, Sendable { case area, window, screen }
  /// ⌃⇧ and A, W or S. With ⌘ it is a video.
  public static func key(_ pick: Pick, video: Bool = false) -> BindingKey {
    let letter = switch pick {
    case .area: 0
    case .window: 13
    case .screen: 1
    }
    return BindingKey(video ? 13 : 5, letter)
  }
  /// What a chord asks for. A shortcut the person chose for something else keeps its meaning.
  public static func match(_ chord: BindingKey, taken: [BindingKey]) -> (pick: Pick, video: Bool)? {
    guard !taken.contains(chord) else { return nil }
    for pick in Pick.allCases {
      for video in [false, true] where key(pick, video: video) == chord { return (pick, video) }
    }
    return nil
  }
  public static let all = Pick.allCases.flatMap { [key($0), key($0, video: true)] }
}

/// Finds closed loops in the pointer's path. Points are in screen units, y in any direction.
public struct LoopFinder {
  public struct Loop {
    public let points: [CGPoint], start: Double, end: Double
    public var bounds: CGRect { LoopFinder.box(points) }
  }
  private struct Sample { let point: CGPoint, time: Double }
  private var path = [Sample]()
  private var last: (box: CGRect, time: Double)?
  /// A loop drawn slower than this is not a gesture.
  static let span = 3.5
  public init() {}
  /// The recent path, for drawing the trail.
  public var trail: [(point: CGPoint, time: Double)] { path.map { ($0.point, $0.time) } }

  public mutating func add(_ point: CGPoint, at time: Double) -> Loop? {
    if let previous = path.last, previous.point == point { return nil }
    path.append(.init(point: point, time: time))
    path.removeAll { time - $0.time > Self.span }
    var length: CGFloat = 0
    var box = CGRect(origin: point, size: .zero)
    for i in stride(from: path.count - 1, to: 0, by: -1) {
      let a = path[i - 1].point, b = path[i].point
      length += hypot(a.x - b.x, a.y - b.y)
      box = box.union(CGRect(origin: a, size: .zero))
      let diagonal = hypot(box.width, box.height)
      guard box.width >= 44, box.height >= 28, length >= diagonal * 1.9,
        hypot(a.x - point.x, a.y - point.y) <= max(18, diagonal * 0.18)
      else { continue }
      let points = path[(i - 1)...].map(\.point)
      // Scrubbing back and forth returns to its start but encloses almost nothing.
      guard Self.area(points) >= box.width * box.height * 0.4, Self.isRound(points) else { continue }
      let loop = Loop(points: Self.closed(points), start: path[i - 1].time, end: time)
      path.removeAll()
      // Going around the same thing twice is one circle.
      if let last, loop.start - last.time < 0.8, Self.overlap(last.box, box) > 0.4 {
        self.last = (box, time)
        return nil
      }
      last = (box, time)
      return loop
    }
    return nil
  }
  /// Whether a closed line was drawn around something: a circle, an oval or a box, however sloppy.
  /// A pointer that only moved around leaves dents, points and knots.
  static func isRound(_ points: [CGPoint]) -> Bool {
    let hull = hull(points), outer = area(hull)
    // Zigzags, arrows and figures of eight leave much of their outline empty.
    guard outer > 0, area(points) >= outer * 0.8 else { return false }
    // A wedge fills half of the narrowest box around it, an oval over three quarters.
    guard outer >= narrowest(hull) * 0.65 else { return false }
    let few = evenly(points, 32)
    // An oval as wide as a line of text turns back at two places. A third is an arrow or a zigzag.
    return corners(few) <= 2 && crossings(few) <= 1
  }
  /// The outline a rubber band would take around the points.
  static func hull(_ points: [CGPoint]) -> [CGPoint] {
    let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    guard sorted.count > 2 else { return sorted }
    func half(_ line: [CGPoint]) -> [CGPoint] {
      var out = [CGPoint]()
      for c in line {
        while out.count > 1 {
          let a = out[out.count - 2], b = out[out.count - 1]
          if turn(a, b, c) > 0 { break }
          out.removeLast()
        }
        out.append(c)
      }
      return Array(out.dropLast())
    }
    return half(sorted) + half(sorted.reversed())
  }
  private static func turn(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat {
    (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
  }
  /// The area of the smallest box at any angle around a convex outline.
  private static func narrowest(_ hull: [CGPoint]) -> CGFloat {
    var best = CGFloat.greatestFiniteMagnitude
    for (a, b) in zip(hull, hull.dropFirst() + hull.prefix(1)) {
      let length = hypot(b.x - a.x, b.y - a.y)
      guard length > 0 else { continue }
      let x = (b.x - a.x) / length, y = (b.y - a.y) / length
      let along = hull.map { $0.x * x + $0.y * y }, across = hull.map { $0.y * x - $0.x * y }
      best = min(best, (along.max()! - along.min()!) * (across.max()! - across.min()!))
    }
    return best
  }
  /// The same line as points the same distance apart, which takes the tremble of a hand out.
  private static func evenly(_ points: [CGPoint], _ count: Int) -> [CGPoint] {
    let length = zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    return (0..<count).map { along(points, length * CGFloat($0) / CGFloat(count - 1)) }
  }
  /// How often the line turns by more than 100 degrees at once.
  private static func corners(_ points: [CGPoint]) -> Int {
    var count = 0, sharp = false
    for i in 1..<(points.count - 1) {
      let a = points[i - 1], b = points[i], c = points[i + 1]
      let turned = abs(atan2(turn(a, b, c), (b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)))
      // One corner can fall on two points next to each other.
      if turned > 100 * .pi / 180, !sharp { count += 1 }
      sharp = turned > 100 * .pi / 180
    }
    return count
  }
  /// How often the line cuts through itself. Its two ends passing each other does not count.
  private static func crossings(_ points: [CGPoint]) -> Int {
    let n = points.count - 1
    var count = 0
    for i in 0..<n {
      for j in stride(from: i + 2, to: n, by: 1) where min(j - i, n - (j - i)) > n / 6 {
        let a = points[i], b = points[i + 1], c = points[j], d = points[j + 1]
        if turn(a, b, c) * turn(a, b, d) < 0, turn(c, d, a) * turn(c, d, b) < 0 { count += 1 }
      }
    }
    return count
  }
  /// The loop with its last part drawn. A loop counts before the pointer is all the way back, and
  /// a straight line over that gap would give it a flat side. This part goes on in the direction
  /// of the hand and arrives in the direction the loop began.
  static func closed(_ points: [CGPoint]) -> [CGPoint] {
    guard let end = points.last, let begin = points.first else { return points }
    let gap = hypot(begin.x - end.x, begin.y - end.y)
    guard gap > 4 else { return points }
    let step = max(gap / 2, 8)
    let out = heading(points.reversed(), step), back = heading(points, step)
    // A hand often ends beside where it began. The more it does, the more of both ends gives way,
    // or the line would step sideways and leave a notch.
    let beside = abs((out.x - back.x) * (begin.y - end.y) - (out.y - back.y) * (begin.x - end.x)) / 2
    let kept = points[count(points, within: beside * 2)..<(points.count - count(points.reversed(), within: beside * 2))]
    guard kept.count > 8 else { return points + bend(points, step) }
    return kept + bend(Array(kept), step)
  }
  /// A curve from the end of a line to its beginning, without those two.
  private static func bend(_ points: [CGPoint], _ step: CGFloat) -> [CGPoint] {
    let from = points[points.count - 1], to = points[0]
    let out = heading(points.reversed(), step), back = heading(points, step)
    let gap = hypot(to.x - from.x, to.y - from.y), reach = gap * 0.35
    let a = CGPoint(x: from.x - out.x * reach, y: from.y - out.y * reach)
    let b = CGPoint(x: to.x - back.x * reach, y: to.y - back.y * reach)
    let count = max(3, Int(gap / 4))
    return (1..<count).map { i in
      let t = CGFloat(i) / CGFloat(count), u = 1 - t
      let p = u * u * u, q = 3 * u * u * t, r = 3 * u * t * t, s = t * t * t
      return CGPoint(
        x: p * from.x + q * a.x + r * b.x + s * to.x, y: p * from.y + q * a.y + r * b.y + s * to.y)
    }
  }
  /// How many points at the start of a line are followed by another within this distance.
  private static func count(_ points: [CGPoint], within distance: CGFloat) -> Int {
    var left = distance, count = 0
    for (a, b) in zip(points, points.dropFirst()) {
      left -= hypot(b.x - a.x, b.y - a.y)
      if left < 0 { break }
      count += 1
    }
    return count
  }
  /// The direction a line sets off in, with its bend. Two places further on are used, because
  /// the pointer gives whole points and the first few say little.
  private static func heading(_ points: [CGPoint], _ step: CGFloat) -> CGPoint {
    let near = along(points, step), far = along(points, step * 2), first = points[0]
    let x = 4 * near.x - 3 * first.x - far.x, y = 4 * near.y - 3 * first.y - far.y
    let length = hypot(x, y)
    return length > 0 ? CGPoint(x: x / length, y: y / length) : .zero
  }
  /// The place this far along a line.
  private static func along(_ points: [CGPoint], _ distance: CGFloat) -> CGPoint {
    var left = distance
    for (a, b) in zip(points, points.dropFirst()) {
      let length = hypot(b.x - a.x, b.y - a.y)
      if length >= left, length > 0 {
        return CGPoint(x: a.x + (b.x - a.x) * left / length, y: a.y + (b.y - a.y) * left / length)
      }
      left -= length
    }
    return points[points.count - 1]
  }
  static func box(_ points: [CGPoint]) -> CGRect {
    guard let first = points.first else { return .zero }
    return points.reduce(CGRect(origin: first, size: .zero)) {
      $0.union(CGRect(origin: $1, size: .zero))
    }
  }
  static func area(_ points: [CGPoint]) -> CGFloat {
    guard var a = points.last else { return 0 }
    var sum: CGFloat = 0
    for b in points {
      sum += a.x * b.y - b.x * a.y
      a = b
    }
    return abs(sum) / 2
  }
  static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
    let shared = a.intersection(b)
    guard !shared.isNull else { return 0 }
    let common = shared.width * shared.height
    return common / (a.width * a.height + b.width * b.height - common)
  }
}

/// Two circles around about the same thing are one picture, when the screen there looks the same.
public enum SameSpot {
  /// A circle no wider or taller than this is small.
  static let small: CGFloat = 130
  /// Whether two circles on one display surround about the same thing. Two circles by hand around
  /// one thing are seldom alike, so they need to share only a good part of their area, with the
  /// middle of each inside the other. Two small ones need nearly the same middle. A small thing
  /// inside a large circle, and the thing next to it, are neither.
  public static func about(_ a: CGRect, _ b: CGRect) -> Bool {
    if LoopFinder.overlap(a, b) >= 0.3, a.contains(CGPoint(x: b.midX, y: b.midY)),
      b.contains(CGPoint(x: a.midX, y: a.midY))
    {
      return true
    }
    return [a, b].allSatisfy { max($0.width, $0.height) <= small }
      && hypot(a.midX - b.midX, a.midY - b.midY) <= 30
  }
  /// Whether a picture of `area` shows what was circled. An edge of the line may fall outside it.
  public static func shows(_ area: CGRect, _ circle: CGRect) -> Bool {
    let part = area.intersection(circle)
    return !part.isNull && part.width * part.height >= circle.width * circle.height * 0.85
  }
}

/// A later time the same thing was circled, in seconds into the recording.
public struct Mention: Codable, Equatable, Sendable {
  public let start: Double, end: Double
  public init(_ start: Double, _ end: Double) {
    self.start = start
    self.end = end
  }
}

public struct SpokenWord: Equatable, Sendable {
  public let text: String, start: Double, end: Double
  public init(_ text: String, _ start: Double, _ end: Double) {
    self.text = text
    self.start = start
    self.end = end
  }
}

/// The words of an agent prompt with `[image 1]` marking where each picture belongs.
public enum PromptText {
  public enum Part: Equatable { case text(String), picture(Int) }
  private static let pattern = try! NSRegularExpression(pattern: #"\[image (\d+)\]"#)
  public static func marker(_ number: Int) -> String { "[image \(number)]" }
  public static func markers(in text: String) -> [(range: NSRange, number: Int)] {
    let source = text as NSString
    return pattern.matches(in: text, range: NSRange(location: 0, length: source.length))
      .compactMap { match in
        Int(source.substring(with: match.range(at: 1))).map { (match.range, $0) }
      }
  }

  private static let pointing: Set<String> = [
    "this", "that", "these", "those", "here", "there", "it", "one",
  ]
  private static func plain(_ word: String) -> String {
    String(word.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains))
  }
  /// The word each picture belongs to: the pointing word spoken around the time
  /// of the circle, otherwise the last word spoken before the circle closed.
  public static func anchors(_ words: [SpokenWord], circles: [(start: Double, end: Double)])
    -> [Int?]
  {
    var used = Set<Int>()
    return circles.map { circle in
      let near = words.indices.filter {
        !used.contains($0) && pointing.contains(plain(words[$0].text))
          && words[$0].end >= circle.start - 1 && words[$0].start <= circle.end + 0.7
      }
      func distance(_ i: Int) -> Double {
        let middle = (words[i].start + words[i].end) / 2
        // "It" and "one" are weaker signs than "this".
        let weak = ["it", "one", "there"].contains(plain(words[i].text)) ? 0.6 : 0
        return abs(middle - (circle.start + circle.end) / 2) + weak
      }
      let choice =
        near.min { distance($0) < distance($1) } ?? words.lastIndex { $0.start <= circle.end }
      if let choice { used.insert(choice) }
      return choice
    }
  }
  /// Puts markers into `text`, an edited version of `words`. Cleanup can drop or
  /// change words, so positions follow the words both versions share.
  public static func place(
    _ text: String, words: [SpokenWord], circles: [(number: Int, start: Double, end: Double)]
  ) -> String {
    guard !circles.isEmpty else { return text }
    let source = text as NSString
    let expression = try! NSRegularExpression(pattern: #"\S+"#)
    let output = expression.matches(
      in: text, range: NSRange(location: 0, length: source.length)
    ).map(\.range)
    let spoken = words.map { plain($0.text) }
    let written = output.map { plain(source.substring(with: $0)) }
    let match = common(spoken, written)
    let places = anchors(words, circles: circles.map { ($0.start, $0.end) })
    var insertions = [(offset: Int, number: Int)]()
    for (circle, place) in zip(circles, places) {
      var offset = 0
      if let place, let word = (0...place).reversed().lazy.compactMap({ match[$0] }).first {
        // Before closing punctuation: "make this [image 1], then".
        let range = output[word]
        var end = NSMaxRange(range)
        while end > range.location + 1,
          ",.;:!?)\"”’".contains(source.substring(with: NSRange(location: end - 1, length: 1)))
        { end -= 1 }
        offset = end
      }
      insertions.append((offset, circle.number))
    }
    // The same thing twice with no words between is said once.
    var said = Set<[Int]>()
    insertions = insertions.filter { said.insert([$0.offset, $0.number]).inserted }
    let result = NSMutableString(string: text)
    for (offset, number) in insertions.sorted(by: {
      $0.offset == $1.offset ? $0.number > $1.number : $0.offset > $1.offset
    }) {
      result.insert(offset == 0 ? marker(number) + " " : " " + marker(number), at: offset)
    }
    return (result as String).trimmingCharacters(in: .whitespaces)
  }
  /// Longest common subsequence, as spoken index to written index.
  private static func common(_ a: [String], _ b: [String]) -> [Int: Int] {
    guard !a.isEmpty, !b.isEmpty else { return [:] }
    var table = Array(repeating: Array(repeating: Int32(0), count: b.count + 1), count: a.count + 1)
    for i in a.indices.reversed() {
      for j in b.indices.reversed() {
        table[i][j] =
          a[i] == b[j] && !a[i].isEmpty
          ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
      }
    }
    var pairs = [Int: Int](), i = 0, j = 0
    while i < a.count, j < b.count {
      if a[i] == b[j], !a[i].isEmpty {
        pairs[i] = j
        i += 1
        j += 1
      } else if table[i + 1][j] >= table[i][j + 1] {
        i += 1
      } else {
        j += 1
      }
    }
    return pairs
  }

  public static func remove(_ number: Int, from text: String) -> String {
    text.replacingOccurrences(of: " " + marker(number), with: "")
      .replacingOccurrences(of: marker(number) + " ", with: "")
      .replacingOccurrences(of: marker(number), with: "")
  }
  /// The prompt without its markers, and where each one belongs in those words.
  private static func split(_ text: String, pictures: [Int])
    -> (words: String, places: [(offset: Int, number: Int)])
  {
    let source = text as NSString, words = NSMutableString()
    var places = [(offset: Int, number: Int)](), start = 0
    func copy(to end: Int) {
      if end > start {
        words.append(source.substring(with: NSRange(location: start, length: end - start)))
      }
      start = end
    }
    for (range, number) in markers(in: text) where pictures.contains(number) {
      copy(to: range.location)
      start = NSMaxRange(range)
      // Each marker brought one space along: before it, or after it at the very start.
      if words.length == 0 {
        if start < source.length, source.character(at: start) == 32 { start += 1 }
      } else if words.character(at: words.length - 1) == 32 {
        words.deleteCharacters(in: NSRange(location: words.length - 1, length: 1))
      }
      places.append((words.length, number))
    }
    copy(to: source.length)
    return (words as String, places)
  }
  /// What a person reads and edits. The numbered pictures are shown beside it.
  public static func words(_ text: String, pictures: [Int]) -> String {
    split(text, pictures: pictures).words
  }
  /// Changes the words and keeps every picture at the word it belonged to.
  public static func edit(_ text: String, to words: String, pictures: [Int]) -> String {
    let (old, places) = split(text, pictures: pictures)
    guard old != words else { return text }
    let a = Array(old.utf16), b = Array(words.utf16)
    var head = 0, tail = 0
    while head < min(a.count, b.count), a[head] == b[head] { head += 1 }
    while tail < min(a.count, b.count) - head, a[a.count - 1 - tail] == b[b.count - 1 - tail] {
      tail += 1
    }
    let source = words as NSString, letters = CharacterSet.alphanumerics
    func insideWord(_ at: Int) -> Bool {
      guard at > 0, at < b.count else { return false }
      return [at - 1, at].allSatisfy {
        let character = source.substring(with: source.rangeOfComposedCharacterSequence(at: $0))
        return character.unicodeScalars.contains(where: letters.contains)
      }
    }
    let result = NSMutableString(string: words)
    let moved = places.map { place -> (offset: Int, number: Int) in
      var offset =
        place.offset <= head ? place.offset : max(head, place.offset + b.count - a.count)
      offset = min(offset, b.count)
      if offset > 0, offset < b.count {
        offset = source.rangeOfComposedCharacterSequence(at: offset).location
      }
      while offset < b.count, insideWord(offset) {
        offset = NSMaxRange(source.rangeOfComposedCharacterSequence(at: offset))
      }
      return (offset, place.number)
    }
    // From the end, so earlier places stay right. Pictures at one place keep their order.
    for place in moved.reversed() {
      result.insert(
        place.offset == 0 ? marker(place.number) + " " : " " + marker(place.number),
        at: place.offset)
    }
    return result as String
  }
  /// Text and pictures in reading order. Pictures without a marker come last.
  public static func parts(_ text: String, pictures: [Int]) -> [Part] {
    var parts = [Part](), start = 0, seen = Set<Int>()
    let source = text as NSString
    for (range, number) in markers(in: text) where pictures.contains(number) {
      if range.location > start {
        parts.append(
          .text(source.substring(with: NSRange(location: start, length: range.location - start))))
      }
      parts.append(.picture(number))
      seen.insert(number)
      start = NSMaxRange(range)
    }
    if start < source.length { parts.append(.text(source.substring(from: start))) }
    for number in pictures where !seen.contains(number) {
      switch parts.last {
      case .text(let last)? where last.hasSuffix(" "): break
      case nil: break
      default: parts.append(.text(" "))
      }
      parts.append(.picture(number))
    }
    return parts
  }
  /// Words followed by where each picture is, for apps that only take text.
  public static func withLinks(_ text: String, files: [(number: Int, path: String)]) -> String {
    guard !files.isEmpty else { return text }
    let list = files.map { marker($0.number) + " " + $0.path }.joined(separator: "\n")
    let silent = words(text, pictures: files.map(\.number)).allSatisfy(\.isWhitespace)
    return silent ? list : text + "\n\n" + list
  }
}

/// How an app takes pictures. The README says what each choice rests on.
public enum PasteStyle: Equatable {
  /// For apps known to take pictures: the words with their markers, then each picture, as a file
  /// and as image data in one item.
  case pictures
  /// Words and file paths in turn. Coding agents attach a pasted path in place.
  case paths
  /// The words and a link to each file, and no picture.
  case links
  /// For websites and apps we do not know: the words and links, then each picture as image data
  /// alone. A text box ignores that, so nothing is lost and nothing strays into the words.
  case linkedPictures
  private static let terminals: Set<String> = [
    "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
    "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm",
  ]
  private static let attaching: Set<String> = [
    "com.anthropic.claudefordesktop", "com.openai.codex", "com.openai.chat",
    "com.t3tools.t3code", "com.tinyspeck.slackmacgap",
  ]
  /// Code editors keep links: a picture pasted there can be written into a project as a file.
  private static let editors: Set<String> = [
    "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium",
    "com.todesktop.230313mzl4w4u92",  // Cursor
    "com.exafunction.windsurf", "com.google.antigravity", "dev.kiro.desktop", "com.trae.app",
    "dev.zed.Zed", "dev.zed.Zed-Preview", "com.apple.dt.Xcode", "com.google.android.studio",
    "com.panic.Nova", "com.sublimetext.3", "com.sublimetext.4", "com.barebones.bbedit",
  ]
  /// `linksOnly` is the person's choice in Settings. A terminal takes paths either way.
  public static func of(_ bundle: String?, linksOnly: Bool = false) -> PasteStyle {
    if let bundle, terminals.contains(bundle) { return .paths }
    if linksOnly { return .links }
    guard let bundle else { return .linkedPictures }
    if editors.contains(bundle) || bundle.hasPrefix("com.jetbrains.") { return .links }
    return attaching.contains(bundle) ? .pictures : .linkedPictures
  }
  public enum Step: Equatable { case text(String), picture(Int), path(Int) }
  public func steps(_ text: String, files: [(number: Int, path: String)]) -> [Step] {
    let numbers = files.map(\.number)
    // Markers point into the words. Without words the pictures say it all.
    let silent = PromptText.words(text, pictures: numbers).allSatisfy(\.isWhitespace)
    let text = silent ? "" : text
    let linked = PromptText.withLinks(text, files: files)
    let words: [Step] = linked.isEmpty ? [] : [.text(linked)]
    switch self {
    case .pictures:
      return (text.isEmpty ? [] : [.text(text)]) + numbers.map { .picture($0) }
    case .links:
      return words
    case .linkedPictures:
      // A video has no image data, and its file would type its path into a text box. Its link does.
      return words + files.filter { Self.isPicture($0.path) }.map { .picture($0.number) }
    case .paths:
      // A line break can run a command in a plain shell.
      let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
      return PromptText.parts(line, pictures: numbers).map { part in
        switch part {
        case .text(let words): return .text(words)
        case .picture(let number): return .path(number)
        }
      }
    }
  }
  /// The files a person chose to paste by themselves, without words. `.picture` and `.path`
  /// count from 0 here.
  public func steps(files paths: [String]) -> [Step] {
    switch self {
    case .pictures, .linkedPictures: return paths.indices.map { .picture($0) }
    case .links: return paths.isEmpty ? [] : [.text(paths.joined(separator: "\n"))]
    case .paths:
      return paths.indices.flatMap { ($0 == 0 ? [] : [.text(" ")]) + [.path($0)] }
    }
  }
  public static func isPicture(_ path: String) -> Bool { path.lowercased().hasSuffix(".png") }
}
