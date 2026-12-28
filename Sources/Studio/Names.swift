import AVFoundation
import AppKit
import DictationCore
import ImageIO
import SwiftUI
import Vision

/// What every capture is called. Files are never renamed or moved.
///
/// Names of words and Magic Captures come from their text each time. Only the names the person gave
/// are kept, in `Names.json`. For a picture or video, both the given name and the one read from it
/// are notes on the file itself, so they follow it through Finder and leave with it.
@MainActor final class CaptureNames: ObservableObject {
  nonisolated static let givenNote = "app.openspeech.name", readNote = "app.openspeech.read"
  private let file: URL
  private var given = [String: String]()
  /// The names file is there but cannot be read, so it is left as it is.
  private var locked = false
  /// Recording comes first. Nothing is read while it says so.
  var busy: () -> Bool = { false }
  /// The most prominent text in a picture or video, or nil when there is none.
  var reader: @Sendable (URL, Snap.Kind) async throws -> String? = { try await PictureText.name($0, $1) }
  private var queue = [(url: URL, kind: Snap.Kind)](), current: URL?, failed = Set<URL>()
  private(set) var worker: Task<Void, Never>?
  /// Goes up with every new name.
  private(set) var version = 0
  private func changed() {
    version &+= 1
    objectWillChange.send()
  }

  init(root: URL) {
    file = root.appendingPathComponent("Names.json")
    guard Files.fm.fileExists(atPath: file.path) else { return }
    do { given = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file)) } catch {
      locked = true
    }
  }

  // MARK: Names

  /// The name the person gave.
  func givenName(_ item: Capture) -> String? {
    if case .snap(let snap) = item { return Self.note(Self.givenNote, snap.url) }
    return given[item.id]
  }
  /// Nil until there is one: a picture not read yet, or with nothing to read.
  func automaticName(_ item: Capture) -> String? {
    switch item {
    case .words(let entry): return CaptureName.from(words: entry.text)
    case .prompt(let shelf, _):
      if let name = CaptureName.from(words: shelf.words) { return name }
      guard let shot = shelf.shots.first else { return nil }
      return Self.note(Self.givenNote, shot.url) ?? Self.note(Self.readNote, shot.url)
    case .snap(let snap): return Self.note(Self.readNote, snap.url)
    }
  }
  func name(_ item: Capture) -> String {
    if let name = givenName(item) ?? automaticName(item) { return name }
    let kind: String
    switch item {
    case .words: kind = "Words"
    case .prompt: kind = "Magic Capture"
    case .snap(let snap): kind = snap.kind == .video ? "Video" : "Picture"
    }
    return kind + ", " + item.made.formatted(date: .omitted, time: .shortened)
  }
  /// A name that says more than the words or the kind already on show.
  func addedName(_ item: Capture) -> String? {
    if let name = givenName(item) { return name }
    switch item {
    case .words: return nil
    case .prompt(let shelf, _): return shelf.words.isEmpty ? automaticName(item) : nil
    case .snap: return automaticName(item)
    }
  }
  /// What search looks in, besides the words themselves.
  func searchable(_ item: Capture) -> [String] {
    [givenName(item), addedName(item)].compactMap { $0 }
  }
  /// The person's name wins. An empty one brings the automatic name back.
  func rename(_ item: Capture, to wanted: String) throws {
    let name = String(wanted.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(120))
    // Saving the automatic name as it stands is not choosing it.
    if givenName(item) == nil, name == automaticName(item) { return }
    if case .snap(let snap) = item {
      try Self.setNote(Self.givenNote, name.isEmpty ? nil : name, snap.url)
    } else {
      var next = given
      next[item.id] = name.isEmpty ? nil : name
      try write(next)
    }
    changed()
  }
  /// What is deleted takes its name with it. A file takes its own notes.
  func forget(_ ids: [String]) {
    var next = given
    ids.forEach { next[$0] = nil }
    guard next.count != given.count else { return }
    do { try write(next) } catch { NSLog("OpenCapture could not update its names file.") }
  }
  private func write(_ next: [String: String]) throws {
    guard !locked else { throw Issue("The names file could not be read, so it was left as it is.") }
    try Files.dir(file.deletingLastPathComponent())
    try JSONEncoder().encode(next).write(to: file, options: .atomic)
    try? Files.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    given = next
  }

  // MARK: Reading pictures

  /// Reads what has not been read yet, in this order, ahead of what was asked for before.
  func read(_ items: [Capture]) {
    var waiting = Set(queue.map(\.url))
    let new = items.compactMap { item -> (url: URL, kind: Snap.Kind)? in
      let url: URL, kind: Snap.Kind
      switch item {
      case .words: return nil
      case .snap(let snap): (url, kind) = (snap.url, snap.kind)
      case .prompt(let shelf, _):
        guard CaptureName.from(words: shelf.words) == nil, let shot = shelf.shots.first else { return nil }
        (url, kind) = (shot.url, Snap.Kind(rawValue: shot.url.pathExtension.lowercased()) ?? .picture)
      }
      guard url != current, !failed.contains(url), getxattr(url.path, Self.readNote, nil, 0, 0, 0) < 0,
        waiting.insert(url).inserted
      else { return nil }
      return (url, kind)
    }
    queue.insert(contentsOf: new, at: 0)
    guard worker == nil, !queue.isEmpty else { return }
    worker = Task(priority: .utility) { [weak self] in await self?.work() }
  }
  /// One at a time.
  private func work() async {
    while !queue.isEmpty {
      if busy() {
        try? await Task.sleep(nanoseconds: 300_000_000)
        continue
      }
      let job = queue.removeFirst()
      current = job.url
      do {
        let name = try await reader(job.url, job.kind)
        // An empty note says it was read and had nothing, so it is not read again.
        try Self.setNote(Self.readNote, name ?? "", job.url)
        if name != nil { changed() }
      } catch {
        // Not there, or it cannot be read or noted. Tried again after the next launch.
        failed.insert(job.url)
      }
      current = nil
    }
    worker = nil
  }

  // MARK: Notes on files

  /// Nil for no note and for an empty one.
  nonisolated static func note(_ key: String, _ url: URL) -> String? {
    let size = getxattr(url.path, key, nil, 0, 0, 0)
    guard size > 0 else { return nil }
    var bytes = [UInt8](repeating: 0, count: size)
    guard getxattr(url.path, key, &bytes, size, 0, 0) == size else { return nil }
    return String(bytes: bytes, encoding: .utf8)
  }
  private static func setNote(_ key: String, _ value: String?, _ url: URL) throws {
    let done: Bool
    if let value {
      let bytes = Array(value.utf8)
      done = setxattr(url.path, key, bytes, bytes.count, 0, 0) == 0
    } else {
      done = removexattr(url.path, key, 0) == 0 || errno == ENOATTR
    }
    guard done else { throw Issue("The name could not be saved with that file.") }
  }
}

