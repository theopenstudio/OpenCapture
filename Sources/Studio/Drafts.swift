import AVFoundation
import AppKit
import DictationCore

/// A recording that would otherwise be gone: cancelled, without words, failed or cut off.
struct Draft: Codable, Identifiable, Equatable {
  enum Kind: String, Codable { case speech, magic, video }
  enum Reason: String, Codable { case cancelled, noWords, interrupted, failed, leftOpen }
  struct Picture: Codable, Equatable {
    var number: Int, start: Double, end: Double
    /// Where it is, when it has a place of its own. A picture or video from Screen Snap stays there.
    var file: String?
    /// The later times the same thing was circled.
    var again: [Mention]?
  }
  /// What it has besides words.
  var shows: String {
    let count = pictures.count
    guard pictures.contains(where: { $0.file != nil }) else {
      return count == 1 ? "1 circled picture" : "\(count) circled pictures"
    }
    let videos = pictures.filter { $0.file?.hasSuffix(".mp4") == true }.count
    func some(_ n: Int, _ name: String) -> String? { n == 0 ? nil : "\(n) \(name)\(n == 1 ? "" : "s")" }
    return [some(count - videos, "picture"), some(videos, "video")].compactMap { $0 }.joined(separator: ", ")
  }
  var id = UUID()
  var kind: Kind, reason: Reason
  var made = Date()
  var seconds: Double
  /// Where it was going, for the history and the writing profile.
  var app = "", bundle = ""
  var pictures = [Picture]()
}

