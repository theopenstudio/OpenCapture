import AppKit
import DictationCore

/// One thing captured while a recording that highlights runs: a circle, a picture or a video.
struct Captured: Identifiable, Equatable {
  enum Kind: Equatable {
    case circle, area, window, screen
    init(_ target: SnapTarget) {
      switch target {
      case .area: self = .area
      case .window: self = .window
      case .screen: self = .screen
      }
    }
    var name: String {
      switch self {
      case .circle: return "Circled"
      case .area: return "Area"
      case .window: return "Window"
      case .screen: return "Whole screen"
      }
    }
  }
  let number: Int
  /// A video can become an area or a window after it began.
  var kind: Kind
  var video = false
  /// Seconds into the recording.
  let start: Double
  /// How long a video is.
  var length = 0.0
  /// Nil until the picture is there, or while the video is being recorded.
  var url: URL?
  var id: Int { number }
  var name: String { video ? "Video, " + Self.clock(length) : kind.name }
  static func clock(_ seconds: Double) -> String {
    let whole = Int(seconds)
    return String(format: "%d:%02d", whole / 60, whole % 60)
  }
}

/// The video a session is recording. It outlives the session, so whoever waits for it always gets it.
@MainActor final class SessionFilm {
  let number: Int, session: UUID, start: Double
  private var shot: Shot?, ended = false
  init(number: Int, session: UUID, start: Double) {
    (self.number, self.session, self.start) = (number, session, start)
  }
  func end(_ shot: Shot?) { (self.shot, ended) = (shot, true) }
  /// Goes on waiting when its task is cancelled: the video still has to arrive.
  func result() async -> Shot? {
    while !ended {
      await withCheckedContinuation { done in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { done.resume() }
      }
    }
    return shot
  }
}

/// A hands-free recording that highlights is a session: it keeps listening while you circle things, take
/// pictures and record videos. Everything is saved the moment it is made, and becomes part of the
/// prompt when the session ends.
extension Studio {
  /// A recording runs that a picture can join: held or hands-free, also while it is paused.
  var takesPictures: Bool {
    !cancelling && !takesNote && (phase == .recording || phase == .paused)
  }
  /// The camera button and the two taps: a picture of the display under the pointer.
  func quickPicture() {
    if takesPictures { capture(.screen) } else if snapState == .filming { pictureWhileFilming() }
  }
  /// Hands-free and running, also while it is paused.
  var inSession: Bool {
    agentTake && recordingLocked && !cancelling && (phase == .recording || phase == .paused)
  }
  func startSession() {
    sessionID = UUID()
    captured = []
    picked = []
    dropped = []
    largeCapture = nil
    sessionNote = nil
    closeTray()
    eyesWaiting = nil
  }
  /// The working space goes. What was captured is in the prompt, the Drive or the draft.
  func endSession() {
    // The sound may have moved on already, so its place is remembered.
    if let recorded { TakeRecord.remove(beside: recorded) }
    recorded = nil
    startSession()
  }
  /// Every way a take can end comes past here first, so picking stops and a video is saved.
  func settleSession(keeping: Bool = false) {
    (highlight.byAgent, highlight.whole) = (false, false)
    eyesWaiting = nil
    guard agentTake || phase == .recording || phase == .paused else { return }
    if snapState == .picking { snapPicker?.cancel() }
    if snapState == .filming { finishSnap() }
    tellCaptures(keeping: keeping)
    guard agentTake else { return }
    // Nothing was circled or taken, so these are ordinary words.
    if !hasCaptures { endAgentTake(keepingPictures: false) }
  }
  func followSession() {
    if filmNote != nil, uptime >= filmNoteUntil {
      filmNote = nil
      onHUD(true)
    }
    if sessionNote != nil, uptime >= sessionNoteUntil { sessionNote = nil }
  }
  func note(_ text: String, seconds: Double = 4) {
    sessionNote = text
    sessionNoteUntil = uptime + seconds
  }

  // MARK: Capture