/// Reads the text in a picture, or in one frame of a video, with the reader built into macOS.
/// What it reads is never logged.
enum PictureText {
  private static let queue = DispatchQueue(label: "local.opencapture.picture-text", qos: .utility)
  static func name(_ url: URL, _ kind: Snap.Kind) async throws -> String? {
    let image = try await kind == .video ? frame(url) : picture(url)
    return try await withCheckedThrowingContinuation { done in
      queue.async {
        done.resume(with: Result {
          CaptureName.from(lines: try lines(image), pixels: image.height)
        })
      }
    }
  }
  private static func picture(_ url: URL) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 2600,
      ] as CFDictionary)
    else { throw Issue("The picture could not be opened.") }
    return image
  }
  /// Early in the film, but not the first frame, which is often still settling.
  private static func frame(_ url: URL) async throws -> CGImage {
    let asset = AVURLAsset(url: url)
    let length = try await asset.load(.duration).seconds
    let maker = AVAssetImageGenerator(asset: asset)
    maker.appliesPreferredTrackTransform = true
    maker.maximumSize = CGSize(width: 2600, height: 2600)
    // Without these, any frame will do, and that is usually the first.
    maker.requestedTimeToleranceBefore = CMTime(seconds: 0.2, preferredTimescale: 600)
    maker.requestedTimeToleranceAfter = maker.requestedTimeToleranceBefore
    let at = CMTime(seconds: min(1.5, max(0, length / 3)), preferredTimescale: 600)
    return try await maker.image(at: at).image
  }
  static func lines(_ image: CGImage) throws -> [CaptureName.Line] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.automaticallyDetectsLanguage = true
    try VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? []).compactMap { found in
      guard let best = found.topCandidates(1).first else { return nil }
      let box = found.boundingBox
      return CaptureName.Line(
        text: best.string, height: box.height, top: 1 - box.midY, confidence: Double(best.confidence))
    }
  }
}

extension View {
  /// The typed text is kept apart from the capture, so closing the alert cannot lose it.
  @MainActor func renameAlert(_ item: Binding<Capture?>, text: Binding<String>, studio: Studio) -> some View {
    alert(
      "Rename", isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
      presenting: item.wrappedValue
    ) { wanted in
      TextField("Name", text: text)
      Button("Save") { studio.rename(wanted, to: text.wrappedValue) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("Leave it empty to use the automatic name. The file keeps its own name.")
    }.unsaved("name", item.wrappedValue != nil, studio)
  }
}

extension Studio {
  func rename(_ item: Capture, to name: String) {
    do { try names.rename(item, to: name) } catch { message = error.localizedDescription }
  }
}
