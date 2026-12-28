import Foundation

/// Which pictures, videos and Magic Captures leave, and when. It only decides: it reads and moves
/// no file. When in doubt, a capture stays.
enum HoldRule {
  struct Item: Equatable {
    let id: String
    /// When it was made. `.distantPast` is unknown.
    let made: Date
    var pinned = false
    /// Something uses it right now.
    var protected = false
    /// It was cleared before and put back, so it stays from then on.
    var exempt = false
  }
  /// Nil is no limit.
  struct Limits: Equatable {
    var count: Int?, days: Int?
    static let standard = Limits(count: 50, days: 7)
    var isOff: Bool { count == nil && days == nil }
  }
  struct Verdict: Equatable {
    /// What leaves now, the oldest first.
    var leaves = [String]()
    /// How many count toward the limit: everything that is not pinned or put back.
    var held = 0
    /// When each one leaves by age. Nothing without a day limit.
    var until = [String: Date]()
  }
  static let day = 24.0 * 3600
  /// How long captures from before this rule stay when there is no day limit.
  static let grace = 7

  /// `since` is when clearing began on this Mac. A capture from before counts as made then.
  static func judge(_ items: [Item], limits: Limits, since: Date?, now: Date) -> Verdict {
    let start = since.flatMap { $0 <= now && $0 > .distantPast ? $0 : nil } ?? now
    let free = items.filter { !$0.pinned && !$0.exempt }
    var verdict = Verdict()
    // One with no date, or a date to come, stays and takes nobody's place.
    let dated = free.filter { $0.made > .distantPast && $0.made <= now }
    verdict.held = dated.count
    let counted = { (item: Item) in max(item.made, start) }
    let newest = dated.sorted { (counted($0), $0.made, $0.id) > (counted($1), $1.made, $1.id) }
    let settled = now >= start.addingTimeInterval(Double(limits.days ?? grace) * day)
    var leaving = [Item]()
    for (place, item) in newest.enumerated() {
      let until = limits.days.map { counted(item).addingTimeInterval(Double($0) * day) }
      if let until { verdict.until[item.id] = until }
      let old = until.map { now >= $0 } ?? false
      let over = limits.count.map { place >= $0 && (item.made >= start || settled) } ?? false
      if (old || over) && !item.protected { leaving.append(item) }
    }
    verdict.leaves = leaving.reversed().map(\.id)
    return verdict
  }
}
