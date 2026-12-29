import AppKit
import DictationCore
import SwiftUI

/// What the eyes see: a display, a window or an area. Nil is the display the pointer is on.
struct Eyes {
  var target: SnapTarget?, face: Bool? = false, follows = true
  /// Offers an area or a window in the first seconds. Not again after a pause.
  var asks = true
}

/// The voice of a video that began with Screen. It is recorded beside the video from the first
/// moment, so that the voice can go on alone when the eyes close.
@MainActor final class FilmVoice {
  let file: URL, started: Double
  /// The recording it became.
  var take: UUID?
  /// How long it is, once it has stopped.
  var seconds: Double?
  init(file: URL, started: Double) { (self.file, self.started) = (file, started) }
}

/// One recording, with the screen as something you add and take away. The voice never notices: its
/// recorder is not touched, whichever way the eyes go.
extension Studio {
  /// A part shorter than this was a slip of the finger, and leaves nothing behind.
  static let glance = 1.0
  /// Your voice is being recorded as a take, held or hands-free, also while it is paused.
  var speaking: Bool { !cancelling && (phase == .recording || phase == .paused) }
  /// What the pill shows. True from the tap, also while the part before is still being saved.
  var eyesOpen: Bool { snapState == .filming || eyesWaiting != nil }
  /// Closing them only makes sense when there is a voice to go on with.
  var canMoveEyes: Bool { speaking ? !takesNote : snapState == .filming && filmVoice != nil }

  func toggleEyes(_ eyes: Eyes = Eyes()) {
    if eyesOpen { closeEyes() } else { openEyes(eyes) }
  }
  /// The button in the pill. It alone takes the screen away and lets the voice go on, so it says so.
  func clickEyes() {
    guard eyesOpen else { return openEyes() }
    closeEyes()
    guard speaking else { return }
    note(
      phase == .paused
        ? "The screen is off. Your recording is paused."
        : "The screen stopped. Your voice is still recording.")
  }
  func openEyes(_ eyes: Eyes = Eyes()) {
    guard speaking, !quitting, snapState != .picking else { return }
    guard !takesNote else { return note("Finish your note first") }
    guard screenAllowed() else {
      note("The screen needs Screen Recording. Your voice goes on.", seconds: 8)
      return permissions("Screen Recording")
    }
    // The part before is still being saved, or the recording is paused.
    guard phase == .recording, snapState == .off else {
      eyesWaiting = eyes
      return onHUD(true)
    }
    eyesWaiting = nil
    guard let target = eyes.follows ? pointerScreen().map({ .screen($0) }) : eyes.target else {
      return note("No display to record. Your voice goes on.")
    }
    film(target, face: eyes.face, follows: eyes.follows, asks: eyes.asks)
  }
  func closeEyes() {
    eyesWaiting = nil
    guard snapState == .filming else { return onHUD(true) }
    if phase == .idle {
      // Nothing would be left to record, so this is the end of it.
      guard let voice = filmVoice, let target = filmed?.target else { return finishSnap() }
      filmVoice = nil
      let taken = captured
      takeVoice(voice)
      sessionFilmStarted(target, at: 0)
      adopt(taken)
    }
    endPart()
  }
  private func endPart() {
    if let film = sessionFilm, let snapStarted, uptime - snapStarted < Self.glance, snapFate == .keep {
      snapFate = .toss
      missing(film.number, in: film.session, failed: false)
    }
    finishSnap()
  }
  /// Paused means nothing is recorded, so the eyes rest too. They open again with the voice.
  func restEyes() {
    guard snapState == .filming, var eyes = filmed else { return }
    if eyes.follows { eyes.target = nil }
    eyes.asks = false
    eyesWaiting = eyes
    endPart()
  }
  /// Opens what was asked for as soon as nothing is in the way.
  func followEyes() {
    guard let eyes = eyesWaiting, speaking, phase == .recording, snapState == .off else { return }
    openEyes(eyes)
  }

  // MARK: The voice beside a video

  func startVoice() {
    guard filmSound, recorder.fixtureInput != nil || recordsForReal else { return }
    let folder = root.appendingPathComponent("Temporary")
    try? Files.dir(folder)
    let voice = FilmVoice(file: folder.appendingPathComponent("\(UUID().uuidString).wav"), started: uptime)
    filmVoice = voice
    recorder.start(voice.file) { [weak self] error in
      MainActor.assumeIsolated {
        guard let self else { return }
        if let take = voice.take { return self.microphoneOpened(take, after: voice.started, error) }
        // The video has its own sound. Only closing the eyes is not possible now.
        if error != nil, self.filmVoice === voice {
          self.dropVoice()
          self.onHUD(true)
        }
      }
    }
  }
  /// The video ends, so the microphone is let go of at once.
  func endVoice() {
    guard let filmVoice, filmVoice.seconds == nil else { return }
    filmVoice.seconds = recorder.elapsed
    recorder.stop()
  }
  /// The video is safe, with the same words in it.
  func dropVoice() {
    guard let voice = filmVoice else { return }
    endVoice()
    filmVoice = nil
    try? Files.fm.removeItem(at: voice.file)
  }
  /// The video failed. What was said is still worth keeping.
  func rescueVoice() -> Bool {
    endVoice()
    guard snapFate != .toss, let voice = filmVoice, let seconds = voice.seconds,
      CancelCountdown.applies(to: seconds)
    else { return false }
    let draft = Draft(kind: .speech, reason: .interrupted, seconds: seconds)
    do { try drafts.add(draft, moving: voice.file) } catch {
      message = "Couldn't save this recording in Drafts. " + error.localizedDescription
      return false
    }
    filmVoice = nil
    log(.drafted, outcome: draft.reason.rawValue)
    return true
  }
}

/// At the left of the pill: what is being recorded now.
struct RecordingIcon: View {
  let voice: Bool, eyes: Bool
  /// Two eyes are wider than a face.
  static let face: CGFloat = 18, pair: CGFloat = 24, gap: CGFloat = 6
  static func width(voice: Bool, eyes: Bool) -> CGFloat {
    (voice ? face : 0) + (eyes ? pair : 0) + (voice && eyes ? gap : 0)
  }
  private var name: String { voice ? eyes ? "Speech and screen" : "Speech" : "Screen" }
  var body: some View {
    HStack(spacing: Self.gap) {
      if voice { ModeIcon(mode: .speech, size: 17).frame(width: Self.face) }
      if eyes {
        ModeIcon(mode: .snap, size: 16).frame(width: Self.pair)
          .transition(.opacity.combined(with: .scale(scale: 0.6)))
      }
    }.frame(width: Self.width(voice: voice, eyes: eyes), alignment: .leading)
      .tip(voice ? eyes ? "Recording your voice and the screen" : "Recording speech" : "Recording the screen")
      .accessibilityElement().accessibilityLabel(name)
  }
}
