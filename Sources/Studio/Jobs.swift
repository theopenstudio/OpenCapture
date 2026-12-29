import AVFoundation
import AppKit
import DictationCore

/// The microphone that listens for jobs. Tests stand in for it.
protocol Ear: AnyObject {
  var onFailure: (String) -> Void { get set }
  var keepsTail: Double { get set }
  /// Seconds of sound since it started, over every file.
  var elapsed: Double { get }
  func choose(_ id: String?)
  func start(_ path: URL, opened: @escaping (Error?) -> Void)
  func stop()
  func roll(to path: URL) throws
  func takeLevel() -> Double?
}
extension Recorder: Ear {}

/// What is known about listening for jobs.
@MainActor final class JobEar {
  /// A take of its own, apart from dictation's, so that the two never touch.
  var mic: any Ear = Recorder()
  /// The file being heard. Nil while it does not listen.
  var path: URL?
  /// Where in the sound that file begins.
  var since = 0.0
  var speech = SpeechEnd()
  /// Seconds of ready and listening with nothing said, since the state last changed.
  var silent = 0.0, last = 0.0
  var state: AddOnState?
  /// Counts the times jobs were turned on, so that words from before are not handed over.
  var turn = 0
  /// Words go to the add-on one after another, in the order they were said.
  var sending: Task<Void, Never>?
}

/// What becomes of words heard while taking jobs.
struct Listened {
  var helper: AddOn
  /// The turn they are a job of. Nil keeps them in History only.
  var turn: Int?
  /// Said once the words are in History.
  var said: String?
}

/// While jobs are on, OpenCapture listens until it is turned off. Each pause in speech makes the
/// words since the last one a job. A dictation or a video has the microphone to itself.
extension Studio {
  static let silentLimit = 180.0, silentTake = 60.0, longestJob = 300.0
  static let keptInHistory = "Turned off · words are in History"

  /// The add-on that takes jobs. There is none during the tour.
  var helper: AddOn? { tourShowing ? nil : addOns?.helper }
  var jobShortcut: BindingKey? {
    guard addOns?.helper != nil else { return nil }
    return JobShortcut.resolve(
      chosen: library.preferences.jobBinding, bindings: keys.bindings, agent: agentShortcut,
      taken: Array(pressShortcuts.values) + [sendShortcut].compactMap { $0 })
  }
  /// The keys the person picked, while they are in use. Others may not take them.
  var chosenJobKeys: BindingKey? {
    let own = library.preferences.jobBinding
    return own == jobShortcut ? own : nil
  }
  /// The green sign: jobs are on, and no recording of the person's has the widget.
  var jobsShown: Bool { jobsOn != nil && !recordsNow }
  private var jobState: AddOnState? { jobsOn.flatMap { addOns?.states[$0.id] } }
  /// Escape is the add-on's own while it works on something.
  var escapeStopsJobs: Bool {
    jobsOn != nil && snapState == .off && jobState == .ready
  }

