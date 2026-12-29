import AppKit
import AVFoundation

/// What the bubble on screen is asked to show.
struct FaceBubbleShows {
  let preview: CALayer
  /// Where it may be, in macOS's own places.
  let bounds: CGRect
  let spot: FaceSpot
  /// While picking it only shows that the camera is on, and lets clicks through.
  let picking: Bool
  /// `done` when it was let go, which is when the place is remembered.
  let moved: @MainActor (FaceSpot, _ done: Bool) -> Void
}

/// Your face in screen videos. The camera is on only while such a video is set up or recorded.
extension Studio {
  static let faceless = "Recording without your camera"

  private var wantsFace: Bool {
    guard !quitting else { return false }
    let always = library.preferences.snapFace == true
    return snapState == .picking && pickingVideo && always
      || snapState == .filming && filmsFace
  }

  /// Turns the camera and the bubble on or off to fit what is happening now.
  func syncFace() {
    guard wantsFace, cameraAccess() == .authorized, let faceSource else { return stopFace() }
    guard faceRun == nil else { return }
    let run = UUID(), feed = faceFeed, lost = faceLost
    feed.clear()
    feed.spot = library.preferences.snapFaceSpot ?? .standard
    faceRun = (
      run,
      Task { [weak self] in
        // Already given up on before it began. Starting now would leave the camera on.
        guard self?.faceRun?.id == run else { return false }
        do { try await faceSource.start(into: feed, without: lost) } catch {
          // Given up on, not failed.
          guard let self, faceRun?.id == run else { return false }
          faceRun = nil
          return false
        }
        guard let self, faceRun?.id == run else { return false }
        showFace()
        return true
      })
  }

  /// Another camera was chosen. A video that is recording switches to it.
  func restartFace(to camera: String? = nil) {
    faceLost = []
    guard faceRun != nil, snapState == .picking || snapState == .filming && filmsFace else { return }
    // It is the one in use already.
    if let camera, faceSource?.camera == camera { return }
    stopFace()
    guard snapState == .filming else { return syncFace() }
    // The old picture goes at once, so the screen keeps the pace until the new one is there.
    faceFeed.clear()
    startFace(asked: uptime)
    onHUD(true)
  }

  private func stopFace() {
    guard faceRun != nil else { return }
    faceRun = nil
    // The last picture stays in the feed for the frames still on their way to the file.
    faceSource?.stop()
    faceWindow = nil
    _ = onFace(nil)
  }

  /// Puts the bubble where it belongs, once the camera shows something.
  func showFace() {
    guard faceRun != nil, let preview = faceSource?.preview else { return }
    let picking = snapState == .picking
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    guard let bounds = picking ? screen?.visibleFrame : faceArea else { return }
    faceWindow = onFace(
      FaceBubbleShows(
        preview: preview, bounds: bounds, spot: faceFeed.spot, picking: picking,
        moved: { [weak self] in self?.moveFace($0, done: $1) }))
  }

  /// The video follows while you drag.
  func moveFace(_ spot: FaceSpot, done: Bool) {
    faceFeed.spot = spot
    // The bubble stays on its display while it is dragged.
    faceHeld = !done
    guard done else { return }
    library.preferences.snapFaceSpot = spot
    save()
  }

  /// The part of the screen the video shows.
  func faceRect(_ target: SnapTarget) -> CGRect {
    switch target {
    case .area(let rect, _): return rect
    case .screen(let screen): return screen.visibleFrame
    case .window(let id, let screen):
      return SnapWindow.all().first { $0.id == id }?.rect ?? screen.visibleFrame
    }
  }

  /// The video starts without waiting for the camera, and you join it as soon as the camera shows
  /// something. Nil records the screen alone.
  func faceOverlay() -> FaceOverlay? {
    faceGiven = false
    guard filmsFace else { return nil }
    syncFace()
    guard faceRun != nil else {
      faceMissing()
      return nil
    }
    faceGiven = true
    awaitFace(asked: filmPressed ?? uptime)
    return FaceOverlay(feed: faceFeed, window: faceWindow, lost: { [weak self] in self?.faceMissing() })
  }

  /// Without a camera in the end the video goes on, and it is said.
  private func awaitFace(asked: Double) {
    guard let run = faceRun else { return faceMissing() }
    faceChange += 1
    let film = filmID, change = faceChange
    Task {
      let came = await run.started.value
      let joined = await faceJoin?.value ?? true
      // Asked for something else meanwhile, or the video is over.
      guard filmID == film, faceChange == change, filmsFace, snapState == .filming else { return }
      guard came, joined else { return faceMissing() }
      faceCame = true
      onHUD(true)
      log(.cameraJoined, seconds: uptime - asked)
    }
  }

