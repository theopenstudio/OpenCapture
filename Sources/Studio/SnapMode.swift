import AVFoundation
import AppKit
import DictationCore

/// Screen Snap: pick something on screen, and it is saved, copied and ready to use.
extension Studio {
  /// Something finished and its contents are on show in the widget.
  var showsResult: Bool {
    phase == .idle && !pasting && (!previewText.isEmpty || shownSnap != nil || shownPrompt != nil)
  }
  func clearResult() {
    previewText = ""
    offersDrafts = false
    shownSnap = nil
    shownPrompt = nil
    fullResult = false
    largeSnap = false
    adding = false
    addition = ""
    working = false
    changeID = nil
  }
  /// The Snap shortcut and button: start, give up picking, or take a picture during a video.
  func snap() {
    switch snapState {
    case .off: startSnap()
    case .picking: snapPicker?.cancel()
    case .filming: if takesPictures { capture(.screen) } else { pictureWhileFilming() }
    case .taking, .saving: break
    }
  }
  /// A record key went down. Only a hold that began this video may end it when it is let go.
  func recordPressed(face: Bool) {
    heldFilm = nil
    if snapState == .off || snapState == .picking { filmPressed = uptime }
    let before = filmID, asked = askingToRecord
    record(face: face ? true : nil)
    if snapState == .filming, filmID != before { heldFilm = filmID }
    if askingToRecord, !asked { heldQuestion = true }
    if filmID == before { filmPressed = nil }
  }
  /// What happened to the record key that is being held.
  func recordHeld(_ effect: RecordHold.Effect) {
    if heldQuestion {
      // macOS is still asking for the camera. Nobody is holding any more, so nothing starts later.
      heldQuestion = false
      if effect != .lock { askingToRecord = false }
      return
    }
    guard let held = heldFilm else { return }
    heldFilm = nil
    guard held == filmID, snapState == .filming else { return }
    switch effect {
    case .finish: if !snapAsks { finishSnap() }
    case .cancel: cancelSnap()
    case .lock:
      let keys = pressShortcuts[filmsFace && faceAsked == true ? .recordFace : .record]
      let how = keys.map { "Locked · \($0.label) finishes" } ?? "Locked"
      if speaking { note(how) } else { pictureNote(how, icon: "lock") }
    }
  }
  /// The record keys: the display under the pointer at once, and again to finish. In a recording of
  /// your voice they add the screen, and while the screen is on they finish all of it. Only the eyes
  /// in the pill take the screen away alone. Nil follows the saved camera setting; true is the
  /// explicit face shortcut and leaves that setting alone.
  func record(face: Bool? = nil) {
    // What Finish in the pill does.
    if speaking, eyesOpen { return act(.toggle) }
    switch snapState {
    case .filming: return finishSnap()
    case .saving where speaking: return openEyes(Eyes(face: face))
    case .taking, .saving: return
    case .off, .picking: break
    }
    if waitForWriting({ [weak self] in self?.record(face: face) }) { return }
    guard phase == .idle || speaking, !pasting, !askingToRecord, !quitting else { return }
    stopLearning()
    if snapState == .picking {
      closePicker()
      followPointer()
    }
    guard speaking || mayCapture() else { return }
    guard face == true, !speaking || screenAllowed(), cameraAccess() == .notDetermined else { return recordScreen(face: face) }
    // Ask before the video starts, or its first seconds would have no face.
    let session = speaking, id = sessionID
    let question = UUID()
    askingToRecord = true
    cameraQuestion = question
    Task {
      _ = await askCamera()
      // Let go of meanwhile, or asked again.
      guard askingToRecord, cameraQuestion == question else { return }
      askingToRecord = false
      let holding = heldQuestion
      heldQuestion = false
      // Without the camera it records the screen alone, and says so.
      guard !quitting, speaking == session, !session || sessionID == id, snapState == .off
      else { return }
      // The time it took to answer is not the app's.
      filmPressed = uptime
      recordScreen(face: true)
      if holding, snapState == .filming { heldFilm = filmID }
    }
  }
  private func recordScreen(face: Bool?) {
    if speaking { return openEyes(Eyes(face: face)) }
    guard phase == .idle, !pasting else { return }
    clearForCapture()
    guard let screen = pointerScreen() else { return toast("No display to capture", "video.slash") }
    film(.screen(screen), face: face, follows: true, asks: true)
  }
  /// Without Screen Recording it says so and opens that permission.
  private func mayCapture() -> Bool {
    if screenAllowed() { return true }
    if takesPictures {
      note("Pictures and videos need Screen Recording", seconds: 8)
    } else {
      toast("Allow Screen Recording, then snap again", "rectangle.dashed.badge.record")
    }
    permissions("Screen Recording")
    return false
  }
  /// The widget gets out of the way. A session keeps what it shows.
  private func clearForCapture() {
    if !takesPictures {
      dismissReceipt()
      foldShelf()
      putNoteAway()
    }
    widgetHovered = false
    closeTray()
  }
  /// During a hands-free Magic Capture it becomes part of that. See Session.swift.
  /// It always opens on a picture, so the same keys always do the same.
  func startSnap(video: Bool = false) {
    if !takesPictures, waitForWriting({ [weak self] in self?.startSnap(video: video) }) { return }
    guard phase == .idle || takesPictures, !pasting, let snapPicker else { return }
    stopLearning()
    guard mayCapture() else { return }
    clearForCapture()
    pickingVideo = video
    snapState = .picking
    followPointer()
    onHUD(true)
    snapPicker.offer(video: video, camera: library.preferences.snapFace == true) {
      [weak self] video, camera in self?.pickerChanged(video: video, camera: camera)
    }
    snapPicker.pick { [weak self] choice in self?.picked(choice) }
  }
  private func picked(_ choice: SnapChoice?) {
    guard snapState == .picking else { return }
    guard let choice else {
      snapState = .off
      followPointer()
      onHUD(true)
      return
    }
    if takesPictures {
      snapState = .off
      followPointer()
      return choice.video ? film(choice.target) : takeForSession(choice.target)
    }
    if choice.video { film(choice.target) } else { take(choice.target) }
  }
  private func take(_ target: SnapTarget) {
    snapState = .taking
    onHUD(true)
    Task {
      do {
        let picture = snapPicture, hidden = ownWindows()
        let image = try await screenAnswer(within: screenLimit) {
          try await picture(target, hidden)
        }
        land(try snaps.add(image))
        clearSoon()
      } catch { snapFailed(error) }
    }
  }
  /// A picture of the display under the pointer while a video records. The video goes on.
  func pictureWhileFilming() {
    guard snapState == .filming, mayCapture() else { return }
    guard let screen = pointerScreen() else { return pictureNote("No display to capture") }
    let take = snapPicture, hidden = ownWindows() + trail.windows, limit = screenLimit, id = UUID()
    // 1 is left for the video itself, should it go on as a recording of your voice.
    let number = max(captured.last?.number ?? 1, speaking ? lastNumber : 1) + 1, video = recordings
    captured.append(Captured(number: number, kind: .screen, start: Double(snapSeconds)))
    onHUD(true)
    filmNumbers[id] = number
    filmPictures[id] = Task {
      defer { (filmPictures[id], filmNumbers[id]) = (nil, nil) }
      do {
        let image = try await screenAnswer(within: limit) { try await take(.screen(screen), hidden) }
        let snap = try snaps.add(image)
        log(.snapTaken, outcome: snap.kind.rawValue)
        if video == recordings, let at = captured.firstIndex(where: { $0.number == number }) {
          captured[at].url = snap.url
          onHUD(true)
        }
        pictureNote(sayWhere(snap) ?? "Picture saved")
        if tourShowing { practiceSnapped(snaps.thumbnail(snap)) }
        return snap.url
      } catch {
        log(.snapFailed, errorCode: (error as NSError).code)
        message = error.localizedDescription
        if video == recordings { captured.removeAll { $0.number == number } }
        pictureNote("Couldn't save the picture")
        return nil
      }
    }
  }
  /// Over the pill while the video runs. After it, only trouble is still worth saying.
  func pictureNote(_ text: String, icon: String = "photo") {
    if snapState == .filming {
      filmNote = text
      filmNoteIcon = icon
      filmNoteUntil = uptime + 3
      onHUD(true)
    } else if text != "Picture saved", speaking {
      note(text)
    } else if text != "Picture saved", snapState == .off, phase == .idle, !showsResult {
      toast(text, "exclamationmark.circle")
    }
  }
  /// The line is in a video. In a session it belongs to the prompt instead.
  var hiddenInFilm: [CGWindowID] { ownWindows() + (phase == .idle ? [] : trail.windows) }
  /// `follows` goes along when the pointer moves to another display. `asks` offers an area or a window
  /// in the first seconds.
  func film(_ target: SnapTarget, face: Bool? = nil, follows: Bool = false, asks: Bool = false) {
    guard let snapFilm else { return snapFailed(Issue("Video is not available.")) }
    let session = speaking
    if session {
      sessionFilmStarted(target)
    } else {
      // A video of its own counts and keeps what is pictured while it runs.
      recordings += 1
      lastTake = []
      captured = []
      picked = []
      largeCapture = nil
      sessionNote = nil
      closeTray()
    }
    // Asking for your face with the shortcut counts over an earlier click.
    if face == true { faceKept = nil }
    filmed = Eyes(target: target, face: face, follows: follows)
    highlight.oneWindow = false
    if case .window = target { highlight.oneWindow = true }
    faceAsked = face
    filmsFace = keptFace ?? face ?? (library.preferences.snapFace == true)
    faceLost = []
    faceChange += 1
    faceJoin = nil
    faceArea = filmsFace ? faceRect(target) : nil
    previewNear = false
    faceNote = nil
    faceCame = false
    filmID = UUID()
    filmDisplay = nil
    if follows, screens().count > 1, let number = target.screen.number {
      filmDisplay = DisplayFollower(on: number)
    }
    let pressed = filmPressed ?? uptime
    areaMissed = false
    snapState = .filming
    tourFilms()
    // The tour has its own words on the screen.
    if asks, follows, !tourShowing { askArea(on: target.screen) }
    let narrows = asksArea
    syncPreview()
    showFace()
    snapStarted = uptime
    filmSound = snapSound
    startNotes(target)
    snapSeconds = 0
    // The wave of a session shows its own microphone, which goes on.
    if !session {
      meter.reset()
      startVoice()
    }
    onHUD(true)
    Task {
      do {
        let url = try snaps.newFile(.video)
        snapFile = url
        snapFilm.use(faceOverlay())
        // So that you can join it later, with the button in the recording bar.
        snapFilm.mayShowFace(faceFeed)
        if session { snapFilm.writeSafely() }
        if filmDisplay != nil { snapFilm.mayMove() }
        if narrows { snapFilm.mayNarrow() }
        snapFilm.timed { [weak self] in self?.filmBegan($0, pressed: pressed) }
        try await snapFilm.start(
          target, to: url, sound: filmSound, hidden: hiddenInFilm,
          level: { [weak self] in if self?.phase == .idle { self?.meter.add($0) } },
          failed: { [weak self] in self?.filmingStopped($0) })
        snapStarted = uptime
        snapFilmRunning = true
        syncAreaSwitch()
        // Clicked while it was starting.
        if filmsFace != faceGiven, snapState == .filming { tellFilm(filmsFace) }
        followPointer()
        if session { keepRecord() }
        // Finish may have been pressed while it was starting.
        if snapState == .saving { await saveFilm() }
      } catch { snapFailed(error) }
      onMenu()
    }
  }
  /// The video goes to the display the pointer has settled on.
  func followDisplay() {
    guard snapFilmRunning, snapState == .filming, displayMove == nil, !faceHeld, narrowing == nil,
      !asksArea || areaLayer?.isPressed != true,
      filmDisplay != nil, let snapFilm, let screen = pointerScreen(),
      filmDisplay?.see(screen.number, at: uptime) == true
    else { return }
    let film = filmID, asked = uptime
    displayMove = Task {
      defer { displayMove = nil }
      do {
        try await snapFilm.move(to: screen, hidden: hiddenInFilm)
        guard filmID == film, snapState == .filming else { return }
        log(.filmMoved, seconds: uptime - asked)
        notesFilm(.screen(screen))
        filmed?.target = .screen(screen)
        syncGlow()
        // The offer comes along. Something may have been chosen while macOS was changing over.
        if asksArea { askArea(on: screen) }
        guard filmsFace else { return }
        faceArea = faceRect(.screen(screen))
        showFace()
      } catch {
        // Better one display than a broken video.
        guard filmID == film, snapState == .filming else { return }
        filmDisplay = nil
        log(.filmMoved, errorCode: (error as NSError).code)
        pictureNote("Still recording the other display", icon: "display")
      }
    }
  }
  private func filmBegan(_ timing: FilmTiming, pressed: Double) {
    func since(_ time: Double) -> Int { Int(((time - pressed) * 1000).rounded()) }
    filmZero = timing.picture
    log(
      .filmStarted, seconds: timing.picture - pressed, outcome: filmsFace ? "face" : "screen",
      steps: .init(asked: since(timing.asked), found: since(timing.found)))
  }
  /// `adding` opens the prompt field as soon as the video is saved.
  func finishSnap(adding: Bool = false) {
    guard snapState == .filming else { return }
    addAfterSnap = adding
    endQuestion()
    endVoice()
    snapState = .saving
    syncPreview()
    if snapFilmRunning { Task { await saveFilm() } }
  }
  /// Asks first, unless there is hardly anything to lose. The video goes on until the answer.
  func cancelSnap() {
    guard snapState == .filming, !snapAsks else { return }
    guard let snapStarted, CancelCountdown.applies(to: uptime - snapStarted) else { return dropSnap() }
    snapCountdown = CancelCountdown(at: uptime)
    cancelFraction = 0
    snapAsks = true
    onHUD(true)
  }
  private func endQuestion() {
    snapCountdown = nil
    snapAsks = false
  }
  func keepFilming() {
    endQuestion()
    onHUD(true)
  }
  func draftSnap() {
    guard snapState == .filming else { return }
    snapFate = .draft
    finishSnap()
  }
  /// It goes to the Trash and can come back.
  func dropSnap() {
    guard snapState == .filming else { return }
    snapFate = .toss
    finishSnap()
  }
  private func saveFilm() async {
    // What was chosen just before is still what they get.
    await narrowing?.value
    guard let url = snapFile else { return }
    let seconds = snapStarted.map { uptime - $0 } ?? 0
    filmSeconds = seconds
    do {
      try await snapFilm?.stop()
      keepNotes(url)
      // Before `endSnap`, which throws away the voice beside a video that has it.
      let spoken = snapFate != .toss ? await lacksVoice(url) && rescueVoice() : false
      if snapFate == .draft {
        let draft = Draft(kind: .video, reason: .cancelled, seconds: seconds)
        if (try? drafts.add(draft, moving: url)) != nil {
          videoEnded(nil)
          endSnap()
          sessionFilmEnded(nil, seconds: 0, failed: false)
          snaps.reload()
          log(.drafted, outcome: draft.reason.rawValue)
          toast(Self.drafted, "tray.and.arrow.down")
          return offerDrafts()
        }
        // Better an unwanted snap than no video.
      }
      // One that is being tossed stays where it was recorded.
      let file = snapFate == .toss ? url : await snaps.place(url, .video)
      let snap = try snaps.added(file)
      if snapFate == .toss {
        videoEnded(nil)
        endSnap()
        tossSnap(snap)
        sessionFilmEnded(nil, seconds: 0, failed: false)
      } else {
        land(snap)
        if spoken {
          toast("This video has no sound · your voice is in Drafts", "exclamationmark.circle")
          offerDrafts()
        }
      }
    } catch { snapFailed(error) }
  }
  /// It should have your voice, and there is no sound in the file at all.
  private func lacksVoice(_ url: URL) async -> Bool {
    guard filmVoice != nil,
      let tracks = try? await AVURLAsset(url: url).loadTracks(withMediaType: .audio)
    else { return false }
    return tracks.isEmpty
  }
  /// macOS ended the recording. What it wrote so far is still worth keeping.
  private func filmingStopped(_ error: Error) {
    guard snapState == .filming else { return }
    message = error.localizedDescription
    finishSnap()
    if speaking { note("The screen stopped. Your voice goes on.", seconds: 6) }
  }
  private func snapFailed(_ error: Error) {
    log(.snapFailed, errorCode: (error as NSError).code)
    message = error.localizedDescription
    let session = sessionFilm != nil, tossed = snapFate == .toss, saved = !session && rescueVoice()
    videoEnded(nil)
    endSnap()
    snaps.reload()
    if session { return sessionFilmEnded(nil, seconds: 0, failed: !tossed) }
    if saved {
      toast("The video failed · your voice is in Drafts", "exclamationmark.circle")
      return offerDrafts()
    }
    toast("Couldn't snap the screen", "exclamationmark.circle")
  }
  private func endSnap() {
    dropVoice()
    filmed = nil
    snapState = .off
    previewWait?.cancel()
    previewNear = false
    syncPreview()
    heldFilm = nil
    filmPressed = nil
    filmDisplay = nil
    faceHeld = false
    snapFile = nil
    unwatchClicks()
    pointerLog = nil
    filmZero = nil
    snapStarted = nil
    snapFilmRunning = false
    tourFilmStep = nil
    addAfterSnap = false
    snapFate = .keep
    filmsFace = false
    faceAsked = nil
    faceNote = nil
    filmNote = nil
    faceArea = nil
    pickingVideo = false
    endQuestion()
    snapSeconds = 0
    if sessionFilm == nil { meter.reset() }
    clearSoon()
    onMenu()
  }
  private func land(_ snap: Snap) {
    // A very short one can be over before the camera has shown anything.
    let add = addAfterSnap, faceless = faceNote != nil || filmsFace && !faceCame
    let seconds = filmSeconds, practiced = tourFilmStep, missed = areaMissed
    if snap.kind == .video { videoEnded(snap.url) }
    endSnap()
    log(.snapTaken, outcome: snap.kind.rawValue)
    // Its session has it now, or the Drive when that ended without it.
    if sessionFilm != nil { return sessionFilmEnded(snap, seconds: seconds) }
    let paste = library.preferences.snapPaste ?? .off
    // One that is pasted by itself is on the clipboard only until it has arrived.
    let mine = paste == .off ? nil : ClipboardLoan.before(promptBoard)
    let copied = put(snap), ours = promptBoard.changeCount
    let title = missed ? (copied ? "Copied" : "Saved") + " · the whole screen" : copied ? "Copied to clipboard" : "Saved"
    let alone = (copied ? "Copied" : "Saved") + " · without your camera"
    show(snap, sayWhere(snap) ?? (faceless ? alone : title))
    if add { return addWords() }
    // What was filmed in the tour is not pasted, and does not count for a later step.
    if let practiced {
      if tourShowing, tour?.step == practiced, tour?.worked == false {
        practiceSnapped(snaps.thumbnail(snap))
      }
      return
    }
    if tourShowing { return practiceSnapped(snaps.thumbnail(snap)) }
    guard paste != .off, !quitting else { return }
    Task {
      await keysReleased()
      guard shownSnap?.id == snap.id, let target = await waitForTarget() else { return }
      // Something copied since the snap is the person's, so that comes back.
      let before = promptBoard.changeCount == ours ? mine : ClipboardSnapshot(promptBoard)
      if paste == .path || PasteStyle.of(target.bundle) == .paths {
        guard await PromptPaste.run(
          [.text(snap.url.path)], style: .paths, files: [:], target: target, board: promptBoard, before: before)
        else { return }
        if shownSnap?.id == snap.id { receipt = "Pasted" }
      } else {
        guard target.isCurrent() else { return }
        if promptBoard.changeCount != ours { put(snap) }
        let owned = promptBoard.changeCount
        target.paste()
        if shownSnap?.id == snap.id { receipt = "Pasted" }
        await snapRead()
        if promptBoard.changeCount == owned { before?.restore(to: promptBoard) }
      }
    }
  }
  /// Nil when it went where it was meant to. Otherwise the words for the card.
  func sayWhere(_ snap: Snap) -> String? {
    guard let missed = snaps.missed else { return nil }
    let wanted = (missed.path as NSString).abbreviatingWithTildeInPath
    let saved = (snap.url.path as NSString).abbreviatingWithTildeInPath
    message = "Couldn't save to \(wanted). The snap is at \(saved)."
    return "Folder unavailable · saved in Snaps"
  }
  func waitForTarget() async -> PromptTarget? {
    if releaseNoteKeyboard() { try? await Task.sleep(nanoseconds: 50_000_000) }
    for attempt in 0..<4 {
      if attempt > 0 { try? await Task.sleep(nanoseconds: 100_000_000) }
      if let target = promptTarget() { return target }
    }
    return nil
  }
  /// Shows a snap in the widget with everything that can be done to it.
  func show(_ snap: Snap, _ title: String) {
    clearResult()
    receipt = title
    shownSnap = snap
    forgetUndo()
    if snap.kind == .video { filmWords.want([snap.url]) }
    startCountdown(8)
  }
  func startCountdown(_ seconds: Double) {
    previewFraction = 1
    receiptSpan = seconds
    receiptUntil = uptime + seconds
    onHUD(true)
    onMenu()
  }
  /// The file and, for a picture, the pixels, so both editors and chats accept it.
  @discardableResult private func put(_ snap: Snap) -> Bool {
    let item = NSPasteboardItem()
    item.setString(snap.url.absoluteString, forType: .fileURL)
    if snap.kind == .picture, let png = try? Data(contentsOf: snap.url) {
      item.setData(png, forType: .png)
    }
    promptBoard.clearContents()
    return promptBoard.writeObjects([item])
  }
  @discardableResult func copySnap(_ snap: Snap) -> Bool {
    let done = put(snap)
    say(done ? "Copied" : "Could not copy", snap)
    return done
  }
  @discardableResult func copyPath(_ snap: Snap) -> Bool {
    promptBoard.clearContents()
    let done = promptBoard.setString(snap.url.path, forType: .string)
    say(done ? "Path copied" : "Could not copy", snap)
    return done
  }
  @discardableResult func copyWords(_ snap: Snap, timed: Bool = false) -> Bool {
    guard let text = words(snap, timed: timed) else { return false }
    promptBoard.clearContents()
    let done = promptBoard.setString(text, forType: .string)
    say(done ? "Words copied" : "Could not copy", snap)
    return done
  }
  /// Keeps the snap on show. From the camera shelf or the menu bar there is nothing to update.
  private func say(_ text: String, _ snap: Snap) {
    guard shownSnap?.id == snap.id else { return }
    receipt = text
    startCountdown(receiptSpan)
  }
  func pinSnap(_ snap: Snap, _ on: Bool) {
    snaps.pin(snap, on)
    guard shownSnap?.id == snap.id else { return }
    shownSnap = snaps.snaps.first { $0.id == snap.id }
    say(on ? "Pinned" : "Unpinned", snap)
  }
  func pinPrompt(_ id: UUID, _ on: Bool) {
    do {
      try prompts.pin(id, on)
      dataRevision += 1
    } catch { message = "Couldn't change the pin. " + error.localizedDescription }
  }
  func tossSnap(_ snap: Snap) {
    do {
      try snaps.toss(snap)
      if shownSnap?.id == snap.id { clearResult() }
      // Another result stays on show, with what was typed in it.
      guard phase == .idle, snapState == .off, !showsResult else { return }
      toast(Self.tossed, "trash")
      receiptUntil = uptime + 5
    } catch {
      message = error.localizedDescription
      toast("Could not move it to the Trash", "exclamationmark.circle")
    }
  }
  func undoToss() {
    guard let snap = snaps.tossed?.snap, snaps.undoToss() else {
      toast("It is no longer in the Trash", "trash")
      return
    }
    guard !adding else { return }
    show(snaps.snaps.first { $0.id == snap.id } ?? snap, "Back again")
  }
  static let tossed = "Moved to Trash"
  func revealSnap(_ snap: Snap?) {
    if let snap { return NSWorkspace.shared.activateFileViewerSelecting([snap.url]) }
    var folder = snaps.folder(.picture)
    if !SnapStore.isFolder(folder) { folder = snaps.root }
    if folder == snaps.root {
      try? Files.fm.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    NSWorkspace.shared.open(folder)
  }

  // MARK: Add a prompt

  /// Opens the field on the result. The countdown waits while it is open.
  func addWords() {
    guard showsResult, !working else { return }
    if shownPrompt != nil { return bringBack() }
    if shownSnap == nil, reshapeModel == nil {
      message = "Download a Gemma or Qwen model in Settings to change your words."
      return openFromWidget(.settings)
    }
    addition = ""
    adding = true
    onHUD(true)
  }
  func closeWords() {
    guard adding else { return }
    adding = false
    addition = ""
    startCountdown(receiptSpan)
  }
  func submitWords() {
    let words = addition.trimmingCharacters(in: .whitespacesAndNewlines)
    guard adding, !words.isEmpty else { return closeWords() }
    if let snap = shownSnap {
      // A snap with words is a prompt, so it takes the same road as Magic Capture.
      let shot = Shot(
        number: 1, url: snap.url, start: 0, end: 0, thumbnail: snaps.thumbnail(snap))
      if let shelf, !shelf.isEmpty { pastedShelf = shelf }
      // Shared, so clearing the prompt never deletes the snap itself.
      shelf = Shelf(text: words + " " + PromptText.marker(1), shots: [shot], shared: true)
      clearResult()
      receipt = ""
      pasteShelf(orOpen: true)
    } else {
      reshapeResult(words)
    }
  }
  private func reshapeResult(_ request: String) {
    guard let model = reshapeModel else { return }
    let text = previewText
    adding = false
    addition = ""
    working = true
    let change = UUID()
    changeID = change
    changes += 1
    onHUD(true)
    changeTask?.cancel()  // An earlier change nobody is waiting for any more.
    changeTask = Task {
      var changed: String?
      do {
        try await reshaper.prepare(model: model.url, runtime: runtime)
        changed = try await reshaper.reshape(text, request: request)
        log(.transformed)
      } catch {
        // Being stopped is not a failure.
        if !Task.isCancelled { log(.transformFailed, errorCode: (error as NSError).code) }
      }
      await releaseReshaper()
      // A new recording may have started meanwhile. It owns the widget now.
      guard changeID == change else { return }
      changeID = nil
      working = false
      guard phase == .idle, previewText == text else { return }
      if let changed, !changed.isEmpty, clipboard.put(changed) {
        previewText = changed
        receipt = "Changed and copied"
      } else {
        receipt = "Couldn't change it · kept as it was"
      }
      startCountdown(6)
    }
  }
  /// Cancel while words are being changed: the card and the clipboard keep what they had.
  func stopChange() {
    guard working else { return }
    changeTask?.cancel()
    changeTask = nil
    changeID = nil  // Whatever still arrives is not looked at.
    working = false
    receipt = "Stopped · kept as it was"
    startCountdown(6)
  }
}