  func toggleJobs() {
    if jobsOn != nil { stopJobs() } else { startJobs() }
  }
  func startJobs() {
    guard jobsOn == nil, let helper, !quitting else { return }
    guard ready || warming else { return toast("Open Settings to prepare models", "cpu") }
    guard
      recorder.fixtureInput != nil
        || AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    else {
      message = "Allow Microphone in Settings to record."
      return permissions("Microphone")
    }
    ear.turn += 1
    ear.silent = 0
    ear.mic.onFailure = { [weak self] _ in
      Task { @MainActor in self?.stopJobs(saying: "\(helper.name) is off · microphone lost") }
    }
    jobsOn = helper
    // Before anything else it is told.
    addOns?.turn(true, helper)
    followEar()
    onHUD(true)
  }
  func stopJobs(saying: String? = nil) {
    guard let helper = jobsOn else { return }
    putAwayEar(said: ear.speech.speaking ? Self.keptInHistory : nil)
    jobsOn = nil
    addOns?.turn(false, helper)
    if let saying { held.append(HeldReceipt(text: saying, icon: "exclamationmark.circle")) }
    onHUD(true)
  }
  /// Nobody is at the Mac, so nothing listens.
  func leftTheMac() {
    if let helper = jobsOn { stopJobs(saying: "\(helper.name) is off") }
  }
  func watchForAway() {
    let workspace = NSWorkspace.shared.notificationCenter
    let away: [(NotificationCenter, Notification.Name)] = [
      (workspace, NSWorkspace.willSleepNotification),
      (workspace, NSWorkspace.screensDidSleepNotification),
      (workspace, NSWorkspace.sessionDidResignActiveNotification),
      (DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked")),
    ]
    for (center, name) in away {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
          MainActor.assumeIsolated { self?.leftTheMac() }
        })
    }
  }

  /// Listens when jobs are on and the microphone is not the person's own, and only then.
  func followEar() {
    guard jobsOn != nil, !quitting else { return }
    if tourShowing { return stopJobs() }
    if phase == .recording || phase == .paused || snapState == .filming { return putAwayEar() }
    if ear.path == nil { openEar() }
  }
  private func earFile() -> URL {
    root.appendingPathComponent("Temporary/\(UUID().uuidString).wav")
  }
  private func openEar() {
    guard let helper = jobsOn else { return }
    let path = earFile()
    ear.path = path
    (ear.since, ear.last, ear.speech) = (0, 0, SpeechEnd())
    ear.mic.keepsTail = 1
    ear.mic.choose(library.preferences.microphone?.id)
    ear.mic.start(path) { [weak self] error in
      guard error != nil else { return }
      MainActor.assumeIsolated {
        guard let self, self.ear.path == path else { return }
        self.stopJobs(saying: "\(helper.name) is off · microphone lost")
      }
    }
    addOns?.tell("listening", helper)
  }
  /// Stops listening. No words are lost: what was said goes to History, and a take with nothing
  /// noticed in it is still heard if it is long enough to have been missed.
  func putAwayEar(said: String? = nil) {
    guard let helper = jobsOn, let path = ear.path else { return }
    ear.path = nil
    let seconds = ear.mic.elapsed - ear.since
    ear.mic.stop()
    addOns?.tell("quiet", helper)
    if ear.speech.speaking || CancelCountdown.applies(to: seconds) {
      write(path, seconds, Listened(helper: helper, turn: nil, said: said))
    } else {
      try? Files.fm.removeItem(at: path)
    }
  }
  /// OpenCapture quits. A sentence that was not finished waits in Drafts.
  func dropEar() {
    let speaking = ear.speech.speaking
    if let path = ear.path {
      let seconds = ear.mic.elapsed - ear.since
      ear.mic.stop()
      ear.path = nil
      // One that cannot be written down now is found at the next launch.
      if !speaking { try? Files.fm.removeItem(at: path) }
      else if CancelCountdown.applies(to: seconds) {
        try? drafts.add(Draft(kind: .speech, reason: .leftOpen, seconds: seconds, app: "", bundle: ""), moving: path)
      }
    }
    jobsOn = nil
  }
  /// What the microphone has to say, a few times a second.
  func hearJobs() {
    guard let helper = jobsOn, ear.path != nil, let level = ear.mic.takeLevel() else { return }
    let now = ear.mic.elapsed, passed = max(0, now - ear.last)
    ear.last = now
    let event = ear.speech.hear(level, at: now)
    // Every sentence and every change starts the three minutes again.
    if event == .ended || jobState != ear.state { ear.silent = 0 }
    ear.state = jobState
    if event == .ended {
      cut(Listened(helper: helper, turn: ear.turn))
    } else if !ear.speech.speaking, now - ear.since >= Self.silentTake {
      cut(Listened(helper: helper, turn: nil))
    } else if ear.speech.speaking, now - ear.since >= Self.longestJob {
      // Something that never stops talking, such as a television.
      cut(Listened(helper: helper, turn: ear.turn))
      ear.speech = SpeechEnd()
    }
    // While it works, or waits, they do not run at all.
    if jobState == .ready, !ear.speech.speaking {
      ear.silent += passed
      if ear.silent >= Self.silentLimit {
        stopJobs(saying: "\(helper.name) is off · nothing was said")
      }
    }
  }
  /// Goes on in a new file, and has the one before written down.
  private func cut(_ listened: Listened) {
    guard let path = ear.path else { return }
    let next = earFile(), now = ear.mic.elapsed, seconds = now - ear.since
    guard (try? ear.mic.roll(to: next)) != nil else { return }
    ear.path = next
    ear.since = now - min(ear.mic.keepsTail, seconds)
    write(path, seconds, listened)
  }
  private func write(_ path: URL, _ seconds: Double, _ listened: Listened) {
    let prefs = library.preferences
    let job = TakeJob(
      id: UUID(), path: path, seconds: seconds, prefs: prefs, terms: library.terms,
      examples: Array(library.entries.lazy.filter(\.approved).prefix(3)), app: listened.helper.name,
      bundle: "", heard: 0, microphone: nil, agent: false, draft: nil, sendFrom: nil)
    job.place = .aside
    job.listened = listened
    process(job)
  }
  /// The words are in History by now, so nothing is lost if the add-on does not take them.
  func handOver(_ words: String, _ listened: Listened, take: UUID, seconds: Double, model: String) {
    let earlier = ear.sending
    ear.sending = Task {
      await earlier?.value
      @MainActor func note(_ text: String, _ icon: String) {
        held.append(HeldReceipt(text: text, icon: icon))
      }
      guard let turn = listened.turn else {
        if let said = listened.said { note(said, "clock") }
        return
      }
      guard turn == ear.turn, jobsOn != nil else { return note(Self.keptInHistory, "clock") }
      let helper = listened.helper
      let result = await addOns?.job(words, helper) ?? .unreachable
      log(
        .delivery, session: take, seconds: seconds, model: model,
        outcome: result == .sent ? "job" : result == .tooLong ? "jobTooLong" : "jobUnreachable")
      switch result {
      case .sent: break
      case .tooLong: note("That job is too long · words are in History", "text.badge.xmark")
      case .unreachable:
        note("\(helper.name) did not answer · words are in History", "exclamationmark.circle")
        stopJobs()
      }
    }
  }
  func learnJob() {
    guard keysReady, phase == .idle else {
      message = "Enable Accessibility and keyboard access before recording a shortcut."
      return
    }
    stopLearning()
    jobLearning = true
    keys.learn = { [weak self] chord in
      guard let self else { return }
      self.jobLearning = false
      guard chord != .escape else { return }
      guard chord.key != nil else {
        self.message = "Add a letter or number to the modifiers."
        return
      }
      guard !self.pressShortcuts.values.contains(chord), chord != self.sendShortcut,
        SnapShortcut.isFree(chord, self.keys.bindings, agent: self.agentShortcut)
      else {
        self.message =
          chord.mods == 0
          ? "Include a modifier so ordinary typing stays available."
          : "\(chord.label) overlaps another shortcut. Choose different keys."
        return
      }
      self.library.preferences.jobBinding = chord
      self.updateAgentKey()
      self.save()
    }
  }
}
