import AVFoundation
import AppKit
import DictationCore
import SwiftUI

/// Notes on the video file itself: where the pointer was, and what was said. They stay with the
/// video through Drafts, the Trash, another folder and Finder, and are gone when it is.
///
/// The `#P` in their names tells macOS to leave them out when the file is shared, as with AirDrop.
enum FilmNote {
  static let pointer = "app.openspeech.pointer#P", speech = "app.openspeech.speech#P"
  /// One byte says there are words to come.
  private static let waiting = Data([0])

  static func write(_ notes: FilmNotes, speech: Bool, _ url: URL) throws {
    try set(pointer, pack(notes), url)
    if speech { try set(Self.speech, waiting, url) }
  }
  static func notes(_ url: URL) -> FilmNotes? { get(pointer, url).flatMap { unpack($0) } }
  static func speech(_ url: URL) -> FilmSpeech? { get(speech, url).flatMap { unpack($0) } }
  static func waits(_ url: URL) -> Bool { getxattr(url.path, speech, nil, 0, 0, 0) == waiting.count }
  /// On the open file, so it arrives also when the video was moved in the meantime.
  static func write(_ said: FilmSpeech, _ file: Int32) throws {
    let bytes = [UInt8](try pack(said))
    guard fsetxattr(file, speech, bytes, bytes.count, 0, 0) == 0 else {
      throw Issue("The words could not be saved with that video.")
    }
  }
  private static func pack(_ value: some Encodable) throws -> Data {
    try (JSONEncoder().encode(value) as NSData).compressed(using: .zlib) as Data
  }
  private static func unpack<T: Decodable>(_ data: Data) -> T? {
    guard data.count > waiting.count, let plain = try? (data as NSData).decompressed(using: .zlib) else { return nil }
    return try? JSONDecoder().decode(T.self, from: plain as Data)
  }
  private static func set(_ key: String, _ value: Data, _ url: URL) throws {
    let bytes = [UInt8](value)
    guard setxattr(url.path, key, bytes, bytes.count, 0, 0) == 0 else {
      throw Issue("The notes could not be saved with that video.")
    }
  }
  private static func get(_ key: String, _ url: URL) -> Data? {
    let size = getxattr(url.path, key, nil, 0, 0, 0)
    guard size > 0 else { return nil }
    var bytes = [UInt8](repeating: 0, count: size)
    guard getxattr(url.path, key, &bytes, size, 0, 0) == size else { return nil }
    return Data(bytes)
  }
}

/// The voice in a video, in short parts a speech model can read.
enum FilmSound {
  static let rate = 16_000
  /// Short, so a dictation that starts in the middle hardly waits.
  static let length = 30, search = 8
  /// Calls `each` with a WAV and the second it starts at. Every WAV is deleted after its turn.
  static func parts(
    _ url: URL, in folder: URL, each: (URL, Double) async throws -> Void
  ) async throws {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return }
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ])
    output.alwaysCopiesSampleData = false
    reader.add(output)
    guard reader.startReading() else { throw reader.error ?? Issue("The video could not be read.") }
    defer { reader.cancelReading() }
    // `first` is where `open` starts, in samples of the whole video.
    var open = [Int16](), first = 0
    func give(_ count: Int) async throws {
      let part = Array(open[..<count]), start = first
      open.removeFirst(count)
      first += count
      guard part.contains(where: { abs(Int($0)) > 40 }) else { return }
      let wav = folder.appendingPathComponent("film-\(UUID().uuidString).wav")
      defer { try? FileManager.default.removeItem(at: wav) }
      try write(part, to: wav)
      try await each(wav, Double(start) / Double(rate))
    }
    while let buffer = output.copyNextSampleBuffer() {
      try Task.checkCancellation()
      guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
      // The voice can start after the first picture, and must keep its time.
      let at = Int((CMSampleBufferGetPresentationTimeStamp(buffer).seconds * Double(rate)).rounded())
      let gap = at - (first + open.count)
      if gap > rate / 20 {
        if open.isEmpty { first = at } else { open += [Int16](repeating: 0, count: gap) }
      }
      let count = CMBlockBufferGetDataLength(block) / 2
      let old = open.count
      open += [Int16](repeating: 0, count: count)
      let status = open.withUnsafeMutableBytes {
        CMBlockBufferCopyDataBytes(
          block, atOffset: 0, dataLength: count * 2, destination: $0.baseAddress! + old * 2)
      }
      guard status == noErr else { throw Issue("The sound of the video could not be read.") }
      while open.count >= length * rate { try await give(quiet(open)) }
    }
    if reader.status == .failed { throw reader.error ?? Issue("The video could not be read.") }
    if !open.isEmpty { try await give(open.count) }
  }
  /// The quietest fifth of a second near the end of a part, so no word is cut in two.
  static func quiet(_ samples: [Int16]) -> Int {
    let step = rate / 5, end = length * rate
    var best = end, least = Int.max
    for start in stride(from: end - search * rate, to: end - step + 1, by: step / 2) {
      let loud = samples[start..<start + step].reduce(0) { $0 + abs(Int($1)) }
      if loud <= least { (best, least) = (start + step / 2, loud) }
    }
    return best
  }
  private static func write(_ samples: [Int16], to url: URL) throws {
    let format = AVAudioFormat(
      commonFormat: .pcmFormatInt16, sampleRate: Double(rate), channels: 1, interleaved: true)!
    // Very short ones are refused, so they get silence after them.
    let count = max(samples.count, rate * 3 / 2)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
      let room = buffer.int16ChannelData?[0]
    else { throw Issue("There is not enough memory to read the video.") }
    buffer.frameLength = AVAudioFrameCount(count)
    for at in 0..<count { room[at] = at < samples.count ? samples[at] : 0 }
    let file = try AVAudioFile(
      forWriting: url, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
    try file.write(from: buffer)
  }
}

