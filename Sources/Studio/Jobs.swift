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
  /// The sound of the current file from `seconds` into it, while it goes on being written.
  func heard(from seconds: Double) -> AVAudioPCMBuffer?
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
  /// Only the shortcut that started a command can finish it on key-up.
  var heldTurn: Int?
  /// Invalidate released commands still being transcribed when the Mac locks.
  var lastCancelled = 0
  /// Words go to the add-on one after another, in the order they were said.
  var sending: Task<Void, Never>?
  /// The takes whose words are on their way to it.
  var unsent = 0
  /// Counts the sentences, so that words heard for one are never sent as another's.
  var sentence = 0
  /// The words of the sentence being said, as far as they were sent. `settled` are those before
  /// `from`, seconds into the file, which are not listened to again.
  var said = "", settled = "", from = 0.0
  /// The one listening to the sentence so far, and when the next may start.
  var part: Task<Void, Never>?, nextPart = 0.0
  /// The cleanup of the takes in History, one after another.
  var polishing: Task<Void, Never>?
}

/// What becomes of words heard while taking jobs.
struct Listened {
  var helper: AddOn
  /// The turn they are a job of. Nil keeps them in History only.
  var turn: Int?
  /// Said once the words are in History.
  var said: String?
  /// The add-on was told that it is being heard, so it is told what became of it.
  var hearing = false
}

/// While jobs are on, OpenCapture listens until it is turned off. Each pause in speech makes the
/// words since the last one a job, and while they are said the add-on is told what is heard so far.
/// A dictation or a video has the microphone to itself.
extension Studio {
  static let silentLimit = 180.0, silentTake = 60.0, longestJob = 300.0
  static let keptInHistory = "Turned off · words are in History"
  /// The words so far are heard at most this often, and after twice as long as the last time took.
  static let partEvery = 0.3
  /// A longer sentence is heard from a later word on, keeping at least `partKeeps` seconds. The
  /// speech model takes up to 15 seconds in one go.
  static let partLongest = 14.0, partKeeps = 5.0