  // MARK: The button in the recording bar

  /// What was clicked in this recording, which holds also when the screen is closed and opened again.
  var keptFace: Bool? { faceKept?.recording == recordings ? faceKept?.on : nil }
  /// What the button shows: asked for, whether or not the camera has shown anything yet.
  var faceOn: Bool {
    if snapState == .filming { return filmsFace }
    return keptFace ?? eyesWaiting?.face ?? (library.preferences.snapFace == true)
  }
  var faceStarting: Bool { snapState == .filming && filmsFace && !faceCame }

  func toggleFace() { putFace(!faceOn) }

  /// Adds you to the video that is recording, or takes you out. The video does not notice otherwise,
  /// and the setting stays as it is.
  func putFace(_ on: Bool) {
    guard eyesOpen, !quitting, on != faceOn else { return }
    faceKept = (recordings, on)
    // What the screen was opened with no longer counts, also after a pause.
    filmed?.face = nil
    eyesWaiting?.face = nil
    defer { onHUD(true) }
    guard snapState == .filming else { return }
    filmsFace = on
    faceNote = nil
    faceCame = false
    faceLost = []
    faceChange += 1
    guard on else {
      stopFace()
      faceFeed.clear()
      return tellFilm(false)
    }
    switch cameraAccess() {
    case .authorized: joinFace()
    case .notDetermined:
      // The video goes on while macOS asks.
      let film = filmID, change = faceChange
      Task {
        _ = await askCamera()
        // Clicked again meanwhile, or the video is over.
        guard filmID == film, faceChange == change, filmsFace, snapState == .filming, !quitting else { return }
        guard cameraAccess() == .authorized else { return faceRefused() }
        joinFace()
        onHUD(true)
      }
    default: faceRefused()
    }
  }

  private func faceRefused() {
    message = "Allow Camera in System Settings to show your face in videos."
    faceMissing()
  }

  private func joinFace() {
    // Until the video runs there is nothing to tell. `film` tells it then.
    tellFilm(true)
    startFace(asked: uptime)
  }

  private func startFace(asked: Double) {
    faceCame = false
    if let target = filmed?.target { faceArea = faceRect(target) }
    syncFace()
    awaitFace(asked: asked)
  }

  /// Lets the recording know that you are in it now, or not. In the order it was asked.
  func tellFilm(_ on: Bool) {
    guard snapFilmRunning, let snapFilm else { return }
    faceGiven = on
    let before = faceJoin, film = filmID
    faceJoin = Task {
      _ = await before?.value
      guard filmID == film else { return false }
      do { try await snapFilm.showFace(on) } catch { return false }
      return true
    }
  }

  /// The video goes on. Only the face is gone.
  func faceMissing() {
    filmsFace = false
    faceCame = false
    faceChange += 1
    faceNote = cameraAccess() == .authorized ? Self.faceless : "Camera not allowed · screen only"
    faceFeed.clear()
    stopFace()
    onHUD(true)
  }

  /// Notices a camera that was unplugged or taken away, and goes on with another one.
  func followFace() {
    guard filmsFace, faceCame, snapFilmRunning, faceRun != nil, faceFeed.latest(at: FaceFeed.now) == nil
    else { return }
    if let gone = faceSource?.camera { faceLost.insert(gone) }
    stopFace()
    faceFeed.clear()
    startFace(asked: uptime)
    onHUD(true)
  }

  /// The camera switch and Picture or Video in the picker.
  func pickerChanged(video: Bool, camera: Bool) {
    guard snapState == .picking else { return }
    pickingVideo = video
    if camera != (library.preferences.snapFace == true) { setFace(camera) } else { syncFace() }
  }

  /// The switch, here and in Settings. Turning it on is the only time the camera is asked for.
  func setFace(_ on: Bool) {
    let picking = snapState == .picking
    func keep(_ value: Bool) {
      library.preferences.snapFace = value ? true : nil
      self.save()
      syncFace()
    }
    guard on else { return keep(false) }
    switch cameraAccess() {
    case .authorized: keep(true)
    case .notDetermined:
      // The picker covers the screen, and macOS's question would be under it.
      if picking { closePicker() }
      Task {
        let allowed = await askCamera()
        if allowed { keep(true) }
        if picking { startSnap(video: true) }
      }
    default:
      if picking { closePicker() }
      keep(false)
      toast("Allow Camera, then turn it on again", "video.slash")
      message = "Allow Camera in System Settings to show your face in videos."
      permissions("Camera")
    }
  }

  func closePicker() {
    snapState = .off
    pickingVideo = false
    snapPicker?.cancel()
    onHUD(true)
  }
}
