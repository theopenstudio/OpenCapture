import AppKit
import DictationCore
import Foundation
import Testing

@testable import Studio

/// Stands in for the local model server: the same socket and routes, and it answers only when told.
private let fakeModel = """
  #!/usr/bin/python3
  import os, select, socket, sys, time

  here = os.path.dirname(os.path.abspath(__file__))
  def note(line):
      with open(os.path.join(here, "log"), "a") as log:
          log.write(line + "\\n")
  def has(name):
      return os.path.exists(os.path.join(here, name))

  note("pid %d" % os.getpid())
  while has("hold-load"):
      time.sleep(0.02)
  server = socket.socket(socket.AF_UNIX)
  server.bind(sys.argv[sys.argv.index("--host") + 1])
  server.listen(8)

  def reply(client, body):
      client.sendall(b"HTTP/1.1 200 OK\\r\\nContent-Length: %d\\r\\nConnection: close\\r\\n\\r\\n%s" % (len(body), body))
      client.close()

  while True:
      client, _ = server.accept()
      head = client.recv(65536)
      if b"/health" in head:
          reply(client, b"{}")
          continue
      note("asked")
      client.settimeout(0.05)
      while True:
          if has("answer"):
              reply(client, b'{"choices":[{"message":{"content":"Shorter words"},"finish_reason":"stop"}]}')
              note("answered")
              break
          try:
              if not client.recv(65536):
                  note("dropped")
                  client.close()
                  break
          except socket.timeout:
              pass

  """

