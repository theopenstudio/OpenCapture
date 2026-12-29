import AppKit
import DictationCore
import Foundation

struct FeedbackNote: Codable, Identifiable {
  var id = UUID()
  var date = Date()
  var category: String
  var text: String
  var version: String
}

enum DiagnosticEvent: String, Codable {
  case launched, permissionsChanged, modelsReady, modelFailure, recordingStarted, recordingFailed
  case paused, resumed, cancelling, kept, cancelled, transcribed, cleanupFallback, delivery, pasteBack, undo
  case processingFailed, libraryChanged, transformRequested, transformed, transformFailed
  case pictureFailed, promptPasted, microphoneStarted, microphoneOpened, microphoneQuiet, snapTaken, snapFailed
  case drafted, salvaged
  case demoSaved, demoFailed, sendKey, filmStarted, cameraJoined, filmMoved, filmNarrowed, filmWords
}

/// Only operational fields are accepted here. Transcript, clipboard and field content
/// have no representation in this schema.
struct DiagnosticLine: Codable {
  var time = Date()
  var event: DiagnosticEvent
  var session: UUID?
  var milliseconds: Int?
  var model: String?
  var outcome: String?
  var errorCode: Int?
  var microphone: Bool?
  var accessibility: Bool?
  var shortcuts: Bool?
  /// The loudest moment of a take without words or sound, to spot a silent microphone.
  var decibels: Int?
  /// The start of a video, in milliseconds after the key was pressed: when the recorder was
  /// asked, and when it knew what to film. `milliseconds` is its first picture.
  struct Steps: Codable, Equatable { var asked: Int, found: Int }
  var steps: Steps?
}

final class LocalDiagnostics: @unchecked Sendable {
  let directory: URL
  private let queue = DispatchQueue(label: "local.opencapture.diagnostics", qos: .utility)
  private let capacity: Int
  init(root: URL, capacity: Int = 512 * 1024) {
    directory = root.appendingPathComponent("Diagnostics", isDirectory: true)
    self.capacity = capacity
  }
  private var current: URL { directory.appendingPathComponent("events.jsonl") }
  private var previous: URL { directory.appendingPathComponent("previous.jsonl") }
  func append(_ line: DiagnosticLine) {
    queue.async { [self] in
      let fm = FileManager.default
      do {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        var bytes = try encoder.encode(line)
        bytes.append(10)
        try Files.dir(directory)
        if fm.fileExists(atPath: current.path) {
          let size = try current.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
          if size + bytes.count > capacity {
            if fm.fileExists(atPath: previous.path) { try fm.removeItem(at: previous) }
            try fm.moveItem(at: current, to: previous)
          }
        }
        if !fm.fileExists(atPath: current.path) {
          guard fm.createFile(atPath: current.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return }
        }
        let handle = try FileHandle(forWritingTo: current)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: bytes)
      } catch {
        NSLog("OpenCapture could not write its local diagnostic log (%ld).", (error as NSError).code)
      }
    }
  }
  func clear() throws {
    try queue.sync {
      for url in [previous, current] where FileManager.default.fileExists(atPath: url.path) {
        try FileManager.default.removeItem(at: url)
      }
    }
  }
  func recent() -> [DiagnosticLine] {
    queue.sync {
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .iso8601
      return [previous, current].compactMap { try? Data(contentsOf: $0) }
        .flatMap { $0.split(separator: 10).suffix(30).compactMap { try? decoder.decode(DiagnosticLine.self, from: Data($0)) } }
        .suffix(30).reversed()
    }
  }
}

struct StorageUsage: Sendable {
  var recordings = 0, library = 0, logs = 0, temporary = 0, drafts = 0, models = 0
  var prompts = 0, snaps = 0, demos = 0
  var total: Int { recordings + library + logs + temporary + drafts + models + prompts + snaps + demos }
  /// `snaps` are the files themselves: a chosen folder may hold much that is not ours.
  static func measure(root: URL, resources: URL, prompts: URL? = nil, snaps: [URL] = []) -> Self {
    let fm = FileManager.default
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
    func bytes(_ url: URL) -> Int {
      guard let attributes = try? url.resourceValues(forKeys: keys), attributes.isSymbolicLink != true else { return 0 }
      if attributes.isRegularFile == true { return attributes.fileSize ?? 0 }
      guard let files = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return 0 }
      var count = 0
      for case let child as URL in files {
        guard let v = try? child.resourceValues(forKeys: keys) else { continue }
        if v.isSymbolicLink == true { files.skipDescendants(); continue }
        if v.isRegularFile == true { count += v.fileSize ?? 0 }
      }
      return count
    }
    return Self(recordings: bytes(root.appendingPathComponent("Recordings")), library: bytes(root.appendingPathComponent("Library.json")),
      logs: bytes(root.appendingPathComponent("Diagnostics")), temporary: bytes(root.appendingPathComponent("Temporary")),
      drafts: bytes(root.appendingPathComponent("Drafts")),
      models: bytes(root.appendingPathComponent("Models")) + bytes(resources.appendingPathComponent("Models")),
      prompts: prompts.map(bytes) ?? 0, snaps: snaps.reduce(0) { $0 + bytes($1) },
      demos: bytes(root.appendingPathComponent("Demos")))
  }
}

