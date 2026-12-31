import AVFoundation
import CryptoKit
import DictationCore
import FluidAudio
import Foundation

struct Issue: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}
/// The take holds no words, so retrying it can never produce text.
struct NoSpeech: LocalizedError {
  var errorDescription: String? { "No speech heard. Check the microphone and try again." }
  static func matches(_ error: Error) -> Bool {
    if error is NoSpeech { return true }
    if case ASRError.invalidAudioData = error { return true }
    return false
  }
}
struct Model: Decodable, Identifiable, Equatable {
  let name: String, file: String, bytes: Int, sha256: String, url: URL
  var id: String { file }
  var size: String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
}
enum Files {
  static let fm = FileManager.default
  static let root = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Stilltype", isDirectory: true)
  static let resources = Bundle.main.resourceURL ?? Bundle.main.bundleURL
  static let installed = root.appendingPathComponent("Models", isDirectory: true)
  static func dir(_ url: URL) throws {
    try fm.createDirectory(
      at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  }
  static func model(_ m: Model, resources base: URL = resources) -> URL? {
    [
      base.appendingPathComponent("Models").appendingPathComponent(m.file),
      installed.appendingPathComponent(m.file),
    ].first { fm.fileExists(atPath: $0.path) }
  }
  static func catalog(_ base: URL = resources) throws -> [Model] {
    try JSONDecoder().decode(
      [Model].self, from: Data(contentsOf: base.appendingPathComponent("Models.json")))
  }
  static func install(_ m: Model) async throws {
    try dir(installed)
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    let (temp, response) = try await session.download(from: m.url)
    defer { try? fm.removeItem(at: temp) }
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw Issue("Model download failed. Check your connection and try again.")
    }
    let f = try FileHandle(forReadingFrom: temp)
    defer { try? f.close() }
    var digest = SHA256()
    while let part = try f.read(upToCount: 4 * 1024 * 1024), !part.isEmpty {
      digest.update(data: part)
    }
    guard digest.finalize().map({ String(format: "%02x", $0) }).joined() == m.sha256 else {
      throw Issue("Model integrity check failed. Please download again.")
    }
    let dest = installed.appendingPathComponent(m.file)
    if !fm.fileExists(atPath: dest.path) { try fm.moveItem(at: temp, to: dest) }
  }
}

actor SpeechEngine {
  private var manager: AsrManager?
  func prepare(folder: URL) async throws {
    guard manager == nil else { return }
    let models = try AsrModels.loadLocal(from: folder, version: .v3, encoderPrecision: .int8V2)
    let model = AsrManager(config: .default)
    try await model.loadModels(models)
    manager = model
  }
  func transcribe(_ file: URL) async throws -> (text: String, words: [SpokenWord]) {
    guard let manager else { throw Issue("Speech recognition is still warming up.") }
    var state = try TdtDecoderState(decoderLayers: await manager.decoderLayerCount)
    return try Self.heard(await manager.transcribe(file, decoderState: &state))
  }
  /// The sound of a take that is still being said.
  func transcribe(_ sound: AVAudioPCMBuffer) async throws -> (text: String, words: [SpokenWord]) {
    guard let manager else { throw Issue("Speech recognition is still warming up.") }
    var state = try TdtDecoderState(decoderLayers: await manager.decoderLayerCount)
    return try Self.heard(await manager.transcribe(sound, decoderState: &state))
  }
  private static func heard(_ result: ASRResult) throws -> (text: String, words: [SpokenWord]) {
    let text = result.text.trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty else { throw NoSpeech() }
    return (text, words(result.tokenTimings ?? []))
  }
  /// Tokens are word pieces. A leading space or "▁" starts a new word.
  static func words(_ tokens: [TokenTiming]) -> [SpokenWord] {
    var words = [(text: String, start: Double, end: Double)]()
    for token in tokens {
      let piece = token.token.replacingOccurrences(of: "▁", with: " ")
      let text = piece.trimmingCharacters(in: .whitespaces)
      if piece.hasPrefix(" ") || words.isEmpty {
        words.append((text, token.startTime, token.endTime))
      } else {
        words[words.count - 1].text += text
        words[words.count - 1].end = token.endTime
      }
    }
    return words.filter { !$0.text.isEmpty }.map { SpokenWord($0.text, $0.start, $0.end) }
  }
}

