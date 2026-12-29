import AppKit
import DictationCore

/// What the practice window shows. It lives only as long as the tour.
struct TourPractice {
  var text = ""
  /// The last words said for practice, which Paste Back puts in again.
  var last = ""
  /// What was circled or snapped for the step on show.
  var pictures = [NSImage]()
}

/// The guided tour in the running app. The rules are in `Tour`, the windows in `TourLayer`.
extension Studio {
  static let tourDone = "tourDone", tourStepKey = "tourStep"
  /// Pasted when nothing was said during the tour.
  static let tourSample = "Hello from OpenCapture."
  static let tourAskLimit = 180.0

  /// The dim layer or the question before it is up.
  var touring: Bool { tour != nil || tourAsking }
  /// What is done now is practice: nothing of it goes to another app.
  var tourShowing: Bool { tour != nil && !tourAside }

  var tourFacts: TourFacts {
    TourFacts(
      microphone: mic, accessibility: access && keysReady, screen: screen,
      highlightKey: highlightShortcut != nil, snapKey: pressShortcuts[.snap] != nil,
      pasteKey: keys.bindings[.recall] != nil)
  }
  /// Nothing is being recorded, picked or worked on.
  var mayStartTour: Bool {
    phase == .idle && jobs.isEmpty && !openingMicrophone && !cancelling && !asking && !pasting
      && snapState == .off && demo == nil && !quitting
  }

  // MARK: Start and end

  func askForTour() {
    guard !touring, mayStartTour else { return }
    tourAsking = true
    tourAsked = uptime
    onTour()
    announce("See how it works? About a minute and a half.")
  }
  func declineTour() {
    guard tourAsking else { return }
    tourAsking = false
    defaults.set(true, forKey: Self.tourDone)
    onTour()
  }
  /// `saved` is where macOS closed the app.
  func startTour(from saved: TourStep? = nil) {
    guard mayStartTour, tour == nil else { return }
    stopLearning()
    dismissReceipt()
    showsQuickSettings = false
    widgetHovered = false
    tourAsking = false
    tourAside = false
    tourAllowing = nil
    tourHint = ""
    practice = TourPractice()
    tour = Tour(tourFacts, at: uptime, from: saved)
    keys.onModifiers = { [weak self] in self?.heldModifiers = $0 }
    keys.onKey = { [weak self] code, down in self?.tourKey(code, down: down) }
    enteredStep()
  }
  enum TourEnd {
    /// It was finished, skipped to the end, ended, or left alone for too long.
    case over
    /// The displays changed. It can go on another time.
    case interrupted
  }
  func endTour(_ end: TourEnd = .over) {
    guard touring else { return }
    // Ending it in the middle of a take is an unusual end, so the take goes by the usual rules.
    if end == .over, tour != nil, phase == .recording || phase == .paused { saveDraft() }
    // It can only have begun in the tour, and would go on filming with nothing saying so.
    if end == .over, tour != nil { finishSnap() }
    tourAsking = false
    tour = nil
    tourAside = false
    tourAllowing = nil
    tourHint = ""
    demoStarted = nil
    heldModifiers = 0
    heldKey = false
    practice = TourPractice()
    keys.onModifiers = nil
    keys.onKey = nil
    if end == .over {
      defaults.set(true, forKey: Self.tourDone)
      defaults.removeObject(forKey: Self.tourStepKey)
    }
    onTour()
  }
  /// Esc ends it, but not while Esc means something else.
  func tourEscape() {
    guard tourShowing || tourAsking, phase == .idle, snapState == .off, !cancelling, !asking,
      !adding, !noting
    else { return }
    if tourAsking { return declineTour() }
    endTour()
  }

  // MARK: Steps

  func skipTourStep() {
    guard var next = tour else { return }
    // A take that is still running belongs to the step that is left.
    if phase == .recording || phase == .paused { saveDraft() }
    finishSnap()
    switch next.skip(at: uptime) {
    case .ended: endTour()
    case .moved:
      tour = next
      enteredStep()
    }
  }
  private func enteredStep() {
    guard let step = tour?.step else { return }
    // macOS may reopen the app for a permission, and it comes back here.
    defaults.set(step.rawValue, forKey: Self.tourStepKey)
    tourHint = ""
    demoStarted = nil
    practice.text = ""
    practice.pictures = []
    // The card of the step before is not part of this one.
    if phase == .idle, !pasting { dismissReceipt() }
    onTour()
    announce(TourWords.title(step) + ". " + tourSentence(step))
  }
  func tickTour() {
    if tourAsking, uptime - tourAsked >= Self.tourAskLimit {
      // Left alone, so it asks again another time.
      tourAsking = false
      onTour()
    }
    guard var next = tour else { return }
    if let demoStarted, uptime - demoStarted >= TourDemo.length(next.step) + 1.2 {
      self.demoStarted = nil
    }
    if let need = tourAllowing, TourStep.has(need, tourFacts) {
      tourAllowing = nil
      tourReturn()
      onTourActivate()
    }
    let busy =
      phase != .idle || !jobs.isEmpty || openingMicrophone || cancelling || asking
      || snapState != .off || pasting || demoStarted != nil
    if heldModifiers != 0, !tourAside { next.activity(at: uptime) }
    let change = next.tick(at: uptime, busy: busy)
    switch change {
    // Left while macOS was asked for something, so it goes on where it was another time.
    case .ended: endTour(tourAside ? .interrupted : .over)
    case .moved:
      tour = next
      enteredStep()
    case nil: tour = next
    }
  }
  private func happened(_ event: TourEvent) {
    guard var next = tour else { return }
    if next.handle(event, at: uptime) {
      tourHint = ""
      tour = next
      onTour()
      announce("That’s it.")
      // The tour waits for a video that still runs, and the step it was for is done.
      finishSnap()
      return
    }
    tour = next
    guard !next.worked else { return }
    if next.step == .bar, case .spoke(false, _) = event {
      tourHint = "Those were the keys. Now try it from the bar."
    } else if next.step == .show, case .spoke(_, 0) = event {
      tourHint =
        "Almost. Hold \(highlightShortcut?.label ?? "the highlight key") too, and circle the cup."
    }
    if !tourHint.isEmpty { announce(tourHint) }
  }