enum DataRemoval {
  case audio(UUID), entry(UUID), prompt(UUID), allAudio, allEntries, allDrafts, logs, note(UUID)
  var title: String {
    switch self {
    case .audio: return "Delete this recording?"
    case .entry: return "Delete this dictation?"
    case .prompt: return "Delete this Magic Capture?"
    case .allAudio: return "Delete all retained audio?"
    case .allEntries: return "Delete all dictations?"
    case .allDrafts: return "Delete all drafts?"
    case .logs: return "Clear diagnostic logs?"
    case .note: return "Delete this feedback note?"
    }
  }
  var detail: String {
    switch self {
    case .audio, .allAudio: return "The audio files are permanently deleted. Transcripts, corrections and training approvals are kept."
    case .entry, .allEntries: return "This permanently deletes the selected transcripts, their recordings, corrections and approvals, and the Magic Captures they belong to. Previously exported files are yours to manage."
    case .prompt: return "This permanently deletes its words and circled pictures, here and in History. An agent that still has a link to one can no longer open it. Snaps it used stay in the Drive."
    case .allDrafts: return "This permanently deletes every recording in Drafts, with its pictures or video."
    case .logs: return "This removes all local diagnostic events."
    case .note: return "This permanently removes the saved note from this Mac."
    }
  }
}

extension Studio {
  var showsMenuIcon: Bool { library.preferences.showMenuBarIcon ?? true }
  func log(_ event: DiagnosticEvent, session: UUID? = nil, seconds: Double? = nil,
           model: String? = nil, outcome: String? = nil, errorCode: Int? = nil, decibels: Double? = nil,
           steps: DiagnosticLine.Steps? = nil) {
    guard library.preferences.diagnosticLogging ?? true else { return }
    diagnostics.append(DiagnosticLine(event: event, session: session,
      milliseconds: seconds.map { Int(($0 * 1000).rounded()) }, model: model, outcome: outcome, errorCode: errorCode,
      microphone: (event == .permissionsChanged || event == .launched) ? mic : nil,
      accessibility: (event == .permissionsChanged || event == .launched) ? access : nil,
      shortcuts: (event == .permissionsChanged || event == .launched) ? keysReady : nil,
      decibels: decibels.map { Int($0.rounded()) }, steps: steps))
  }
  func note(_ text: String, category: String) -> Bool {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty, value.count <= 4000 else { return false }
    var next = library
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development"
    next.feedback = [FeedbackNote(category: category, text: value, version: version)] + (next.feedback ?? [])
    return commit(next)
  }
  func recordingURL(_ filename: String) -> URL? {
    guard filename == (filename as NSString).lastPathComponent,
          filename.lowercased().hasSuffix(".wav"), !filename.hasPrefix(".") else { return nil }
    return root.appendingPathComponent("Recordings").appendingPathComponent(filename)
  }
  func remove(_ choice: DataRemoval) {
    guard canChangeData else { message = "Finish the current dictation before deleting data."; return }
    do {
      var next = library
      var files = [URL]()
      // What was said is in both places, so it goes from both.
      func drop(_ prompt: Shelf) {
        if shelf?.id == prompt.id { shelf = nil }
        if pastedShelf?.id == prompt.id { pastedShelf = nil }
        prompts.delete(prompt.id)
      }
      var choice = choice
      if case .prompt(let id) = choice {
        guard let prompt = prompts.prompts.first(where: { $0.id == id }) else { return }
        guard let take = prompt.take, next.entries.contains(where: { $0.id == take }) else {
          drop(prompt)
          dataRevision += 1
          return
        }
        choice = .entry(take)
      }
      switch choice {
      case .prompt: return
      case .logs:
        try diagnostics.clear()
        dataRevision += 1
        return
      case .allDrafts:
        drafts.deleteAll()
        dataRevision += 1
        return
      case .note(let id):
        next.feedback?.removeAll { $0.id == id }
      case .audio(let id), .entry(let id):
        guard let i = next.entries.firstIndex(where: { $0.id == id }) else { return }
        if let filename = next.entries[i].audioFile, let url = recordingURL(filename) { files.append(url) }
        if case .entry = choice {
          let removed = next.entries.remove(at: i)
          // Older prompts may contain a prior approved example. Rebuild those prompts
          // from the surviving settings before saving the deletion.
          scrubExample(from: &next, removed: removed)
        } else { next.entries[i].audioFile = nil }
      case .allAudio, .allEntries:
        let location = root.appendingPathComponent("Recordings")
        if Files.fm.fileExists(atPath: location.path) {
          files = try Files.fm.contentsOfDirectory(at: location, includingPropertiesForKeys: nil)
            .filter { recordingURL($0.lastPathComponent) != nil }
        }
        if case .allEntries = choice { next.entries.removeAll() }
        else { for i in next.entries.indices { next.entries[i].audioFile = nil } }
      }
      for url in files where Files.fm.fileExists(atPath: url.path) { try Files.fm.removeItem(at: url) }
      let before = library.entries.map(\.id)
      guard commit(next) else { return }
      let left = Set(library.entries.map(\.id))
      names.forget(before.filter { !left.contains($0) }.map(\.uuidString))
      if case .entry(let id) = choice {
        dismissReceipt()
        prompts.prompts.filter { $0.take == id }.forEach(drop)
      }
      if case .allEntries = choice {
        dismissReceipt()
        prompts.prompts.forEach(drop)
      }
      log(.libraryChanged, outcome: "deleted")
    } catch { message = "Could not finish deleting data. " + error.localizedDescription }
  }
  private func scrubExample(from next: inout Library, removed: Entry) {
    for i in next.entries.indices {
      let e = next.entries[i]
      if e.instruction.contains("\nExample of this writer's editing preference: " + String(removed.clean.prefix(170)) + " → ") {
        next.entries[i].instruction = FormatterEngine.prompt(e.mode, e.profile, terms: e.dictionary)
      }
    }
  }
}