// All inference traffic uses a filesystem socket in an owner-only directory.
// Requests are serialized on this actor so model switches cannot mix responses.
actor CleanupEngine {
  private var child: Process?
  private var parentSignal: FileHandle?
  private var folder: URL?
  private var current: URL?
  private var socket: String { folder!.appendingPathComponent("model.sock").path }
  func stop() {
    if let parentSignal {
      try? parentSignal.close()
    } else if let child, child.isRunning {
      child.terminate()
    }
    parentSignal = nil
    if let folder { try? Files.fm.removeItem(at: folder) }
    current = nil
    child = nil
    folder = nil
  }
  func prepare(model: URL, runtime: URL) throws {
    try Task.checkCancellation()
    if current == model, child?.isRunning == true { return }
    stop()
    let d = URL(fileURLWithPath: "/tmp", isDirectory: true).appendingPathComponent(
      "opencapture-" + UUID().uuidString)
    try Files.dir(d)
    folder = d
    let p = Process()
    p.executableURL = runtime
    p.arguments = [
      "--model", model.path, "--host", socket, "--offline", "--no-webui", "--log-disable",
      "--reasoning", "off", "--ctx-size", "8192", "--parallel", "1", "--n-gpu-layers", "99",
    ]
    let supervisor = runtime.deletingLastPathComponent().appendingPathComponent("OpenCapture Model Supervisor")
    if Files.fm.isExecutableFile(atPath: supervisor.path) {
      let pipe = Pipe()
      p.executableURL = supervisor
      p.arguments = [runtime.path] + (p.arguments ?? [])
      p.standardInput = pipe
      parentSignal = pipe.fileHandleForWriting
    } else {
      p.standardInput = FileHandle.nullDevice
    }
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do {
      try p.run()
      child = p
      for _ in 0..<400 {
        try Task.checkCancellation()
        guard p.isRunning else {
          throw Issue("Cleanup engine exited while loading \(model.lastPathComponent).")
        }
        if Files.fm.fileExists(atPath: socket), (try? request("health", nil, timeout: 1)) != nil {
          current = model
          return
        }
        Thread.sleep(forTimeInterval: 0.12)
      }
      throw Issue("Cleanup model took too long to load.")
    } catch {
      stop()
      throw error
    }
  }
  private func request(_ route: String, _ body: Data?, timeout: Int) throws -> Data {
    let p = Process()
    let out = Pipe()
    let input = Pipe()
    let finished = DispatchSemaphore(value: 0)
    p.terminationHandler = { _ in finished.signal() }
    p.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
    var args = [
      "-q", "--silent", "--fail", "--noproxy", "*", "--max-time", "\(timeout)", "--unix-socket",
      socket, "http://localhost/" + route,
    ]
    if body != nil { args += ["-H", "Content-Type: application/json", "--data-binary", "@-"] }
    p.arguments = args
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    p.standardInput = input
    try p.run()
    if let body { try input.fileHandleForWriting.write(contentsOf: body) }
    try input.fileHandleForWriting.close()
    // A cancelled task drops the request at once, and the server then stops working on it.
    var data = Data()
    var answer = pollfd(
      fd: out.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
    while true {
      if Task.isCancelled {
        p.terminate()
        throw CancellationError()
      }
      guard poll(&answer, 1, 50) > 0 else { continue }
      let part = out.fileHandleForReading.availableData
      if part.isEmpty { break }
      data.append(part)
    }
    guard finished.wait(timeout: .now() + 2) == .success else {
      throw Issue("Local worker connection did not close.")
    }
    guard p.terminationStatus == 0 else { throw Issue("Local cleanup worker is unavailable.") }
    return data
  }
  /// Runs the Reshape node on the model that `prepare` loaded.
  func reshape(_ text: String, request ask: String) throws -> String {
    try Task.checkCancellation()
    guard folder != nil else { throw Issue("The model is not loaded.") }
    let body = try JSONSerialization.data(withJSONObject: [
      "messages": [
        ["role": "system", "content": ReshapeNode.prompt],
        ["role": "user", "content": ReshapeNode.message(request: ask, text: text)],
      ],
      "temperature": 0, "seed": 7, "max_tokens": 3000,
      "chat_template_kwargs": ["enable_thinking": false],
    ])
    let data = try request("v1/chat/completions", body, timeout: 60)
    let result = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let choice = (result?["choices"] as? [[String: Any]])?.first
    guard
      let value = ReshapeNode.accept(
        (choice?["message"] as? [String: Any])?["content"] as? String ?? "",
        finishReason: choice?["finish_reason"] as? String)
    else { throw Issue("The model did not return usable text.") }
    return value
  }
  static let unavailable = "unavailable"
  /// The reason in words, for the history and the notice.
  static func says(_ reason: String) -> String {
    reason == unavailable
      ? "Cleanup unavailable · light rules used" : "Faithfulness check kept original wording"
  }
  /// What to use, and the reason the model's words were not used where they were not.
  func edit(_ raw: String, mode: Mode, terms: [Term], instruction: String) throws -> (
    String, String?
  ) {
    let base = FormatterEngine.baseline(raw, mode: mode, terms: terms)
    guard mode != .verbatim, !base.isEmpty else { return (base, nil) }
    guard child?.isRunning == true else { return (base, Self.unavailable) }
    var renderedLines = [String]()
    var refused: CleanupRefusal?
    for line in base.components(separatedBy: "\n") {
      var chunks = [String]()
      var pending = ""
      for word in line.split(separator: " ") {
        if !pending.isEmpty && pending.count + word.count > 1800 {
          chunks.append(pending)
          pending = ""
        }
        pending += (pending.isEmpty ? "" : " ") + word
      }
      if !pending.isEmpty { chunks.append(pending) }
      var renderedChunks = [String]()
      for chunk in chunks {
        try Task.checkCancellation()
        let messages = [
          ["role": "system", "content": instruction], ["role": "user", "content": chunk],
        ]
        let body = try JSONSerialization.data(withJSONObject: [
          "messages": messages, "temperature": 0, "seed": 7,
          "max_tokens": min(2600, max(96, chunk.utf8.count + 40)),
          "chat_template_kwargs": ["enable_thinking": false],
        ])
        let data = try request("v1/chat/completions", body, timeout: 100)
        let result = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let choice = (result?["choices"] as? [[String: Any]])?.first
        let value = ((choice?["message"] as? [String: Any])?["content"] as? String ?? "")
        let checked = FormatterEngine.accept(value, for: chunk, terms: terms)
        let whole = choice?["finish_reason"] as? String == "stop"
        renderedChunks.append(whole ? checked.text ?? chunk : chunk)
        refused = refused ?? (whole ? checked.refusal : .length)
      }
      renderedLines.append(renderedChunks.joined(separator: " "))
    }
    return (renderedLines.joined(separator: "\n"), refused?.rawValue)
  }
}