/// Every draft is a folder with its facts and its files, so nothing depends on the library.
@MainActor final class DraftStore: ObservableObject {
  static let lifetime = 7 * 24.0 * 3600, bars = 44
  /// Newest first.
  @Published private(set) var drafts = [Draft]()
  let root: URL
  private let thumbnails = NSCache<NSString, NSImage>()
  private var loudness = [UUID: [Double]]()
  init(root: URL) {
    self.root = root
    reload()
  }
  private func folder(_ id: UUID) -> URL {
    root.appendingPathComponent(id.uuidString, isDirectory: true)
  }
  /// The sound, or the video itself.
  func file(_ draft: Draft) -> URL {
    folder(draft.id).appendingPathComponent(draft.kind == .video ? "video.mp4" : "audio.wav")
  }
  func picture(_ number: Int, _ draft: Draft) -> URL {
    if let file = draft.pictures.first(where: { $0.number == number })?.file {
      return URL(fileURLWithPath: file)
    }
    return folder(draft.id).appendingPathComponent("\(number).png")
  }
  func reload() {
    let folders = (try? Files.fm.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    let found = folders.compactMap { folder -> Draft? in
      guard let data = try? Data(contentsOf: folder.appendingPathComponent("draft.json")),
        let draft = try? JSONDecoder().decode(Draft.self, from: data),
        draft.id.uuidString == folder.lastPathComponent,
        Files.fm.fileExists(atPath: file(draft).path)
      else { return nil }
      return draft
    }.sorted { $0.made > $1.made }
    if found != drafts { drafts = found }
  }
  private func write(_ draft: Draft) throws {
    let url = folder(draft.id).appendingPathComponent("draft.json")
    try JSONEncoder().encode(draft).write(to: url, options: .atomic)
    try? Files.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
  /// Moves the recording in. When that fails it stays where it was.
  func add(_ draft: Draft, moving recording: URL) throws {
    try Files.dir(root)
    try Files.dir(folder(draft.id))
    do {
      try write(draft)
      try Files.fm.moveItem(at: recording, to: file(draft))
    } catch {
      try? Files.fm.removeItem(at: folder(draft.id))
      throw error
    }
    // The next take may be waiting for this, so the others are not read again.
    drafts.insert(draft, at: drafts.firstIndex { $0.made <= draft.made } ?? drafts.count)
  }
  /// Pictures can still be on their way when the take ends, so they follow. The take's own
  /// pictures move in. Anything else stays where it is.
  func add(_ shots: [Shot], to id: UUID, from own: URL?) {
    guard var draft = drafts.first(where: { $0.id == id }) else { return }
    for shot in shots {
      // One that was removed on the way is not missed.
      guard Files.fm.fileExists(atPath: shot.url.path) else { continue }
      let again = shot.again.isEmpty ? nil : shot.again
      if !shot.isIn(own) {
        draft.pictures.append(
          .init(number: shot.number, start: shot.start, end: shot.end, file: shot.url.path, again: again))
      } else if (try? Files.fm.moveItem(at: shot.url, to: picture(shot.number, draft))) != nil {
        draft.pictures.append(.init(number: shot.number, start: shot.start, end: shot.end, again: again))
      }
    }
    try? write(draft)
    reload()
  }
  func delete(_ draft: Draft) {
    try? Files.fm.removeItem(at: folder(draft.id))
    thumbnails.removeObject(forKey: draft.id.uuidString as NSString)
    loudness[draft.id] = nil
    reload()
  }
  func deleteAll() { drafts.forEach(delete) }
  func removeOld(now: Date = Date()) {
    for draft in drafts where now.timeIntervalSince(draft.made) > Self.lifetime { delete(draft) }
  }
  func levels(_ draft: Draft) -> [Double] {
    if let ready = loudness[draft.id] { return ready }
    let made = DraftSound.levels(file(draft), count: Self.bars)
    loudness[draft.id] = made
    return made
  }
  /// The first picture, or the first frame of a video.
  func thumbnail(_ draft: Draft) -> NSImage? {
    let key = draft.id.uuidString as NSString
    if let ready = thumbnails.object(forKey: key) { return ready }
    let url: URL, kind: Snap.Kind
    if draft.kind == .video {
      (url, kind) = (file(draft), .video)
    } else if let first = draft.pictures.first {
      url = picture(first.number, draft)
      kind = Snap.Kind(rawValue: url.pathExtension.lowercased()) ?? .picture
    } else {
      return nil
    }
    guard let image = SnapStore.read(Snap(url: url, kind: kind, made: draft.made)) else { return nil }
    let made = NSImage(cgImage: image, size: .zero)
    thumbnails.setObject(made, forKey: key)
    return made
  }
}

enum DraftSound {
  static func seconds(_ url: URL) -> Double {
    guard let file = try? AVAudioFile(forReading: url) else { return 0 }
    return Double(file.length) / file.processingFormat.sampleRate
  }
  /// The loudness of short samples along the recording, from 0 to 1. Long ones are not read whole.
  static func levels(_ url: URL, count: Int) -> [Double] {
    guard let file = try? AVAudioFile(forReading: url), file.length > 0,
      let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096)
    else { return Array(repeating: 0, count: count) }
    return (0..<count).map { index in
      file.framePosition = file.length * AVAudioFramePosition(index) / AVAudioFramePosition(count)
      guard (try? file.read(into: buffer, frameCount: 4096)) != nil,
        let samples = buffer.floatChannelData?[0], buffer.frameLength > 0
      else { return 0 }
      var sum: Float = 0
      for frame in 0..<Int(buffer.frameLength) { sum += samples[frame] * samples[frame] }
      let rms = (sum / Float(buffer.frameLength)).squareRoot()
      return max(0, min(1, (20 * log10(Double(max(rms, 0.00001))) + 55) / 55))
    }
  }
  /// A recording that was never closed does not say how long it is. The sound is there, so
  /// this writes the real length into the header.
  static func repair(_ url: URL) {
    guard let handle = try? FileHandle(forUpdating: url) else { return }
    defer { try? handle.close() }
    func read(_ offset: UInt64, _ count: Int) -> Data? {
      try? handle.seek(toOffset: offset)
      guard let data = try? handle.read(upToCount: count), data.count == count else { return nil }
      return data
    }
    func number(_ data: Data) -> UInt32 {
      data.reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }
    func put(_ value: UInt64, at offset: UInt64) {
      guard let value = UInt32(exactly: value) else { return }
      try? handle.seek(toOffset: offset)
      try? handle.write(contentsOf: withUnsafeBytes(of: value.littleEndian) { Data($0) })
    }
    guard let end = try? handle.seekToEnd(), let head = read(0, 12), head.prefix(4) == Data("RIFF".utf8)
    else { return }
    var offset: UInt64 = 12
    while let chunk = read(offset, 8) {
      let size = UInt64(number(chunk.suffix(4))), start = offset + 8
      if chunk.prefix(4) == Data("data".utf8) {
        if start + size != end {
          put(end - start, at: offset + 4)
          put(end - 8, at: 4)
        }
        return
      }
      offset = start + size + size % 2
    }
  }
}

/// What a Magic Capture has besides its sound, written beside it while it records. Only read when
/// OpenCapture ended in the middle of one.
struct TakeRecord: Codable {
  var app = "", bundle = "", folder: String?, pictures = [Draft.Picture]()
  private static func place(_ sound: URL) -> URL {
    sound.deletingPathExtension().appendingPathExtension("json")
  }
  static func read(beside sound: URL) -> TakeRecord? {
    guard let data = try? Data(contentsOf: place(sound)) else { return nil }
    return try? JSONDecoder().decode(TakeRecord.self, from: data)
  }
  func write(beside sound: URL) {
    let url = Self.place(sound)
    try? JSONEncoder().encode(self).write(to: url, options: .atomic)
    try? Files.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
  static func remove(beside sound: URL) { try? Files.fm.removeItem(at: place(sound)) }
}

extension Studio {
  static let drafted = "Saved in Drafts"
  /// What Keep does now, in the words of its button.
  var keepTitle: String { snapAsks ? "Keep going" : needsRetry ? "Try again" : captureEnded ? "Use it" : "Keep going" }
  var canSalvage: Bool { phase == .idle && !pasting && snapState == .off }