  // MARK: What is done in it

  /// A practice take is words now. They go into the practice window and nowhere else.
  func practiceSpoke(_ text: String, shots: [Shot], handsFree: Bool) {
    if !text.isEmpty {
      practice.text = text
      practice.last = text
    }
    practice.pictures = shots.map(\.thumbnail)
    happened(.spoke(handsFree: handsFree, pictures: shots.count))
  }
  /// The take had no words in it, and the step waits for some.
  func tourUnheard() {
    guard tourShowing, let tour, !tour.worked, [.talk, .bar, .show].contains(tour.step) else { return }
    tourHint =
      tour.step == .bar
      ? "I didn’t hear anything. Click Speech, say something, then click the checkmark."
      : "I didn’t hear anything. "
        + (keys.usesHold ? "Hold the keys, speak, then let go." : "Tap the keys, speak, then tap them again.")
    onTour()
    announce(tourHint)
  }
  /// No step asks for a video, and in the picture step it looks much the same while it starts.
  func tourFilms() {
    guard tourShowing, let tour else { return }
    tourFilmStep = tour.step
    guard !tour.worked else { return }
    let keys = pressShortcuts[.snap]?.label ?? "the keys"
    tourHint =
      "This records a video. Click the checkmark in the bar"
      + (tour.step == .snap ? ", or press \(keys) for a picture." : " to finish it.")
    onTour()
    announce(tourHint)
  }
  func practiceSnapped(_ picture: NSImage?) {
    practice.pictures = [picture].compactMap { $0 }
    happened(.snapped)
  }
  /// Paste Back, while the tour is on show.
  func tourPaste() {
    guard tour != nil, phase == .idle else { return }
    let words = practice.last.isEmpty ? Self.tourSample : practice.last
    practice.text += (practice.text.isEmpty ? "" : "\n") + words
    happened(.pasted)
  }
  private func tourKey(_ code: Int, down: Bool) {
    guard let step = tour?.step, tourChords(step).contains(where: { $0.key == code }) else { return }
    heldKey = down
  }
  /// The keys of a step, as the person set them.
  func tourChords(_ step: TourStep) -> [BindingKey] {
    let chords: [BindingKey?] =
      switch step {
      case .talk: [keys.bindings[.toggle]]
      case .snap: [pressShortcuts[.snap]]
      case .show: [keys.bindings[.toggle], highlightShortcut]
      case .paste: [keys.bindings[.recall]]
      case .bar, .ready: []
      }
    return chords.compactMap { $0 }
  }
  func tourSentence(_ step: TourStep) -> String {
    TourWords.sentence(step, holds: keys.usesHold)
  }

  // MARK: Help along the way

  func showTourDemo() {
    guard var next = tour, next.step != .ready, phase == .idle, snapState == .off else { return }
    next.activity(at: uptime)
    tour = next
    demoStarted = uptime
    onTour()
  }
  /// macOS asks in a window of its own, so the tour steps out of the way until it is allowed.
  func tourAllow(_ need: TourNeed) {
    tourAllowing = need
    tourStepAside()
    permissions(need == .accessibility && access ? "Keyboard" : need.rawValue)
  }
  /// Another app is in front. The dim layer must not be in its way.
  func tourStepAside() {
    guard tour != nil, !tourAside, phase == .idle, snapState == .off else { return }
    tourAside = true
    demoStarted = nil
    onTour()
  }
  func tourReturn() {
    guard tour != nil, tourAside else { return }
    tourAside = false
    tour?.activity(at: uptime)
    onTour()
  }
  private func announce(_ text: String) {
    guard tracksPointer, let app = NSApp else { return }
    NSAccessibility.post(
      element: app, notification: .announcementRequested,
      userInfo: [
        .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
      ])
  }
}

extension TourStep {
  static func has(_ need: TourNeed, _ facts: TourFacts) -> Bool {
    switch need {
    case .microphone: facts.microphone
    case .accessibility: facts.accessibility
    case .screen: facts.screen
    }
  }
}

/// What the cards say.
enum TourWords {
  static func title(_ step: TourStep) -> String {
    switch step {
    case .talk: "Talk"
    case .bar: "Or use the bar"
    case .snap: "Take a picture"
    case .show: "Show what you mean"
    case .paste: "Paste it again"
    case .ready: "You’re ready"
    }
  }
  static func sentence(_ step: TourStep, holds: Bool) -> String {
    switch step {
    case .talk:
      holds
        ? "Hold these keys, say anything, then let go."
        : "Tap these keys, say anything, then tap them again."
    case .bar: "Point at the bar, click Speech, say something, then click the checkmark."
    case .snap: "Press these keys once and let go. Then drag a box over the cup with the mouse."
    case .show:
      (holds ? "Hold the first keys and keep talking. " : "Tap the first keys and talk. ")
        + "Hold the second too, and draw a circle around the cup with the mouse. "
        + (holds ? "Then let go." : "Then tap the first keys again.")
    case .paste: "Press these keys, and the last thing you said goes in again."
    case .ready:
      "Everything you capture is in the Drive, from the menu bar icon. To see this again, open Settings, then General."
    }
  }
}
