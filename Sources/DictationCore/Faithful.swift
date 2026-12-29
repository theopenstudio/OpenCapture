import Foundation
import NaturalLanguage

/// Why a cleaned text was not used. Only this name is logged, never the words.
public enum CleanupRefusal: String, Sendable {
  case unusable, length, number, mark, term, question, negation, words, identifier, language
}

/// Whether the cleanup model kept what was said. It may tidy, but not change what is meant.
extension FormatterEngine {
  /// The text to use, or why it is refused. `source` is what the model was given.
  public static func accept(_ candidate: String, for source: String, terms: [Term]) -> (
    text: String?, refusal: CleanupRefusal?
  ) {
    var text = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
    // Line breaks are spoken, so one that was not is a space. A list is another matter.
    if !source.contains("\n"), !text.contains("•") {
      text = text.replacing(pattern: #"\s*\n\s*"#, with: " ")
    }
    if text.count > 2, text.hasPrefix("\""), text.hasSuffix("\""), !source.contains("\"") {
      let inside = String(text.dropFirst().dropLast())
      if !inside.contains("\"") { text = inside }
    }
    let refusal = refusal(text, for: source, terms: terms)
    return (refusal == nil ? text : nil, refusal)
  }
  public static func faithful(_ candidate: String, to source: String, terms: [Term]) -> Bool {
    accept(candidate, for: source, terms: terms).refusal == nil
  }

  private static func refusal(_ text: String, for source: String, terms: [Term]) -> CleanupRefusal? {
    guard !text.isEmpty else { return .unusable }
    if text == source { return nil }
    func said(_ opening: String) -> Bool { source.lowercased().hasPrefix(opening.lowercased()) }
    guard !text.contains("<think>"), !text.contains("<|im_"), !text.hasPrefix("\u{60}\u{60}\u{60}"),
      !text.hasPrefix("Here is") || said("Here is"),
      !text.hasPrefix("Here's the") || said("Here's the")
    else { return .unusable }
    guard text.count <= max(32, source.count * 2), text.count >= source.count / 3 else {
      return .length
    }
    // Something said twice in a row may be written once.
    let once = withoutRepeats(source)
    let numbers = SpokenNumber.all(in: text)
    guard
      SpokenNumber.kept(SpokenNumber.all(in: source), as: numbers)
        || SpokenNumber.kept(SpokenNumber.all(in: once), as: numbers)
    else { return .number }
    let structure = #"[\n•()]"#
    guard found(structure, in: text) == found(structure, in: source) else { return .mark }
    // Quotes around a name are punctuation. One that was spoken stays.
    let quotes = found("\"", in: text).count, spoken = found("\"", in: source).count
    guard quotes == spoken || spoken == 0 && quotes.isMultiple(of: 2) else { return .mark }
    guard terms.allSatisfy({ !source.contains($0.written) || text.contains($0.written) }) else {
      return .term
    }
    if source.hasSuffix("?"), !text.hasSuffix("?") { return .question }
    let negations = found(negation, in: text).count
    guard negations == found(negation, in: source).count || negations == found(negation, in: once).count
    else { return .negation }
    // Numbers were compared above, and a word such as "dollars" can be a sign now.
    let original = Set(found(#"[\p{L}\p{N}]+"#, in: source.lowercased()))
      .subtracting(SpokenNumber.vocabulary)
    let output = Set(found(#"[\p{L}\p{N}]+"#, in: text.lowercased()))
    if original.count >= 3, original.intersection(output).count * 2 < original.count { return .words }
    for id in found(#"\b(?:[A-Z]{2,}[A-Z0-9]*|[A-Za-z_]+\d+\w*|\w+_\w+)\b"#, in: source)
    where id != "OK" && !text.contains(id) { return .identifier }
    if source.count >= 40, text.count >= 25, let a = language(source), let b = language(text), a != b {
      return .language
    }
    return nil
  }
  /// "No" counts inside a sentence ("there is no reason"). At its start or beside a comma it is
  /// an answer or a correction ("Tuesday, no, Wednesday"), which cleanup may resolve.
  private static let negation =
    #"(?i)\b(?:not|cannot|never|without|none|nothing|nobody|nowhere)\b|n[’']t\b|(?<=\p{L} )no(?= \p{L})"#
  static func found(_ pattern: String, in s: String) -> [String] {
    let ns = s as NSString
    return (try? NSRegularExpression(pattern: pattern))?.matches(
      in: s, range: NSRange(location: 0, length: ns.length)
    ).map { ns.substring(with: $0.range) } ?? []
  }
  /// "I don't, I don't want it" as "I don't want it". Digits said twice may be meant twice.
  static func withoutRepeats(_ s: String) -> String {
    let word = #"[\p{L}\p{N}'’]+"#
    guard
      let regex = try? NSRegularExpression(
        pattern: #"(?i)(?<![\p{L}\p{N}'’])(\#(word)(?:[ ,]+\#(word)){0,5})(?:[ ,.…-]+\1)+(?![\p{L}\p{N}'’])"#)
    else { return s }
    let result = NSMutableString(string: s)
    for m in regex.matches(in: s, range: NSRange(location: 0, length: result.length)).reversed() {
      let phrase = result.substring(with: m.range(at: 1))
      if phrase.contains(where: \.isLetter) { result.replaceCharacters(in: m.range, with: phrase) }
    }
    return result as String
  }
  private static func language(_ s: String) -> NLLanguage? {
    let r = NLLanguageRecognizer()
    r.processString(s)
    guard let best = r.languageHypotheses(withMaximum: 1).first, best.value > 0.8 else { return nil }
    return best.key
  }
}

/// A number in a text, in digits or in words, so "five" may be written "5" and nothing else.
struct SpokenNumber: Equatable {
  /// Digits without thousands commas: "1000", "3.5", "10:30".
  var digits: String
  /// Written as words. Those may go, because "one" and "second" are often no number.
  var isWord: Bool

  private static let ones: [String: Int] = {
    let names = [
      "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
      "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen",
      "nineteen",
    ]
    let order = [
      "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7,
      "eighth": 8, "ninth": 9, "tenth": 10,
    ]
    return Dictionary(uniqueKeysWithValues: names.enumerated().map { ($1, $0) })
      .merging(order) { a, _ in a }
  }()
  private static let tens = [
    "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80,
    "ninety": 90,
  ]
  private static let scales = ["thousand": 1000, "million": 1_000_000, "billion": 1_000_000_000]

  static let vocabulary = Set(ones.keys).union(tens.keys).union(scales.keys)
    .union(["hundred", "point", "percent", "dollar", "dollars", "euro", "euros"])

  static func all(in text: String) -> [SpokenNumber] {
    // Digits, words, and whatever else stands between them.
    let parts = FormatterEngine.found(
      #"\d{1,3}(?:,\d{3})+(?:\.\d+)?(?!\d)|\d+(?:[./:]\d+)*|\p{L}+|[^\p{L}\d\s-]"#, in: text.lowercased())
    var numbers = [SpokenNumber](), i = 0
    func part(_ at: Int) -> String { at < parts.count ? parts[at] : "" }
    while i < parts.count {
      let start = parts[i]
      if start.first?.isNumber == true {
        var digits = start.replacingOccurrences(of: ",", with: "")
        i += 1
        if let scale = scales[part(i)], let value = Double(digits), value < 1_000_000 {
          digits = String(Int((value * Double(scale)).rounded()))
          i += 1
        }
        numbers.append(SpokenNumber(digits: digits, isWord: false))
        continue
      }
      // One spoken number: "two hundred and fifty", "twenty five", "three point five".
      var total = 0, group: Int?, room = 0, ended = false
      while !ended {
        let word = part(i)
        if word == "a", group == nil, part(i + 1) == "hundred" || scales[part(i + 1)] != nil {
          (group, room) = (1, 0)
        } else if let ten = tens[word], group == nil || room >= 100 {
          (group, room) = ((group ?? 0) + ten, 10)
        } else if let one = ones[word], group == nil || one > 0 && one < room {
          (group, room) = ((group ?? 0) + one, 0)
        } else if word == "hundred", let g = group, g > 0, g < 100 {
          (group, room) = (g * 100, 100)
        } else if let scale = scales[word], let g = group {
          (total, group, room) = (total + g * scale, 0, 1000)
        } else if word == "and", room >= 100, ones[part(i + 1)] != nil || tens[part(i + 1)] != nil {
          // Goes on.
        } else {
          ended = true
          continue
        }
        i += 1
      }
      guard let group else {
        i += 1
        continue
      }
      var digits = String(total + group)
      if part(i) == "point", let one = ones[part(i + 1)], one < 10 {
        digits += "."
        i += 1
        while let one = ones[part(i)], one < 10 {
          digits += String(one)
          i += 1
        }
      }
      numbers.append(SpokenNumber(digits: digits, isWord: true))
    }
    return numbers
  }

  /// Every number in digits is on the other side too, in the same order.
  static func kept(_ said: [SpokenNumber], as written: [SpokenNumber]) -> Bool {
    // reach[j]: the first i numbers said and the first j written can go together.
    let n = said.count, m = written.count
    var ok = Array(repeating: Array(repeating: false, count: m + 1), count: n + 1)
    ok[0][0] = true
    for i in 0...n {
      for j in 0...m where ok[i][j] {
        if i < n, said[i].isWord { ok[i + 1][j] = true }
        if j < m, written[j].isWord { ok[i][j + 1] = true }
        guard i < n, j < m else { continue }
        var joined = [SpokenNumber]()
        for k in i..<min(n, i + 12) {
          joined.append(said[k])
          if joins(joined, into: written[j].digits) { ok[k + 1][j + 1] = true }
        }
      }
    }
    return ok[n][m]
  }
  private static func joins(_ parts: [SpokenNumber], into digits: String) -> Bool {
    if parts.count == 1 { return parts[0].digits == digits }
    let values = parts.map(\.digits)
    // "Ten thirty" or "10 30" as 10:30.
    if parts.count == 2, digits.contains(":") {
      return digits == values.joined(separator: ":") || digits == values[0] + ":0" + values[1]
    }
    // "One two three" as 123 and "twenty twenty six" as 2026, but not "five six" as 56.
    return parts.allSatisfy(\.isWord) && (parts.count > 2 || values.allSatisfy { $0.count > 1 })
      && digits == values.joined()
  }
}
