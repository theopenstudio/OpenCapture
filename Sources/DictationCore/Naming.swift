import Foundation

/// Short names for what was captured. Plain rules: the first phrase of what was said, or the
/// largest line of text in a picture.
public enum CaptureName {
  public static let limit = 40

  /// From words. Nil when there is no letter or digit to make a name of.
  public static func from(words text: String) -> String? {
    let lines = text.prefix(600).split(whereSeparator: \.isNewline)
      .map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }.filter { !$0.isEmpty }
    let all = lines.map { $0.joined(separator: " ") }.joined(separator: "\n")
    let rest = lines.enumerated().map { index, tokens in
      (index == 0 ? withoutOpening(tokens) : tokens).joined(separator: " ")
    }.filter { !$0.isEmpty }.joined(separator: "\n")
    // All filler or only a greeting: that is what was said, so it is the name.
    return title(phrase(rest)) ?? title(phrase(all))
  }

  /// Cut on a word and tidied, but with nothing taken from the start. For text in pictures.
  public static func title(_ text: String) -> String? {
    var name = cut(text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
    let leading = CharacterSet(charactersIn: " -–—•·*#>|.,;:…")
    let trailing = leading.union(CharacterSet(charactersIn: "!?。、，！？"))
    while let first = name.unicodeScalars.first, leading.contains(first) { name.unicodeScalars.removeFirst() }
    while let last = name.unicodeScalars.last, trailing.contains(last) { name.unicodeScalars.removeLast() }
    guard name.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
    // "iPhone", addresses and file names keep their own letters.
    let start = name.prefix(while: { $0 != " " })
    if let first = name.first, first.isLowercase,
      !start.contains(where: { $0.isUppercase || "./@_".contains($0) })
    {
      name = first.uppercased() + name.dropFirst()
    }
    return name
  }

  // MARK: Words

  /// Sounds nobody means.
  private static let noise: Set = ["uh", "uhh", "umm", "erm", "hmm", "mm", "mmm", "okay", "ok", "hey"]
  /// Words that are filler only when a pause follows them. Several are real words elsewhere.
  private static let pause: Set = [
    "um", "er", "ah", "oh", "so", "well", "right", "now", "like", "yeah", "yes", "alright", "actually",
    "basically", "hi", "hello",
  ]
  private static let soBefore: Set = ["i", "i'm", "i'd", "we", "can", "could", "let's"]
  private static let greetingBefore: Set = [
    "can", "could", "i", "i'm", "just", "this", "so", "how", "do", "did", "are", "would",
  ]
  private static let anyone: Set = ["there", "all", "everyone", "team", "guys", "folks"]

  private static func bare(_ token: String) -> String {
    token.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .punctuationCharacters)
  }
  private static func pauses(_ token: String) -> Bool { token.last.map { ",.!?…".contains($0) } ?? false }

  private static func withoutOpening(_ tokens: [String]) -> [String] {
    var rest = tokens[...]
    while let first = rest.first {
      let word = bare(first)
      let next = rest.dropFirst().first.map(bare) ?? ""
      let pair = word + " " + next
      var taken = 0, greeting = false
      if ["good morning", "good afternoon", "good evening"].contains(pair) {
        let after = Array(rest.dropFirst(2))
        if pauses(rest[rest.startIndex + 1]) || names(after) > 0 { (taken, greeting) = (2, true) }
      } else if ["you know", "i mean"].contains(pair), pauses(rest[rest.startIndex + 1]) {
        taken = 2
      } else if noise.contains(word) {
        (taken, greeting) = (1, word == "hey")
      } else if word == "hi" || word == "hello" || word == "dear" {
        if pauses(first) || names(Array(rest.dropFirst())) > 0
          || (word != "dear" && greetingBefore.contains(next))
        {
          (taken, greeting) = (1, true)
        }
      } else if pause.contains(word),
        pauses(first) || noise.contains(next) || (word == "so" && next == "basically")
          || (["so", "basically"].contains(word) && soBefore.contains(next))
      {
        taken = 1
      }
      guard taken > 0 else { break }
      rest = rest.dropFirst(taken)
      // "Hi Dana," goes with its greeting.
      if greeting { rest = rest.dropFirst(names(Array(rest))) }
    }
    return Array(rest)
  }
  /// How many of the first words are who is being greeted.
  private static func names(_ tokens: [String]) -> Int {
    for (index, token) in tokens.prefix(2).enumerated() {
      guard token.first?.isUppercase == true || anyone.contains(bare(token)) else { return 0 }
      if pauses(token) { return index + 1 }
    }
    return 0
  }

  private static let shortened: Set = ["mr", "mrs", "ms", "dr", "vs", "st", "e.g", "i.e"]
  /// Up to the first full stop, unless that leaves too little to tell one capture from another.
  private static func phrase(_ text: String) -> String {
    var made = ""
    var rest = text[...]
    while let character = rest.popFirst() {
      let wide = "。！？".contains(character)
      let ends = wide || character == "\n"
        || (".!?…".contains(character) && (rest.first?.isWhitespace ?? true))
      if ends {
        let last = made.split(separator: " ").last.map { bare(String($0)) } ?? ""
        if made.count >= (wide ? 4 : 8) && !(character == "." && shortened.contains(last)) { return made }
      }
      made.append(character == "\n" ? " " : character)
    }
    return made
  }

  private static let dangling: Set = [
    "a", "an", "the", "and", "or", "but", "of", "to", "for", "in", "on", "at", "with", "from", "by",
    "is", "are", "that", "than", "if", "my", "our", "your",
  ]
  private static func cut(_ text: String) -> String {
    guard text.count > limit else { return text }
    let head = text.prefix(limit + 1)
    // Text without spaces, such as Chinese, is cut where the room ends.
    guard let space = head.lastIndex(of: " "), head.distance(from: head.startIndex, to: space) >= 12 else {
      return String(text.prefix(limit))
    }
    var words = head[..<space].split(separator: " ")
    while words.count > 2, let last = words.last, dangling.contains(last.lowercased()) { words.removeLast() }
    return words.joined(separator: " ")
  }

  // MARK: Pictures

  /// A line of text found in a picture. `height` and `top` are parts of the picture's height.
  public struct Line: Sendable {
    public let text: String, height: Double, top: Double, confidence: Double
    public init(text: String, height: Double, top: Double, confidence: Double) {
      (self.text, self.height, self.top, self.confidence) = (text, height, top, confidence)
    }
  }
  /// The largest line that says something, and the highest of those about as large.
  public static func from(lines: [Line], pixels: Int) -> String? {
    let found = lines.filter { says($0, pixels: pixels) }
    guard let largest = found.map(\.height).max() else { return nil }
    return found.filter { $0.height >= largest * 0.85 }.min { $0.top < $1.top }
      .flatMap { title($0.text) }
  }
  private static let menus: Set = [
    "file", "edit", "view", "window", "help", "format", "tools", "history", "bookmarks", "go",
  ]
  private static let calendar: Set = [
    "mon", "tue", "wed", "thu", "fri", "sat", "sun", "monday", "tuesday", "wednesday", "thursday", "friday",
    "saturday", "sunday", "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
    "january", "february", "march", "april", "june", "july", "august", "september", "october", "november",
    "december", "am", "pm", "at", "today", "yesterday",
  ]
  private static func says(_ line: Line, pixels: Int) -> Bool {
    guard line.confidence >= 0.4 else { return false }
    // A thin line along the top of a large picture is the menu bar.
    if pixels >= 600, line.top < 0.04, line.height < 0.03 { return false }
    let solid = line.text.filter { !$0.isWhitespace }
    let letters = solid.filter(\.isLetter)
    // Two Chinese, Japanese or Korean characters can already be a title.
    let wide = letters.unicodeScalars.contains { $0.value >= 0x2E80 }
    guard letters.count >= (wide ? 2 : 3), letters.count * 2 >= solid.count else { return false }
    let words = line.text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    if words.filter(menus.contains).count >= 3 { return false }
    // Clocks and dates.
    if solid.contains(where: \.isNumber),
      words.allSatisfy({ calendar.contains($0) || $0.contains(where: \.isNumber) })
    {
      return false
    }
    return true
  }
}
