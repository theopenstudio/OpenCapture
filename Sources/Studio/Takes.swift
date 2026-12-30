import DictationCore
import Foundation

/// A take that was finished and is on its way to being words. It has all it needs with it, so the
/// next take can start while this one is still being worked on.
@MainActor final class TakeJob {
  enum Place {
    /// The widget shows it, and Esc acts on it.
    case front
    /// The next take has started. This one goes on by itself and says nothing until that is over.
    case aside
    case dropped
  }
  enum Step { case working, delivering, delivered }
  let id: UUID, path: URL, seconds: Double
  let prefs: Preferences, terms: [Term], examples: [Entry]
  let app: String, bundle: String
  /// The loudest moment and the microphone, for when no words were heard.
  let heard: Double, microphone: String?
  let agent: Bool
  /// The draft it was made from.
  let draft: Draft?
  /// Where the caret was when Talk and send finished the take. Nil means no Return.
  var sendFrom: Destination?
  var place = Place.front, step = Step.working
  /// The speech engine is done with it.
  var recognized = false
  /// It belongs to the tour, so its words go into no other app.
  var practice = false
  /// Heard for an add-on while it takes jobs. Such words go into no app.
  var listened: Listened?
  /// Locked, so no key was held. That is how the bar starts one.
  var handsFree = false
  /// The recording is deleted when the work ends. Not when it is kept to try again.
  var ownsFile = true
  var task: Task<Void, Never>?
  init(
    id: UUID, path: URL, seconds: Double, prefs: Preferences, terms: [Term], examples: [Entry],
    app: String, bundle: String, heard: Double, microphone: String?, agent: Bool, draft: Draft?,
    sendFrom: Destination?
  ) {
    (self.id, self.path, self.seconds) = (id, path, seconds)
    (self.prefs, self.terms, self.examples) = (prefs, terms, examples)
    (self.app, self.bundle, self.heard, self.microphone) = (app, bundle, heard, microphone)
    (self.agent, self.draft, self.sendFrom) = (agent, draft, sendFrom)
  }
}

/// What a take that went aside still has to say, once the widget is free.
struct HeldReceipt {
  var text: String, icon: String
  /// The words, when they reached no text box.
  var words = ""
  /// The recording is in Drafts.
  var drafted = false
}

/// Finding the text box and putting words in it can take half a second: Accessibility answers when
/// the other app does. Done here, the main thread stays free for the next press.
enum DeliveryQueue {
  static let standard = DispatchQueue(label: "opencapture.delivery", qos: .userInteractive)
  private struct Box<T>: @unchecked Sendable { let value: T }
  /// Nil runs it at once on the main thread, for text boxes that are views of our own.
  @MainActor static func run<T>(on queue: DispatchQueue?, _ work: @escaping () -> T) async -> T {
    guard let queue else { return work() }
    let job = Box(value: work)
    let result: Box<T> = await withCheckedContinuation { done in
      queue.async { done.resume(returning: Box(value: job.value())) }
    }
    return result.value
  }
}

extension Studio {
  /// Something is being put into a text box right now.
  var delivering: Bool { jobs.contains { $0.step == .delivering } }
  /// Words that were put in need no mention. Words that reached no text box do.
  func holdReceipt(_ result: DeliveryResult, reason: DeliveryReason, text: String) {
    // An edit that could not be confirmed most likely worked. `show` says nothing then either.
    guard reason != .editUnconfirmed else { return }
    switch result {
    // By the time it is shown the clipboard may hold something else, so it promises only this.
    case .clipboard, .retained:
      held.append(HeldReceipt(text: "Saved in History", icon: "clock", words: text))
    case .inserted, .pasteDispatched, .duplicate: break
    }
  }
  /// Shows what waits, one after the other, when nothing else is on show.
  func followHeld() {
    guard !held.isEmpty, phase == .idle, !pasting, snapState == .off, receipt.isEmpty, !showsResult,
      !(noting && !noteAside), !showsShelf, demo == nil, afterPaste == nil
    else { return }
    let next = held.removeFirst()
    toast(next.text, next.icon)
    if !next.words.isEmpty {
      previewText = next.words
      startCountdown(6)
    }
    if next.drafted { offerDrafts() }
  }
}