  /// A shortcut or a button. The same video key again finishes the video. A button is under the
  /// pointer itself, so there the window still has to be pointed at.
  func capture(
    _ pick: SessionShortcut.Pick, video: Bool = false, byButton: Bool = false, face: Bool? = nil
  ) {
    guard speaking, !takesNote else { return }
    if video, pick == .screen { return toggleEyes(Eyes(face: face)) }
    guard snapState != .picking, snapState != .saving else { return }
    if snapState == .filming {
      if video { return closeEyes() }
      guard pick != .area else { return note("Finish the video to pick an area") }
    }
    guard screenAllowed() else {
      note("Pictures and videos need Screen Recording", seconds: 8)
      return permissions("Screen Recording")
    }
    guard let screen = pointerScreen() else { return note("No display to capture") }
    switch pick {
    case .screen: got(.screen(screen), video: video, face: face)
    case .window:
      if !byButton, let window = pointerWindow() { return got(.window(window.id, screen), video: video) }
      if snapState == .filming { return note("Finish the video to pick a window") }
      startSnap(video: video)
    case .area: startSnap(video: video)
    }
  }
  private func got(_ target: SnapTarget, video: Bool, face: Bool? = nil) {
    var follows = false
    if case .screen = target { follows = true }
    if video { film(target, face: face, follows: follows) } else { takeForSession(target) }
  }

  /// Saved like any other snap, so it is in the Drive whatever happens to the session. Another one
  /// can be taken while macOS is still working on this one.
  func takeForSession(_ target: SnapTarget) {
    let number = lastNumber + 1, start = recorder.elapsed, session = sessionID
    lastNumber = number
    captured.append(Captured(number: number, kind: .init(target), start: start))
    // With the first one it is a prompt.
    followHighlight()
    onHUD(true)
    let take = snapPicture, hidden = ownWindows() + trail.windows, limit = screenLimit
    pictures.append(
      Task {
        do {
          let image = try await screenAnswer(within: limit) { try await take(target, hidden) }
          let snap = try self.snaps.add(image)
          self.log(.snapTaken, outcome: snap.kind.rawValue)
          let shot = Shot(
            number: number, url: snap.url, start: start, end: start,
            thumbnail: self.snaps.thumbnail(snap))
          self.arrived(shot, in: session)
          if session == self.sessionID, let missed = self.sayWhere(snap) { self.note(missed) }
          return shot
        } catch {
          self.log(.snapFailed, errorCode: (error as NSError).code)
          self.missing(number, in: session)
          return nil
        }
      })
  }
  /// The film that was just started is number so and so of this session.
  func sessionFilmStarted(_ target: SnapTarget, at time: Double? = nil) {
    let number = lastNumber + 1, start = time ?? recorder.elapsed, session = sessionID
    lastNumber = number
    captured.append(Captured(number: number, kind: .init(target), video: true, start: start))
    let film = SessionFilm(number: number, session: session, start: start)
    sessionFilm = film
    pictures.append(Task { await film.result() })
    followHighlight()
  }
  /// The pictures taken while a video of its own ran join the recording it became.
  func adopt(_ taken: [Captured]) {
    let session = sessionID
    for item in taken {
      captured.append(item)
      lastNumber = max(lastNumber, item.number)
      let running = filmNumbers.first { $0.value == item.number }.flatMap { filmPictures[$0.key] }
      pictures.append(Task {
        var url = item.url
        if url == nil { url = await running?.value }
        guard let url else { return nil }
        let shot = Shot(number: item.number, url: url, start: item.start, end: item.start)
        arrived(shot, in: session)
        return shot
      })
    }
    followHighlight()
    keepRecord()
  }
  /// Without a snap it failed, or the person cancelled it. Always called, because the session waits
  /// for it.
  func sessionFilmEnded(_ snap: Snap?, seconds: Double, failed: Bool = true) {
    guard let film = sessionFilm else { return }
    if let snap {
      let shot = Shot(number: film.number, url: snap.url, start: film.start, end: film.start)
      film.end(shot)
      if film.session == sessionID, let at = captured.firstIndex(where: { $0.number == film.number }) {
        captured[at].length = seconds
      }
      arrived(shot, in: film.session)
      if film.session == sessionID, let missed = sayWhere(snap) { note(missed) }
    } else {
      film.end(nil)
      missing(film.number, in: film.session, failed: failed)
    }
    sessionFilm = nil
    if film.session == sessionID {
      // Nothing is left of it, so the next part is the first again.
      if captured.isEmpty, dropped.isEmpty { lastNumber = 0 }
      keepRecord()
    }
    onHUD(true)
    startWaiting()
  }
  func arrived(_ shot: Shot, in session: UUID) {
    guard session == sessionID, let at = captured.firstIndex(where: { $0.number == shot.number })
    else { return }
    captured[at].url = shot.url
    keepRecord()
    onHUD(true)
  }
  func missing(_ number: Int, in session: UUID, failed: Bool = true) {
    guard session == sessionID, captured.contains(where: { $0.number == number }) else { return }
    let video = captured.contains { $0.number == number && $0.video }
    captured.removeAll { $0.number == number }
    // Without anything else in it these are ordinary words again.
    followHighlight()
    if speaking, failed {
      note(video ? "The screen could not be recorded. Your voice goes on." : "macOS did not give this one. Try again.")
    }
    onHUD(true)
  }
  /// What a crash would need to put the session back together.
  func keepRecord() {
    guard let file, phase != .idle else { return }
    if captured.isEmpty, sessionFilm?.session != sessionID {
      TakeRecord.remove(beside: file)
      recorded = nil
      return
    }
    var pictures = captured.compactMap { item in
      item.url.map { Draft.Picture(number: item.number, start: item.start, end: item.start, file: $0.path) }
    }
    if let film = sessionFilm, film.session == sessionID, let url = snapFile {
      pictures.append(.init(number: film.number, start: film.start, end: film.start, file: url.path))
    }
    // Numbered as the prompt would number them, with every time each one was circled.
    pictures = pictures.map { picture in
      var next = picture
      next.number = circleSpots.number(picture.number)
      next.again = circleSpots.mentions[picture.number]
      return next
    }
    TakeRecord(app: capturedApp, bundle: capturedBundle, folder: takeFolder?.path, pictures: pictures)
      .write(beside: file)
    recorded = file
  }