  /// Audio that a crash or a forced quit left behind.
  func rescueLeftovers() {
    let folder = root.appendingPathComponent("Temporary")
    let left = (try? Files.fm.contentsOfDirectory(
      at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
    for url in left where url.pathExtension == "wav" {
      let record = TakeRecord.read(beside: url)
      DraftSound.repair(url)
      let seconds = DraftSound.seconds(url)
      let made = try? url.resourceValues(forKeys: [.creationDateKey]).creationDate
      if CancelCountdown.applies(to: seconds) {
        let draft = Draft(
          kind: record == nil ? .speech : .magic, reason: .leftOpen, made: made ?? Date(),
          seconds: seconds, app: record?.app ?? "", bundle: record?.bundle ?? "")
        // One that cannot be moved now is tried again at the next launch, with its record.
        guard (try? drafts.add(draft, moving: url)) != nil else { continue }
        log(.drafted, outcome: draft.reason.rawValue)
        if let record {
          let shots = record.pictures.compactMap { picture -> Shot? in
            guard let file = picture.file, Files.fm.fileExists(atPath: file) else { return nil }
            var shot = Shot(
              number: picture.number, url: URL(fileURLWithPath: file), start: picture.start,
              end: picture.end)
            shot.again = picture.again ?? []
            return shot
          }
          let own = record.folder.map { URL(fileURLWithPath: $0, isDirectory: true) }
          drafts.add(shots, to: draft.id, from: own)
          if let own { shelfFolder.remove(own) }
        }
      } else {
        try? Files.fm.removeItem(at: url)
      }
      TakeRecord.remove(beside: url)
    }
    // A record whose sound is gone says nothing any more.
    for url in left where url.pathExtension == "json" {
      let sound = url.deletingPathExtension().appendingPathExtension("wav")
      if !Files.fm.fileExists(atPath: sound.path) { try? Files.fm.removeItem(at: url) }
    }
    drafts.removeOld()
  }

  /// Turns a draft into what it would have been. It stays in Drafts until that has worked.
  func salvage(_ draft: Draft) {
    guard canSalvage else { return }
    if draft.kind == .video { return salvageVideo(draft) }
    guard ready, !warming else {
      return toast(warming ? "Warming local models" : "Open Settings to prepare models", "cpu")
    }
    do { try startSalvage(draft) } catch {
      message = error.localizedDescription
      toast("Couldn't open this draft", "exclamationmark.circle")
    }
  }
  private func salvageVideo(_ draft: Draft) {
    do {
      let url = try snaps.newFile(.video, now: draft.made)
      try Files.fm.moveItem(at: drafts.file(draft), to: url)
      // It was recorded days ago, but it is new here. Its days start now.
      SnapStore.holdAgain(url)
      drafts.delete(draft)
      log(.salvaged, outcome: draft.kind.rawValue)
      if snaps.folder(.video) == snaps.root { return show(try snaps.added(url), "Saved") }
      snapState = .saving
      onHUD(true)
      Task {
        let file = await snaps.place(url, .video)
        snapState = .off
        do {
          let snap = try snaps.added(file)
          show(snap, sayWhere(snap) ?? "Saved")
        } catch { message = error.localizedDescription }
      }
    } catch {
      message = error.localizedDescription
      drafts.reload()
      toast("Couldn't save this video", "exclamationmark.circle")
    }
  }
}
