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
  /// The whole display it is, unless something is being chosen right now.
  func endArea() {
    guard asksArea else { return }
    areaScreen = nil
    areaUntil = nil
    areaLayer?.close()
    if narrowing == nil { snapFilm?.settle() }
  }
  /// The three seconds begin when the recording does. A drag that has begun may take its time.
  func followArea() {
    guard asksArea else { return }
    guard snapState == .filming, !snapAsks else { return endArea() }
    guard snapFilmRunning, areaLayer?.isPressed != true else { return }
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
  private func narrowed(to target: SnapTarget) {
    // What was chosen stays, wherever the pointer goes, and also after a pause.
    filmDisplay = nil
    filmed = Eyes(target: target, face: filmed?.face, follows: false, asks: false)
    if eyesWaiting?.asks == false { eyesWaiting = filmed }
    if case .window = target { highlight.oneWindow = true }
    if let film = sessionFilm, let at = captured.firstIndex(where: { $0.number == film.number }) {
      captured[at].kind = .init(target)
    }
    if speaking { keepRecord() }
    notesFilmed(target)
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
