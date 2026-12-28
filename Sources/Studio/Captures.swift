import DictationCore
import Foundation

enum CaptureFilter: String, CaseIterable {
  case words = "Words", pictures = "Pictures", videos = "Videos", prompts = "Prompts"
  case pinned = "Pinned"
}

/// Anything the person captured, so the menu bar can show it all in one list.
enum Capture: Identifiable {
  case words(Entry), snap(Snap), prompt(Shelf, held: Bool)
  var id: String {
    switch self {
    case .words(let entry): return entry.id.uuidString
    case .snap(let snap): return snap.id
    case .prompt(let shelf, _): return shelf.id.uuidString
    }
  }
  var made: Date {
    switch self {
    case .words(let entry): return entry.date
    case .snap(let snap): return snap.made
    case .prompt(let shelf, _): return shelf.made
    }
  }
  var isSnap: Bool {
    if case .snap = self { return true }
    return false
  }
  func fits(_ filter: CaptureFilter) -> Bool {
    switch (self, filter) {
    case (.words, .words), (.prompt, .prompts): return true
    case (.snap(let snap), .pictures): return snap.kind == .picture
    case (.snap(let snap), .videos): return snap.kind == .video
    case (.snap(let snap), .pinned): return snap.pinned
    case (.prompt(let shelf, _), .pinned): return shelf.pinned
    default: return false
    }
  }
}

enum CaptureList {
  static let limit = 100
  /// Newest first. `entries` and `snaps` already are.
  static func make(
    entries: [Entry], snaps: [Snap], held: Shelf?, last: Shelf?, kept: [Shelf] = [],
    filter: CaptureFilter? = nil, limit: Int = limit
  ) -> [Capture] {
    let live = Set([held, last].compactMap { $0?.id })
    // The pin is kept with the saved prompt, also for the one that is waiting.
    let pinned = Set(kept.filter(\.pinned).map(\.id))
    let prompts = ([(held, true), (last, false)] + kept.filter { !live.contains($0.id) }.map { ($0, false) })
      .compactMap { shelf, held -> Capture? in
        guard var shelf, !shelf.isEmpty else { return nil }
        shelf.pinned = pinned.contains(shelf.id)
        return .prompt(shelf, held: held)
      }
    // A prompt's words are in the history too. Show them once, with their pictures.
    let takes = Set(([held, last] + kept).compactMap { $0?.take })
    let wanted = { (item: Capture) in filter.map(item.fits) ?? true }
    let words = entries.lazy.filter { !takes.contains($0.id) }.map(Capture.words)
      .filter(wanted).prefix(limit)
    let pictures = snaps.lazy.map(Capture.snap).filter(wanted).prefix(limit)
    return Array(
      (prompts.filter(wanted) + Array(words) + Array(pictures))
        .sorted { ($0.made, $0.id) > ($1.made, $1.id) }.prefix(limit))
  }
}