  /// The add-on that takes jobs. There is none during the tour.
  var helper: AddOn? { tourShowing ? nil : addOns?.helper }
  private var selectedJobKeys: BindingKey? {
    let chosen = library.preferences.jobBinding
    return chosen?.key != nil || addOns?.helper?.commandMode == true ? chosen : nil
  }
  var jobShortcut: BindingKey? {
    guard addOns?.helper != nil else { return nil }
    return JobShortcut.resolve(
      chosen: selectedJobKeys, bindings: keys.bindings, agent: agentShortcut,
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
    guard snapState == .off else { return false }
    if let helper, helper.commandStream, addOns?.streaming(helper) == true { return true }
    return jobsOn != nil && (jobsOn?.commandMode == true || jobState == .ready)
  }

  func toggleJobs(heldKey: Bool = false) {
    if jobsOn?.commandMode == true { return finishCommand() }
    if jobsOn != nil { return stopJobs() }
    startJobs()
    if heldKey, jobsOn?.commandMode == true { ear.heldTurn = ear.turn }
  }
  func lockCommand() {
    if jobsOn == nil, helper?.commandMode == true { startJobs() }
    guard jobsOn?.commandMode == true else { return }
    ear.heldTurn = nil
    note("Hands-free · tap the shortcut to finish")
  }
  func releaseCommand() {
    guard ear.heldTurn == ear.turn else { return }
    finishCommand()
  }
  private func endPreview(_ helper: AddOn) {
    guard helper.commandMode else { return }
    ear.sentence += 1
    ear.part?.cancel()
    ear.part = nil
    commandWords = ""
    if helper.commandPreview && !helper.commandStream { addOns?.tell("preview-end", helper) }
  }
  private func finishCommand() {
    guard let helper = jobsOn, helper.commandMode, let path = ear.path else { return }
    let seconds = ear.mic.elapsed
    ear.mic.stop()
    endPreview(helper)
    ear.path = nil
    jobsOn = nil
    onHUD(true)
    guard seconds > 0 else {
      if helper.commandStream { addOns?.cancelStream(helper, turn: ear.turn) }
      try? Files.fm.removeItem(at: path)
      return
    }
    write(path, seconds, Listened(helper: helper, turn: ear.turn))
  }
  func startJobs() {
    guard jobsOn == nil, let helper, !quitting else { return }
    if helper.commandMode, phase != .idle || snapState != .off || working { return }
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
    if helper.commandMode {
      ear.said = ""
      ear.settled = ""
      ear.from = 0
      ear.nextPart = 0
      addOns?.beginCommand(helper, turn: ear.turn)
      // A missed key-up or second click must never leave a microphone open.
      let turn = ear.turn
      Task { [weak self] in
        try? await Task.sleep(for: .seconds(Self.silentTake))
        guard let self, self.ear.turn == turn, self.jobsOn != nil else { return }
        self.stopJobs(saying: "Command timed out")
      }
    } else { addOns?.turn(true, helper) }
    followEar()
    onHUD(true)
  }
  /// A released stream can still be awaiting its final transcript. Esc also cancels that work.
  private func cancelStreams(stopAll: Bool = false) {
    guard let helper = jobsOn ?? addOns?.helper, helper.commandStream else { return }
    ear.lastCancelled = ear.turn
    addOns?.cancelStream(helper)
    if stopAll { addOns?.tell("stop", helper) }
  }
  func stopJobs(saying: String? = nil, stopAll: Bool = false) {
    cancelStreams(stopAll: stopAll)
    guard let helper = jobsOn else { return }
    endPreview(helper)
    putAwayEar(said: ear.speech.speaking ? Self.keptInHistory : nil)
    jobsOn = nil
    if !helper.commandMode { addOns?.turn(false, helper) }
    if let saying { held.append(HeldReceipt(text: saying, icon: "exclamationmark.circle")) }
    onHUD(true)
  }
  /// Nobody is at the Mac, so nothing listens.
  func leftTheMac() {
    ear.lastCancelled = ear.turn
    if let helper = jobsOn { stopJobs(saying: "\(helper.name) is off", stopAll: true) }
    else { cancelStreams(stopAll: true) }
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
    if phase == .recording || phase == .paused || snapState == .filming {
      if jobsOn?.commandMode == true { return stopJobs() }
      return putAwayEar()
    }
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
    ear.sentence += 1
    // Less than the pause that ends a sentence, so no word is in two jobs.
    ear.mic.keepsTail = 0.7
    ear.mic.choose(library.preferences.microphone?.id)
    ear.mic.start(path) { [weak self] error in
      guard error != nil else { return }
      MainActor.assumeIsolated {
        guard let self, self.ear.path == path else { return }
        self.stopJobs(saying: "\(helper.name) is off · microphone lost")
      }
    }
    if !helper.commandMode { addOns?.tell("listening", helper) }
  }
  /// Stops listening. No words are lost: what was said goes to History, and a take with nothing
  /// noticed in it is still heard if it is long enough to have been missed.
  func putAwayEar(said: String? = nil) {
    guard let helper = jobsOn, let path = ear.path else { return }
    ear.path = nil
    let seconds = ear.mic.elapsed - ear.since
    ear.mic.stop()
    ear.sentence += 1
    if ear.speech.speaking { addOns?.tell("heard nothing", helper) }
    if !helper.commandMode { addOns?.tell("quiet", helper) }
    if ear.speech.speaking || CancelCountdown.applies(to: seconds) {
      write(path, seconds, Listened(helper: helper, turn: nil, said: said))
    } else {
      try? Files.fm.removeItem(at: path)
    }
  }
  /// OpenCapture quits. A sentence that was not finished waits in Drafts.
  func dropEar() {
    cancelStreams()
    if let helper = jobsOn { endPreview(helper) }
    let speaking = ear.speech.speaking
    ear.sentence += 1
    if speaking, let helper = jobsOn { addOns?.tell("heard nothing", helper) }
    if let path = ear.path {
      let seconds = ear.mic.elapsed - ear.since
      ear.mic.stop()
      ear.path = nil
      // One that cannot be written down now is found at the next launch.
      if !speaking && jobsOn?.commandMode != true { try? Files.fm.removeItem(at: path) }
      else if CancelCountdown.applies(to: seconds) {
        try? drafts.add(Draft(kind: .speech, reason: .leftOpen, seconds: seconds, app: "", bundle: ""), moving: path)
      }
    }
    jobsOn = nil
  }
  /// What the microphone has to say, a few times a second.
  func hearJobs() {
    guard let helper = jobsOn, ear.path != nil, let level = ear.mic.takeLevel() else { return }
    if helper.commandMode {
      // One file across every pause. Streaming add-ons receive cumulative updates.
      if ear.mic.elapsed >= 0.25 { hearSoFar() }
      return
    }
    let now = ear.mic.elapsed, passed = max(0, now - ear.last)
    ear.last = now
    let event = ear.speech.hear(level, at: now)
    // Every sentence and every change starts the three minutes again.
    if event == .ended || jobState != ear.state { ear.silent = 0 }
    ear.state = jobState
    if event == .began {
      ear.sentence += 1
      (ear.said, ear.settled) = ("", "")
      ear.from = max(0, now - ear.since - ear.mic.keepsTail)
      addOns?.tell("hearing", helper)
    } else if event == .noise {
      ear.sentence += 1
      addOns?.tell("heard nothing", helper)
    }
    if event == .ended {
      cut(Listened(helper: helper, turn: ear.turn, hearing: true))
    } else if !ear.speech.speaking, now - ear.since >= Self.silentTake {
      cut(Listened(helper: helper, turn: nil))
    } else if ear.speech.speaking, now - ear.since >= Self.longestJob {
      // Something that never stops talking, such as a television.
      cut(Listened(helper: helper, turn: ear.turn, hearing: true))
      ear.speech = SpeechEnd()
    }
    // While it works, or waits, they do not run at all.
    if jobState == .ready, !ear.speech.speaking {
      ear.silent += passed
      if ear.silent >= Self.silentLimit {
        stopJobs(saying: "\(helper.name) is off · nothing was said")
      }
    }
    hearSoFar()
  }
  /// Listens to the sentence that is still being said, and tells the add-on its words. A finished
  /// take always comes first. Nothing is written or said when this does not work out.
  private func hearSoFar() {
    guard let helper = jobsOn, helper.commandMode || (ear.speech.speaking && ear.speech.quiet < 0.4),
      ear.part == nil,
      ear.unsent == 0, uptime >= ear.nextPart, !jobs.contains(where: { !$0.recognized }),
      let sound = ear.mic.heard(from: ear.from)
    else { return }
    let started = uptime, sentence = ear.sentence, from = ear.from, terms = library.terms
    let seconds = Double(sound.frameLength) / sound.format.sampleRate
    ear.part = Task {
      let heard = try? await hearPart(sound)
      guard !Task.isCancelled else { return }
      let ended = uptime
      ear.part = nil
      ear.nextPart = max(started + Self.partEvery, ended + 2 * (ended - started))
      // Its sentence may be over, and then its words would follow the job.
      guard let heard, sentence == ear.sentence else { return }
      func joined(_ parts: [String]) -> String { parts.filter { !$0.isEmpty }.joined(separator: " ") }
      let words = FormatterEngine.dictionary(joined([ear.settled, heard.text]), terms)
      if seconds > Self.partLongest {
        let done = heard.words.prefix { $0.end <= seconds - Self.partKeeps }.count
        if done > 0 {
          let end = heard.words[done - 1].end
          ear.from = from + (done < heard.words.count ? (end + heard.words[done].start) / 2 : end)
          ear.settled = joined([ear.settled] + heard.words.prefix(done).map(\.text))
        }
      }
      guard words != ear.said, !AddOnLine.plain(words).isEmpty else { return }
      ear.said = words
      if helper.commandMode {
        commandWords = AddOnLine.plain(words)
        if helper.commandStream {
          addOns?.partial(words, helper, turn: ear.turn)
          return
        }
        if !helper.commandPreview { return }
      }
      addOns?.tell(AddOnLine.hearing(words, preview: helper.commandMode), helper)
    }
  }
  /// The line that ends what was heard of a take has gone. A sentence that began meanwhile is
  /// still being heard.
  private func stillHearing(_ helper: AddOn) {
    guard jobsOn != nil, ear.speech.speaking else { return }
    addOns?.tell(AddOnLine.hearing(ear.said), helper)
  }
  /// No job will come of a take that the add-on was told about.
  func unheard(_ listened: Listened) {
    if listened.helper.commandStream, let turn = listened.turn {
      addOns?.cancelStream(listened.helper, turn: turn)
    }
    guard listened.hearing else { return }
    addOns?.tell("heard nothing", listened.helper)
    stillHearing(listened.helper)
  }
  /// Goes on in a new file, and has the one before written down.
  private func cut(_ listened: Listened) {
    guard let path = ear.path else { return }
    let next = earFile(), now = ear.mic.elapsed, seconds = now - ear.since
    guard (try? ear.mic.roll(to: next)) != nil else { return }
    ear.path = next
    ear.sentence += 1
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
  /// Words heard for an add-on go to History as recognized, with the person's dictionary, and to
  /// the add-on at once. The cleanup model rewrites only what History shows, afterwards: its
  /// rewrite can change what was meant.
  func keepHeard(_ job: TakeJob, _ listened: Listened, raw: String, asrSeconds: Double, model: String) {
    let prefs = job.prefs, terms = job.terms, path = job.path
    let clean = FormatterEngine.baseline(raw, mode: prefs.mode, terms: terms)
    guard !clean.isEmpty else { return unheard(listened) }
    let instruction = FormatterEngine.prompt(prefs.mode, .standard, terms: terms, examples: job.examples)
    var entry = Entry(
      raw: raw, clean: clean, model: model, mode: prefs.mode, profile: .standard,
      application: listened.helper.name, seconds: job.seconds, asrSeconds: asrSeconds,
      cleanSeconds: 0, dictionary: terms, instruction: instruction)
    entry.id = job.id
    if prefs.keepAudio {
      let name = entry.id.uuidString + ".wav"
      do {
        try Files.fm.moveItem(at: path, to: root.appendingPathComponent("Recordings/" + name))
        entry.audioFile = name
      } catch { message = "Recording could not be archived." }
    }
    library.entries.insert(entry, at: 0)
    if !lockedLibrary {
      // Until the words are on disk the recording stays, so a crash in between loses nothing.
      job.ownsFile = false
      save { try? Files.fm.removeItem(at: path) }
    }
    handOver(FormatterEngine.dictionary(raw, terms), listened, take: job.id, model: model)
    if prefs.mode != .verbatim { polish(entry, prefs: prefs, terms: terms) }
  }
  private func polish(_ entry: Entry, prefs: Preferences, terms: [Term]) {
    let earlier = ear.polishing
    ear.polishing = Task {
      await earlier?.value
      // Quitting, History keeps what the rules made of them.
      guard !quitting else { return }
      let started = uptime
      var output = entry.clean, detail: String?
      do {
        guard let selected, let path = Files.model(selected, resources: resources) else {
          throw Issue("Cleanup model unavailable.")
        }
        try await cleanup.prepare(model: path, runtime: runtime)
        (output, detail) = try await cleanup.edit(
          entry.raw, mode: prefs.mode, terms: terms, instruction: entry.instruction)
      } catch { detail = CleanupEngine.unavailable }
      if let detail { log(.cleanupFallback, session: entry.id, outcome: detail) }
      // Deleted or changed meanwhile, it is left as it is.
      guard !quitting, let i = library.entries.firstIndex(where: { $0.id == entry.id }),
        library.entries[i].clean == entry.clean
      else { return }
      if !output.isEmpty { library.entries[i].clean = output }
      if let detail { library.entries[i].model = entry.model + " · " + CleanupEngine.says(detail) }
      library.entries[i].cleanSeconds = uptime - started
      save()
    }
  }
  /// The words are on their way to History by now, so nothing is lost if the add-on does not take
  /// them.
  private func handOver(_ words: String, _ listened: Listened, take: UUID, model: String) {
    let earlier = ear.sending, recognized = uptime
    ear.unsent += 1
    ear.sending = Task {
      await earlier?.value
      defer { ear.unsent -= 1 }
      @MainActor func note(_ text: String, _ icon: String) {
        held.append(HeldReceipt(text: text, icon: icon))
      }
      guard let turn = listened.turn else {
        if let said = listened.said { note(said, "clock") }
        return
      }
      let valid = listened.helper.commandMode
        ? turn > ear.lastCancelled && !quitting : turn == ear.turn && jobsOn != nil
      guard valid else {
        unheard(listened)
        return note(Self.keptInHistory, "clock")
      }
      let helper = listened.helper
      let result = await addOns?.job(words, helper, turn: turn) ?? .unreachable
      log(
        .delivery, session: take, seconds: uptime - recognized, model: model,
        outcome: result == .sent ? "job" : result == .tooLong ? "jobTooLong" : "jobUnreachable")
      switch result {
      case .sent: stillHearing(helper)
      case .tooLong:
        unheard(listened)
        note("That job is too long · words are in History", "text.badge.xmark")
      case .unreachable:
        note("\(helper.name) did not answer · words are in History", "exclamationmark.circle")
        if !helper.commandMode { stopJobs() }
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
      guard chord.key != nil || self.helper?.commandMode == true else {
        self.message = "Add a letter or number to the modifiers."
        return
      }
      guard chord.key != nil || chord.mods.nonzeroBitCount >= 2 else {
        self.message = "Hold at least two modifiers or add a letter or number."
        return
      }
      guard JobShortcut.resolve(
        chosen: chord, bindings: self.keys.bindings, agent: self.agentShortcut,
        taken: Array(self.pressShortcuts.values) + [self.sendShortcut].compactMap { $0 }) == chord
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