/// Writes down what was said in videos, after they are saved. One at a time, on this Mac, and only
/// while nothing is recorded.
@MainActor final class FilmWords: ObservableObject {
  var busy: () -> Bool = { false }
  /// The speech model is there.
  var ready: () -> Bool = { false }
  var hear: @Sendable (URL) async throws -> [SpokenWord] = { _ in [] }
  /// How long it took, or what went wrong.
  var done: (URL, Double, Error?) -> Void = { _, _, _ in }
  private let folder: URL
  private var queue = [URL](), failed = Set<URL>(), known = [URL: FilmSpeech]()
  private(set) var current: URL?
  private(set) var worker: Task<Void, Never>?
  init(root: URL) { folder = root.appendingPathComponent("Temporary") }

  /// Nil until there are words.
  func text(_ url: URL) -> String? {
    guard let text = speech(url)?.text, !text.isEmpty else { return nil }
    return text
  }
  func speech(_ url: URL) -> FilmSpeech? {
    if let ready = known[url] { return ready }
    let speech = FilmNote.speech(url)
    if let speech { known[url] = speech }
    return speech
  }
  /// Still being written down, or about to be.
  func coming(_ url: URL) -> Bool { url == current || queue.contains(url) }
  func searchable(_ item: Capture) -> [String] {
    guard case .snap(let snap) = item, snap.kind == .video else { return [] }
    return [text(snap.url)].compactMap { $0 }
  }

  /// The ones that still wait for their words, the newest first.
  func want(_ urls: [URL]) {
    let new = urls.filter { !coming($0) && !failed.contains($0) && FilmNote.waits($0) }
    guard !new.isEmpty || !queue.isEmpty else { return }
    queue.insert(contentsOf: new, at: 0)
    guard worker == nil, ready() else { return }
    worker = Task(priority: .utility) { [weak self] in await self?.work() }
    objectWillChange.send()
  }
  private func work() async {
    while !queue.isEmpty {
      await turn()
      let url = queue.removeFirst()
      current = url
      objectWillChange.send()
      let start = ProcessInfo.processInfo.systemUptime
      var problem: Error?
      do { known[url] = try await write(url) } catch {
        // Not there, or it cannot be read. Tried again after the next launch.
        failed.insert(url)
        problem = error
      }
      current = nil
      objectWillChange.send()
      done(url, ProcessInfo.processInfo.systemUptime - start, problem)
    }
    worker = nil
  }
  private func turn() async {
    while busy() { try? await Task.sleep(nanoseconds: 300_000_000) }
  }
  private func write(_ url: URL) async throws -> FilmSpeech {
    let file = open(url.path, O_RDONLY)
    guard file >= 0 else { throw Issue("The video is not there any more.") }
    defer { close(file) }
    try Files.dir(folder)
    // Moved just as it is opened, the video is no longer where it was. It is read again where it is.
    var place = Self.place(file) ?? url, words = [SpokenWord]()
    while true {
      do {
        words = try await Self.words(place, folder, hear) { [weak self] in await self?.turn() }
        break
      } catch {
        guard let now = Self.place(file), now != place else { throw error }
        place = now
      }
    }
    let speech = FilmSpeech(words)
    try FilmNote.write(speech, file)
    return speech
  }
  /// Where an open file is now.
  private static func place(_ file: Int32) -> URL? {
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    guard fcntl(file, F_GETPATH, &path) == 0 else { return nil }
    return URL(fileURLWithPath: String(cString: path))
  }
  /// Off the main thread.
  private nonisolated static func words(
    _ url: URL, _ folder: URL, _ hear: @Sendable (URL) async throws -> [SpokenWord],
    turn: @Sendable () async -> Void
  ) async throws -> [SpokenWord] {
    var all = [SpokenWord]()
    try await FilmSound.parts(url, in: folder) { wav, start in
      await turn()
      do {
        all += try await hear(wav).map { SpokenWord($0.text, $0.start + start, $0.end + start) }
      } catch where NoSpeech.matches(error) {}
    }
    return all
  }
}