/// A card with words on it, and a model that is changing them.
@MainActor private final class ChangeBench {
  static let words = "These are the words as they were spoken"
  let folder = FileManager.default.temporaryDirectory
    .appendingPathComponent("OpenCapture-stop-" + UUID().uuidString)
  let board = NSPasteboard(name: .init("OpenCapture-stop-" + UUID().uuidString))
  let s: Studio
  init() throws {
    let resources = folder.appendingPathComponent("Resources")
    try Files.dir(resources.appendingPathComponent("Models"))
    let file = "Qwen3.5-2B-Q4_K_M.gguf"
    try Data().write(to: resources.appendingPathComponent("Models/" + file))
    try Data(
      "[{\"name\":\"Fake\",\"file\":\"\(file)\",\"bytes\":0,\"sha256\":\"\",\"url\":\"file:///none\"}]"
        .utf8
    ).write(to: resources.appendingPathComponent("Models.json"))
    try Data(file.utf8).write(to: resources.appendingPathComponent("DefaultModel.txt"))
    let runtime = resources.appendingPathComponent("fake-model")
    try Data(fakeModel.utf8).write(to: runtime)
    try FileManager.default.setAttributes(
      [.posixPermissions: 0o700], ofItemAtPath: runtime.path)
    s = Studio(root: folder.appendingPathComponent("Library"), resources: resources, runtime: runtime)
    s.clipboard = Clipboard(board)
    s.defaults = UserDefaults(suiteName: folder.lastPathComponent)!
    s.warming = true  // No speech model is wanted here.
    s.launch(interactive: false)
  }
  func end() async {
    await s.reshaper.stop()
    await s.shutdown()
    board.releaseGlobally()
    UserDefaults.standard.removePersistentDomain(forName: folder.lastPathComponent)
    try? FileManager.default.removeItem(at: folder)
  }
  func flag(_ name: String) throws {
    try Data().write(to: folder.appendingPathComponent("Resources/" + name))
  }
  var log: [String] {
    let url = folder.appendingPathComponent("Resources/log")
    return ((try? String(contentsOf: url, encoding: .utf8)) ?? "")
      .split(separator: "\n").map(String.init)
  }
  var serverRuns: Bool {
    guard let line = log.last(where: { $0.hasPrefix("pid ") }), let pid = pid_t(line.dropFirst(4))
    else { return false }
    return kill(pid, 0) == 0
  }
  /// Far less than the 60 seconds a request may take.
  func until(_ what: () -> Bool) async throws {
    for _ in 0..<500 where !what() { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(what())
  }
  func ask() {
    _ = s.clipboard.put(Self.words)
    s.previewText = Self.words
    s.receipt = "Copied"
    s.startCountdown(6)
    s.addWords()
    s.addition = "shorter"
    s.submitWords()
    #expect(s.working)
  }
  func escape() -> Bool {
    let taken = s.keys.route(.down(53, 0, false))
    _ = s.keys.route(.up(53))
    return taken
  }
  var untouched: Bool {
    s.previewText == Self.words && board.string(forType: .string) == Self.words
  }
}

@Suite(.serialized) @MainActor struct StopChangeTests {
  @Test func aChangeThatIsLeftAloneArrives() async throws {
    let b = try ChangeBench()
    try b.flag("answer")
    b.ask()
    try await b.until { !b.s.working }
    #expect(b.s.receipt == "Changed and copied" && b.s.previewText == "Shorter words")
    #expect(b.board.string(forType: .string) == "Shorter words")
    await b.end()
  }
  @Test func escStopsAChangeAndTheModel() async throws {
    let b = try ChangeBench()
    b.ask()
    try await b.until { b.log.contains("asked") }
    #expect(b.escape())
    try await b.until { !b.s.working }
    #expect(b.s.receipt == "Stopped · kept as it was" && b.untouched)
    // Nothing else wants the model, so its process goes.
    try await b.until { !b.serverRuns }
    // The card closes on the normal countdown.
    #expect(b.s.receiptSpan == 6 && b.s.showsResult)
    b.s.receiptUntil = b.s.uptime
    b.s.tick(interactive: false)
    #expect(b.s.receipt.isEmpty && !b.s.showsResult)
    await b.end()
  }
  @Test func aModelStillWantedDropsTheRequest() async throws {
    let b = try ChangeBench()
    // A dictation that is about to be transformed keeps the model loaded.
    b.s.reshapeReady = Task { "Fake" }
    b.ask()
    try await b.until { b.log.contains("asked") }
    #expect(b.escape())
    try await b.until { b.log.contains("dropped") }
    #expect(b.serverRuns && !b.log.contains("answered") && b.untouched)
    await b.end()
  }
  @Test func escStopsAModelThatIsStillLoading() async throws {
    let b = try ChangeBench()
    try b.flag("hold-load")
    b.ask()
    try await b.until { b.serverRuns }
    #expect(b.escape())
    try await b.until { !b.serverRuns }
    #expect(b.s.receipt == "Stopped · kept as it was" && b.untouched && !b.log.contains("asked"))
    await b.end()
  }
  @Test func anAnswerThatArrivesAfterEscChangesNothing() async throws {
    let b = try ChangeBench()
    b.ask()
    try await b.until { b.log.contains("asked") }
    try b.flag("answer")
    // The model has answered and the app has not looked yet: the main thread is held here.
    for _ in 0..<500 where !b.log.contains("answered") { usleep(10_000) }
    usleep(500_000)
    b.s.act(.cancel)
    try await Task.sleep(nanoseconds: 500_000_000)
    #expect(b.s.receipt == "Stopped · kept as it was" && b.untouched && !b.s.working)
    await b.end()
  }
  @Test func escIsOursOnlyWhileWordsAreChanging() async throws {
    let b = try ChangeBench()
    let own = BindingKey(1, 47)
    b.s.keys.bindings[.cancel] = own
    b.s.previewText = ChangeBench.words
    b.s.receipt = "Copied"
    // A card that is only on show leaves both keys to the app in front.
    #expect(!b.escape())
    #expect(!b.s.keys.route(.down(47, 1, false)))
    #expect(!b.s.keys.route(.up(47)))
    for press in [(53, 0), (47, 1)] {
      b.ask()
      #expect(b.s.keys.route(.down(press.0, press.1, false)))
      try await b.until { !b.s.working }
      // The same press stays ours: its repeats and its release.
      #expect(b.s.keys.route(.down(press.0, press.1, true)))
      #expect(b.s.keys.route(.up(press.0)))
      #expect(b.s.receipt == "Stopped · kept as it was" && b.untouched)
      #expect(!b.s.keys.route(.down(press.0, press.1, false)))
      #expect(!b.s.keys.route(.up(press.0)))
    }
    await b.end()
  }
}
