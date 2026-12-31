import AppKit
import DictationCore

/// A screen recording begins with the whole display at once. In its first seconds one press of the
/// mouse makes it an area or a window. Whatever happens here, the recording goes on.
extension Studio {
  /// How long the layer waits for a press.
  static let areaTime = 3.0
  static let stillWhole = "Still recording the whole screen"

  /// The layer is part of the start, so it is there before the first picture.
  func askArea(on screen: NSScreen) {
    guard let areaLayer, snapState == .filming else { return }
    areaScreen = screen
    areaUntil = nil
    areaLayer.ask(on: screen, still: reducesMotion || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
      [weak self] in self?.areaChosen($0)
    }
  }
  var asksArea: Bool { areaScreen != nil }
  /// Dismisses the picker, keeping the source it opened over.
  func endArea() {
    guard asksArea else { return }
    areaScreen = nil
    areaUntil = nil
    areaLayer?.close()
    if replacingArea {
      if snapState == .filming { restoreArea() } else { replacingArea = false }
    } else if narrowing == nil {
      snapFilm?.settle()
    }
  }
  /// The three seconds begin when the recording does. A drag that has begun may take its time.
  func followArea() {
    guard asksArea else { return }
    guard snapState == .filming, !snapAsks else { return endArea() }
    guard !replacingArea, snapFilmRunning, areaLayer?.isPressed != true else { return }
    let until = areaUntil ?? uptime + Self.areaTime
    areaUntil = until
    if uptime >= until { endArea() }
  }
  private func areaChosen(_ choice: AreaChoice) {
    guard let screen = areaScreen else { return }
    areaScreen = nil
    areaUntil = nil
    guard snapState == .filming else { return }
    switch choice {
    case .whole: snapFilm?.settle()
    case .area(let area): narrow(to: .area(area, screen))
    case .window(let id): narrow(to: .window(id, screen))
    }
  }
  private func narrow(to target: SnapTarget) {
    let film = filmID, asked = uptime
    /// Finishing waits for this, so a quick one still gets what was chosen.
    func goesOn() -> Bool {
      filmID == film && snapFate != .toss && (snapState == .filming || snapState == .saving)
    }
    narrowing = Task {
      defer {
        narrowing = nil
        snapFilm?.settle()
        syncAreaSwitch()
      }
      // The recording may still be starting.
      while goesOn(), !snapFilmRunning { try? await Task.sleep(nanoseconds: 10_000_000) }
      await displayMove?.value
      guard goesOn(), let snapFilm else { return }
      do {
        let url = try snaps.newFile(.video)
        try await snapFilm.narrow(to: target, in: url, hidden: hiddenInFilm)
        guard filmID == film else { return }
        snapFile = url
        narrowed(to: target)
        log(.filmNarrowed, seconds: uptime - asked, outcome: Captured.Kind(target).name.lowercased())
      } catch {
        guard filmID == film, snapState != .off else { return }
        log(.filmNarrowed, errorCode: (error as NSError).code)
        // Too late for a note over the pill. The card of the video says it.
        guard snapState == .filming || speaking else { return areaMissed = true }
        areaNote(Self.stillWhole, icon: "display")
      }
    }
  }
  func syncAreaSwitch() {
    var frame: CGRect?
    if snapState == .filming, snapFilmRunning, !replacingArea, narrowing == nil, !snapAsks,
      let target = filmed?.target
    {
      let area: CGRect?
      switch target {
      case .screen: area = nil
      case .area(let rect, _): area = rect
      case .window(let id, _): area = windowPlace(id)
      }
      if let area { frame = AreaSwitch.place(on: area, visible: screens().map(\.visibleFrame)) }
    }
    guard frame != areaSwitchFrame else { return }
    areaSwitchFrame = frame
    onAreaSwitch(frame)
  }

  func switchArea() {
    guard areaSwitchFrame != nil, snapState == .filming, snapFilmRunning, !snapAsks,
      !asksArea, !replacingArea, narrowing == nil,
      let areaLayer, let snapFilm, let source = filmed?.target
    else { return }
    let displays = screens()
    guard !displays.isEmpty else { return }
    replacingArea = true
    areaScreen = source.screen
    snapFilm.hideSource(true)
    syncGlow()
    areaLayer.replace(on: displays) { [weak self] choice, screen in
      self?.replacementChosen(choice, on: screen)
    }
  }

  private func restoreArea() {
    snapFilm?.hideSource(false)
    replacingArea = false
    syncGlow()
  }

  private func replacementChosen(_ choice: AreaChoice, on screen: NSScreen) {
    guard replacingArea, asksArea, snapState == .filming, let snapFilm else { return }
    let target: SnapTarget
    switch choice {
    case .area(let rect): target = .area(rect, screen)
    case .window(let id): target = .window(id, screen)
    case .whole: return
    }
    areaScreen = nil
    areaLayer?.close()
    let film = filmID
    // Saving waits for the replacement, just as it waits for the opening selection.
    narrowing = Task {
      defer {
        if filmID == film {
          narrowing = nil
          if snapState != .off { restoreArea() } else { replacingArea = false }
        }
      }
      guard filmID == film, snapState != .off, snapFate != .toss else { return }
      do {
        try await snapFilm.replaceSource(with: target, hidden: hiddenInFilm)
        guard filmID == film, snapState != .off else { return }
        narrowed(to: target, fromStart: false)
      } catch {
        guard filmID == film, snapState == .filming else { return }
        areaNote("Couldn’t switch. Still recording the previous source.", icon: "exclamationmark.circle")
      }
    }
  }

  private func narrowed(to target: SnapTarget, fromStart: Bool = true) {
    // What was chosen stays, wherever the pointer goes, and also after a pause.
    filmDisplay = nil
    filmed = Eyes(target: target, face: filmed?.face, follows: false, asks: false)
    if eyesWaiting?.asks == false { eyesWaiting = filmed }
    switch target {
    case .window: highlight.oneWindow = true
    case .area, .screen: highlight.oneWindow = false
    }
    if let film = sessionFilm, let at = captured.firstIndex(where: { $0.number == film.number }) {
      captured[at].kind = .init(target)
    }
    if speaking { keepRecord() }
    if fromStart { notesFilmed(target) } else { notesFilm(target) }
    if filmsFace {
      faceArea = faceRect(target)
      showFace()
    }
    syncGlow()
    guard snapState == .filming else { return }
    if case .window = target {
      areaNote("Recording this window", icon: "macwindow")
    } else {
      areaNote("Recording this area", icon: "rectangle.dashed")
    }
  }
  private func areaNote(_ text: String, icon: String) {
    if speaking { note(text) } else { pictureNote(text, icon: icon) }
  }
}