extension Studio {
  /// Turned off, a video is only a video.
  var notesFilms: Bool { library.preferences.filmNotes ?? true }
  private func display(_ screen: NSScreen) -> FilmNotes.Display {
    FilmNotes.Display(
      id: screen.number ?? 0, name: screen.localizedName, width: Int(screen.frame.width),
      height: Int(screen.frame.height))
  }
  /// From 0 to 1, counted from the top left.
  private func place(_ point: CGPoint, _ screen: NSScreen) -> CGPoint {
    let frame = screen.frame
    return CGPoint(
      x: (point.x - frame.minX) / max(1, frame.width), y: (frame.maxY - point.y) / max(1, frame.height))
  }
  func startNotes(_ target: SnapTarget) {
    pointerLog = nil
    filmZero = nil
    guard notesFilms else { return }
    pointerLog = PointerLog()
    notesFilm(target)
    notePointer()
    unwatchClicks()
    stopClicks = watchClicks { [weak self] point, button in self?.noteClick(point, button) }
  }
  /// Once, and never again for the same video: taking a monitor away twice crashes the app.
  func unwatchClicks() {
    let stop = stopClicks
    stopClicks = {}
    stop()
  }
  /// What the video shows from now on.
  func notesFilm(_ target: SnapTarget) {
    pointerLog?.films(display(target.screen), part(target), at: uptime)
  }
  /// What it shows from the start, now that this was chosen.
  func notesFilmed(_ target: SnapTarget) { pointerLog?.filmsOnly(display(target.screen), part(target)) }
  private func part(_ target: SnapTarget) -> CGRect {
    let screen = target.screen, frame = screen.frame
    var part = CGRect(x: 0, y: 0, width: 1, height: 1)
    if case .area(let area, _) = target, frame.width > 0, frame.height > 0 {
      let corner = place(CGPoint(x: area.minX, y: area.maxY), screen)
      part = CGRect(
        origin: corner, size: CGSize(width: area.width / frame.width, height: area.height / frame.height))
    }
    return part
  }
  func notePointer() {
    guard pointerLog != nil, let screen = pointerScreen() else { return }
    let at = place(pointerPlace(), screen)
    pointerLog?.see(display(screen), x: at.x, y: at.y, at: uptime)
  }
  private func noteClick(_ point: CGPoint, _ button: Int) {
    guard snapState == .filming, let screen = screens().first(where: { $0.frame.contains(point) }) else { return }
    let at = place(point, screen)
    pointerLog?.click(display(screen), x: at.x, y: at.y, button: button, at: uptime)
  }
  /// The file is complete, and still where it was recorded. A video is worth more than its notes, so
  /// a folder that cannot keep them changes nothing.
  func keepNotes(_ url: URL) {
    unwatchClicks()
    guard let log = pointerLog else { return }
    pointerLog = nil
    // The words of a session are in its prompt.
    let speech = filmSound && sessionFilm == nil
    try? FilmNote.write(log.notes(from: filmZero ?? snapStarted ?? uptime), speech: speech, url)
  }
  func wantWords() {
    filmWords.want(snaps.snaps.lazy.filter { $0.kind == .video }.map(\.url))
  }
  /// What was said, or every line with its time and where the pointer was.
  func words(_ snap: Snap, timed: Bool) -> String? {
    guard let text = filmWords.text(snap.url) else { return nil }
    return timed ? filmWords.speech(snap.url)?.timed(FilmNote.notes(snap.url)) : text
  }
}

/// The two ways to copy what was said in a video, for a menu.
struct CopyFilmWords: View {
  let s: Studio, snap: Snap
  var body: some View {
    Button("Copy what was said") { s.copyWords(snap) }
    Button("Copy it with times and pointer") { s.copyWords(snap, timed: true) }
  }
}

/// What was said, under the large video. Nothing at all when nobody spoke.
struct FilmSpoken: View {
  @ObservedObject var s: Studio
  @ObservedObject var words: FilmWords
  let snap: Snap
  @ViewState private var copied = false
  var body: some View {
    if let speech = words.speech(snap.url), !speech.text.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          Text("What was said").font(.heading)
          Spacer(minLength: 0)
          Button(copied ? "Copied" : "Copy words") { copy(false) }
          Button("With times and pointer") { copy(true) }
            .help("Every line with its time and where the pointer was, for an agent")
        }.buttonStyle(.look(.quiet, small: true))
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 6) {
            ForEach(Array(speech.lines.enumerated()), id: \.offset) { _, line in
              HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(timeText(line.start.rounded(.down))).monospacedDigit().foregroundStyle(muted)
                  .frame(width: 44, alignment: .leading)
                Text(line.text).textSelection(.enabled)
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxHeight: 132).fixedSize(horizontal: false, vertical: true)
      }.accessibilityElement(children: .contain)
    } else if words.coming(snap.url) {
      Text("Writing down what was said").foregroundStyle(muted)
    }
  }
  private func copy(_ timed: Bool) {
    copied = s.copyWords(snap, timed: timed)
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
  }
}