  // MARK: The working space

  func pick(_ number: Int) {
    if picked.contains(number) { picked.remove(number) } else { picked.insert(number) }
  }
  /// The chosen ones in the order they were made, or all of them when none is chosen.
  var pickedFiles: [URL] {
    let ready = captured.filter { $0.url != nil }
    let chosen = ready.filter { picked.contains($0.number) }
    return (chosen.isEmpty ? ready : chosen).compactMap(\.url)
  }
  /// What a drag that begins on this one takes along.
  func dragged(_ number: Int) -> [URL] {
    if picked.contains(number) { return pickedFiles }
    return captured.first { $0.number == number }?.url.map { [$0] } ?? []
  }
  @discardableResult func copyCaptured(_ files: [URL]) -> Bool {
    guard !files.isEmpty else { return false }
    let items = files.map { file in
      let item = NSPasteboardItem()
      item.setString(file.absoluteString, forType: .fileURL)
      // One picture also goes as a picture, for editors that know nothing of files.
      if files.count == 1, file.pathExtension.lowercased() == "png", let png = try? Data(contentsOf: file) {
        item.setData(png, forType: .png)
      }
      return item
    }
    promptBoard.clearContents()
    let done = promptBoard.writeObjects(items)
    note(!done ? "Could not copy" : files.count == 1 ? "Copied" : "Copied \(files.count)")
    return done
  }
  /// Pastes into the app in front while the recording goes on.
  func pasteCaptured() {
    let files = pickedFiles
    guard takesPictures || snapState == .filming, !files.isEmpty, !sessionPasting else { return }
    // In the tour nothing goes into another app.
    if tourShowing { return note("Not pasted during the tour") }
    sessionPasting = true
    let session = sessionID
    Task {
      defer { sessionPasting = false }
      while delivering { try? await Task.sleep(nanoseconds: 30_000_000) }
      await keysReleased()
      guard let target = await waitForTarget() else {
        if session == sessionID { note("Click in a text box first") }
        return
      }
      let style = pasteStyle(target.bundle)
      forgetUndo()
      let done = await PromptPaste.run(
        style.steps(files: files.map(\.path)), style: style,
        files: Dictionary(uniqueKeysWithValues: files.enumerated().map { ($0, $1) }), target: target,
        board: promptBoard)
      guard session == sessionID else { return }
      if done { picked = [] }
      note(!done ? "Paste stopped" : files.count == 1 ? "Pasted" : "Pasted \(files.count)")
    }
  }
  /// Out of the session and its prompt, and to the Trash, where it can be taken back. Says where
  /// it went there.
  @discardableResult func dropCaptured(_ number: Int) -> URL? {
    guard let item = captured.first(where: { $0.number == number }), let url = item.url else { return nil }
    let place: URL
    do {
      if let snap = snaps.snaps.first(where: { $0.id == url.path }) {
        try snaps.toss(snap)
        place = snaps.tossed?.trash ?? url
      } else {
        place = try snaps.trash(url)
      }
    } catch {
      message = error.localizedDescription
      note("Could not move it to the Trash")
      return nil
    }
    note(item.kind == .circle ? "Removed" : Self.tossed)
    dropped.insert(number)
    picked.remove(number)
    captured.removeAll { $0.number == number }
    if item.kind == .circle { circles = max(0, circles - 1) }
    if largeCapture == number { largeCapture = nil }
    keepRecord()
    onHUD(true)
    return place
  }
}
