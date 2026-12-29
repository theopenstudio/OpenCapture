import AppKit
import DictationCore

/// When a recording ends with something captured, the shelf under the camera says where it went.
extension Studio {
  /// A dictation is ending. `keeping` when its words are on the way, so what was circled stays.
  /// What is thrown away or kept as a draft only leaves its pictures and videos saved.
  func tellCaptures(keeping: Bool) {
    guard !pictures.isEmpty, toldOf != sessionID, salvaging == nil, !quitting, !practiceTake,
      !tourShowing
    else { return }
    toldOf = sessionID
    let running = pictures, folder = takeFolder, mine = recordings
    Task {
      var found = [URL]()
      for picture in running {
        guard let shot = await picture.value, keeping || !shot.isIn(folder) else { continue }
        found.append(shot.url)
      }
      showLastTake(found, of: mine)
    }
  }
  /// A video of its own is ending, and the pictures taken while it ran go with it.
  func videoEnded(_ video: URL?) {
    guard sessionFilm == nil, snapState == .filming || snapState == .saving, !quitting,
      !tourShowing
    else { return }
    let done = captured.compactMap(\.url), running = Array(filmPictures.values), mine = recordings
    captured = []
    closeTray()
    Task {
      var found = done
      for picture in running { if let url = await picture.value { found.append(url) } }
      showLastTake(found, video: video, of: mine)
    }
  }
  /// The newest first, the video before the pictures taken while it ran.
  private func showLastTake(_ files: [URL], video: URL? = nil, of recording: Int) {
    // The next one began meanwhile, and nothing may drop over it.
    guard recording == recordings else { return }
    var seen = Set<String>()
    var items = files.filter { seen.insert($0.path).inserted }.compactMap(snap(at:))
      .sorted { $0.made > $1.made }
    if let video = video.flatMap(snap(at:)) { items.insert(video, at: 0) }
    guard !items.isEmpty else { return }
    lastTake = items
    let prefs = library.preferences
    // With two or more it stays over the bar instead, and the shelf does not drop as well.
    guard !recordsNow, snapState == .off else { return }
    if offerKept(items, of: recording) { return }
    guard prefs.cameraShelf != false, prefs.shelfDrops != false
    else { return }
    onLastTake()
  }
  /// A file as the shelf shows it. What was circled is no snap of its own.
  func snap(at url: URL) -> Snap? {
    if let known = snaps.snaps.first(where: { $0.id == url.path }) { return known }
    guard Files.fm.fileExists(atPath: url.path) else { return nil }
    let made = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate
    return Snap(
      url: url, kind: url.pathExtension.lowercased() == "mp4" ? .video : .picture,
      made: made ?? Date())
  }
}
