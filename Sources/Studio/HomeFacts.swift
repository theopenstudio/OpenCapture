import DictationCore
import Foundation

/// Something on Home that waits for the person.
enum HomeNeed: Identifiable {
  case permission(name: String, title: String, detail: String), model, draft(Draft), prompt(Shelf)
  case suggestion(Term)
  /// The first note about old captures being cleared.
  case clearing(HoldRule.Limits)
  var id: String {
    switch self {
    case .permission(let name, _, _): return name
    case .model: return "model"
    case .draft(let draft): return draft.id.uuidString
    case .prompt(let shelf): return shelf.id.uuidString
    case .suggestion(let term): return HomeFacts.key(term)
    case .clearing: return "clearing"
    }
  }
}

enum HomeFacts {
  static func greeting(_ now: Date, calendar: Calendar = .current) -> String {
    switch calendar.component(.hour, from: now) {
    case 5..<12: return "Good morning."
    case 12..<18: return "Good afternoon."
    default: return "Good evening."
    }
  }
  static func key(_ term: Term) -> String { term.spoken.lowercased() + "\n" + term.written }
  /// What stops the app from working comes first, then what could be lost, then the rest.
  static func needs(
    mic: Bool, access: Bool, keys: Bool, model: Bool, drafts: [Draft], held: Shelf?,
    suggestions: [Term], clearing: HoldRule.Limits? = nil
  ) -> [HomeNeed] {
    var all = [HomeNeed]()
    if !mic {
      all.append(.permission(
        name: "Microphone", title: "Allow the microphone", detail: "Without it there is nothing to write down."))
    }
    if !access {
      all.append(.permission(
        name: "Accessibility", title: "Allow Accessibility",
        detail: "It lets your shortcuts work and your words be pasted."))
    } else if !keys {
      all.append(.permission(
        name: "Keyboard", title: "Allow the keyboard", detail: "Your shortcuts do not work in other apps yet."))
    }
    if model { all.append(.model) }
    if let clearing { all.append(.clearing(clearing)) }
    all += drafts.map(HomeNeed.draft)
    if let held, !held.isEmpty { all.append(.prompt(held)) }
    return all + suggestions.map(HomeNeed.suggestion)
  }
  /// Corrections made more than once, without what is in the dictionary or was turned down.
  static func suggestions(_ library: Library) -> [Term] {
    let turnedDown = Set(library.preferences.ignoredTerms ?? [])
    return Training.suggestions(library.entries).filter { term in
      !turnedDown.contains(key(term))
        && !library.terms.contains { $0.spoken.caseInsensitiveCompare(term.spoken) == .orderedSame }
    }
  }
}

/// One day laid out by the hour.
enum DayPlan {
  /// The hour of the day, with minutes as a part of it.
  static func hour(_ date: Date, calendar: Calendar = .current) -> Double {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
  }
  /// 8 to 18, and as much more as the day needs.
  static func span(_ dates: [Date], now: Date, calendar: Calendar = .current) -> ClosedRange<Int> {
    let hours = (dates + [now]).map { hour($0, calendar: calendar) }
    let first = Int((hours.min() ?? 8).rounded(.down)), last = Int((hours.max() ?? 18).rounded(.down)) + 1
    return min(8, first)...min(24, max(18, last))
  }
  /// Hours to name, so the names never touch.
  static func labels(_ span: ClosedRange<Int>, room: CGFloat) -> [Int] {
    let each = room / CGFloat(span.count - 1)
    let step = [1, 2, 3, 4, 6].first { each * CGFloat($0) >= 58 } ?? 6
    return span.filter { ($0 - span.lowerBound) % step == 0 && $0 < span.upperBound }
  }
  struct Group: Identifiable {
    var items: [Capture], x: CGFloat
    var id: String { items[0].id }
  }
  /// Captures that would lie on each other become one group. `items` are oldest first.
  /// What just happened ends at `to`, the line of now, and not in the time to come.
  static func groups(
    _ items: [Capture], x: (Capture) -> CGFloat, width: ([Capture]) -> CGFloat, gap: CGFloat = 5,
    from: CGFloat = 0, to: CGFloat = .infinity
  ) -> [Group] {
    var groups = [Group]()
    for item in items {
      let place = x(item)
      if let last = groups.last, place < last.x + width(last.items) + gap {
        groups[groups.count - 1].items.append(item)
      } else {
        groups.append(Group(items: [item], x: place))
      }
    }
    while let last = groups.last {
      let place = max(from, min(last.x, to - width(last.items)))
      if groups.count > 1, place < groups[groups.count - 2].x + width(groups[groups.count - 2].items) + gap {
        groups.removeLast()
        groups[groups.count - 1].items += last.items
      } else {
        groups[groups.count - 1].x = place
        break
      }
    }
    return groups
  }
}
