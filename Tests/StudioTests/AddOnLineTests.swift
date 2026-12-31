import DictationCore
import Foundation
import Testing

@testable import Studio

/// The add-on's end of the line: a real socket, and no app.
@MainActor final class FakeAddOn {
  let fd: Int32
  private(set) var heard = [String](), gone = false
  private var partial = [UInt8]()

  init?(_ path: String) {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    let s = socket(AF_UNIX, SOCK_STREAM, 0)
    let done = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard done == 0 else {
      Darwin.close(s)
      return nil
    }
    var on: Int32 = 1
    setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    _ = fcntl(s, F_SETFL, O_NONBLOCK)
    fd = s
  }
  func say(_ text: String) {
    let bytes = Array(text.utf8)
    #expect(bytes.withUnsafeBytes { send(fd, $0.baseAddress, $0.count, 0) } == bytes.count)
  }
  /// Takes in what has arrived.
  func read() {
    var buffer = [UInt8](repeating: 0, count: 8192)
    while !gone {
      let count = recv(fd, &buffer, buffer.count, 0)
      if count == 0 { gone = true }
      guard count > 0 else { return }
      for byte in buffer[0..<count] {
        if byte == UInt8(ascii: "\n") {
          heard.append(String(decoding: partial, as: UTF8.self))
          partial = []
        } else {
          partial.append(byte)
        }
      }
    }
  }
  func close() {
    Darwin.close(fd)
    gone = true
  }
}

/// An add-on that takes jobs, installed in a folder of its own, and what stands in for macOS.
@MainActor final class AddOnBench {
  let root = temporaryFolder().resolvingSymlinksInPath()
  /// Where the sockets go. Short, as their paths have little room.
  let sockets = URL(fileURLWithPath: NSTemporaryDirectory())
    .appendingPathComponent("oct-" + String(UUID().uuidString.prefix(8)))
  let system = FakeSystem()
  private(set) var addOns: AddOns!
  private(set) var clients = [FakeAddOn]()
  /// What it says as soon as it has connected. Nil means that it never connects.
  var greeting: String? = "state ready\n"

  init(
    wait: Double = 10, command: Bool = false, preview: Bool = false, stream: Bool = false,
    peer: @escaping @Sendable (Int32, URL) -> Bool = { _, _ in true }
  ) async throws {
    try Files.dir(sockets)
    try AddOnTests.bundle(
      "Helper", in: root.appendingPathComponent("AddOns"), changes: ["OpenCaptureAddOn": 2, "OpenCaptureCommandMode": command,
        "OpenCaptureCommandPreview": preview, "OpenCaptureCommandStream": stream])
    addOns = AddOns(
      root: root, system: system, trusted: { _ in true }, peer: peer, temporary: sockets,
      wait: wait)
    system.onOpen = { [weak self] arguments in
      guard let self, let greeting = self.greeting, let path = arguments.last,
        let client = FakeAddOn(path)
      else { return }
      client.say(greeting)
      self.clients.append(client)
    }
    await addOns.start()
  }
  var helper: AddOn { addOns.list[0] }
  var client: FakeAddOn { clients[clients.count - 1] }
  var heard: [String] {
    clients.forEach { $0.read() }
    return clients.flatMap(\.heard)
  }
  var folders: [String] {
    (try? Files.fm.contentsOfDirectory(atPath: sockets.path)) ?? ["?"]
  }
  func end() {
    addOns.stop()
    clients.forEach { if !$0.gone { $0.close() } }
    try? Files.fm.removeItem(at: root)
    try? Files.fm.removeItem(at: sockets)
  }
  func until(_ what: () -> Bool, _ line: Int = #line) async throws {
    for _ in 0..<800 where !what() { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(what(), "line \(line)")
  }
  func says(_ state: AddOnState) async throws {
    client.say("state \(state.rawValue)\n")
    try await until { addOns.states[helper.id] == state }
  }
}

@Suite(.serialized) @MainActor struct AddOnLineTests {
  @Test func itStartsAtTheFirstNeedAndSpeaksOverItsOwnSocket() async throws {
    let b = try await AddOnBench()
    defer { b.end() }
    #expect(b.system.opened.isEmpty && b.folders.isEmpty)
    b.greeting = nil
    b.addOns.turn(true, b.helper)
    try await b.until { !b.system.opened.isEmpty }
    let arguments = try #require(b.system.opened.first?.arguments)
    #expect(arguments.count == 4 && Array(arguments.prefix(3)) == ["--add-on", "\(getpid())", "--socket"])
    #expect(b.system.opened.first?.new == true)
    let path = arguments[3], folder = (path as NSString).deletingLastPathComponent
    #expect(path.hasPrefix(b.sockets.path + "/oc-") && path.utf8.count < 104)
    let mode = try Files.fm.attributesOfItem(atPath: folder)[.posixPermissions] as? Int
    #expect(mode == 0o700)
    let client = try #require(FakeAddOn(path))
    defer { client.close() }
    // Nothing of the socket stays behind once the line is there.
    try await b.until {
      client.read()
      return client.heard == ["on"]
    }
    #expect(b.folders.isEmpty)
    client.say("state ready\n")
    #expect(await b.addOns.job("Tidy up.", b.helper) == .sent)
    await b.addOns.open(b.helper)
    b.addOns.stop()
    try await b.until {
      client.read()
      return client.gone
    }
    #expect(client.heard == ["on", "job Tidy up.", "open", "off", "quit"])
    #expect(b.system.opened.count == 1 && b.system.copies[0].asked && b.folders.isEmpty)
    // After that nothing starts it.
    #expect(await b.addOns.job("More.", b.helper) == .unreachable)
    await b.addOns.open(b.helper)
    #expect(b.system.opened.count == 1)
  }

  @Test func theRowInTheListStartsItAndAsksItToShow() async throws {
    let b = try await AddOnBench()
    defer { b.end() }
    await b.addOns.open(b.helper)
    try await b.until { b.heard == ["open"] }
    await b.addOns.open(b.helper)
    try await b.until { b.heard == ["open", "open"] }
    #expect(b.system.opened.count == 1)
  }

  @Test func wordsBecomeOneLineOfAtMostFourThousandBytes() async throws {
    #expect(AddOnLine.plain(" a\r\nb\u{2028}c\td\u{0}\u{7}e\n") == "a b c d e")
    let b = try await AddOnBench()
    defer { b.end() }
    #expect(await b.addOns.job("first\nsecond", b.helper) == .sent)
    // "job " and the words, counted in bytes.
    let most = String(repeating: "é", count: 1998)
    #expect(await b.addOns.job(most, b.helper) == .sent)
    #expect(await b.addOns.job(most + "a", b.helper) == .tooLong)
    try await b.until { b.heard.count == 2 }
    #expect(b.heard == ["job first second", "job " + most] && b.heard[1].utf8.count == 4000)
  }

  @Test func whatIsBeingHeardKeepsItsLastPart() async throws {
    #expect(AddOnLine.hearing("") == "hearing")
    #expect(AddOnLine.hearing("one\ntwo") == "hearing one two")
    let long = AddOnLine.hearing(String(repeating: "wörd ", count: 1000) + "end")
    #expect(long.utf8.count <= 4000 && long.utf8.count > 3990)
    #expect(long.hasPrefix("hearing wörd ") && long.hasSuffix(" wörd end"))
    let solid = AddOnLine.hearing(String(repeating: "é", count: 4000))
    #expect(solid.utf8.count == 4000 && solid.hasSuffix("é"))
  }

  @Test func aJobThatIsTooLongStartsNothing() async throws {
    let b = try await AddOnBench()
    defer { b.end() }
    #expect(await b.addOns.job(String(repeating: "a", count: 3997), b.helper) == .tooLong)
    #expect(b.system.opened.isEmpty)
  }

  @Test func aJobGoesWhateverItSaysItIsDoing() async throws {
    let b = try await AddOnBench()
    defer { b.end() }
    b.addOns.turn(true, b.helper)
    try await b.until { b.addOns.states[b.helper.id] == .ready }
    for state in [AddOnState.working, .paused, .asks] {
      try await b.says(state)
      #expect(await b.addOns.job("Now this.", b.helper) == .sent)
    }
    try await b.until { b.heard == ["on"] + Array(repeating: "job Now this.", count: 3) }
  }

  @Test func unknownAndOverlongLinesFromItAreIgnored() async throws {
    let b = try await AddOnBench()
    defer { b.end() }
    b.addOns.turn(true, b.helper)
    try await b.until { b.addOns.states[b.helper.id] == .ready }
    let long = "state working" + String(repeating: " ", count: 200)
    b.client.say("hello\nstate sleeping\n" + long + "\nstate asks\n")
    try await b.until { b.addOns.states[b.helper.id] == .asks }
    // Cut in two, as a socket may.
    b.client.say(long)
    b.client.say("\nstate pau")
    b.client.say("sed\n")
    try await b.until { b.addOns.states[b.helper.id] == .paused }
  }

  @Test func oneThatEndedIsStartedAgainOnANewSocket() async throws {
    let b = try await AddOnBench()
    defer { b.end() }
    #expect(await b.addOns.job("One.", b.helper) == .sent)
    try await b.until { b.heard == ["job One."] }
    b.client.close()
    b.system.copies[0].isTerminated = true
    try await b.until { b.addOns.states[b.helper.id] == nil }
    #expect(b.folders.isEmpty)
    #expect(await b.addOns.job("Two.", b.helper) == .sent)
    #expect(b.system.opened.count == 2)
    #expect(b.system.opened[0].arguments.last != b.system.opened[1].arguments.last)
    try await b.until {
      b.client.read()
      return b.client.heard == ["job Two."]
    }
  }

  @Test func oneThatEndedUnnoticedIsStartedAgainByTheNextJob() async throws {
    let b = try await AddOnBench()
    defer { b.end() }
    #expect(await b.addOns.job("One.", b.helper) == .sent)
    b.client.close()
    #expect(await b.addOns.job("Two.", b.helper) == .sent)
    #expect(b.clients.count == 2)
  }

  @Test func oneThatNeverConnectsIsGivenUpOnAndCleanedAway() async throws {
    let b = try await AddOnBench(wait: 0.2)
    defer { b.end() }
    b.greeting = nil
    #expect(await b.addOns.job("One.", b.helper) == .unreachable)
    #expect(b.folders.isEmpty && b.system.copies[0].asked)
    b.greeting = "state ready\n"
    #expect(await b.addOns.job("Two.", b.helper) == .sent)
  }

  @Test func aSocketPathWithNoRoomIsNotTried() async throws {
    let b = try await AddOnBench()
    defer { b.end() }
    let deep = b.sockets.appendingPathComponent(String(repeating: "x", count: 100))
    try Files.dir(deep)
    let addOns = AddOns(
      root: b.root, system: b.system, trusted: { _ in true }, temporary: deep)
    await addOns.start()
    #expect(await addOns.job("One.", try #require(addOns.helper)) == .unreachable)
    #expect(b.system.opened.isEmpty)
    #expect(try Files.fm.contentsOfDirectory(atPath: deep.path).isEmpty)
  }

  private final class Count: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int {
      lock.withLock {
        value += 1
        return value
      }
    }
  }

  @Test func anyoneElseIsTurnedAwayAndTheAddOnCanStillCome() async throws {
    let asked = Count()
    let b = try await AddOnBench(peer: { _, _ in asked.next() > 1 })
    defer { b.end() }
    b.addOns.turn(true, b.helper)
    try await b.until { !b.clients.isEmpty }
    let stranger = b.client
    try await b.until {
      stranger.read()
      return stranger.gone
    }
    #expect(stranger.heard.isEmpty && !b.folders.isEmpty)
    let path = try #require(b.system.opened.first?.arguments.last)
    let client = try #require(FakeAddOn(path))
    defer { client.close() }
    try await b.until {
      client.read()
      return client.heard == ["on"]
    }
  }

  // MARK: The check of the other side

  /// A real connection from a program with a certificate of its own: the system's netcat.
  @Test func theCheckWantsTheCertificateAndTheBundle() async throws {
    let tool = URL(fileURLWithPath: "/usr/bin/nc")
    let leaf = try #require(AddOnSignature.code(tool).flatMap(AddOnSignature.leaf))
    let other = String(repeating: "ab", count: 20)
    let elsewhere = URL(fileURLWithPath: "/bin/ls")
    let seen = Seen()
    let b = try await AddOnBench(peer: { fd, _ in
      seen.add([
        AddOnPeer.isAddOn(fd, at: tool, signedBy: leaf),
        AddOnPeer.isAddOn(fd, at: tool, signedBy: other),
        AddOnPeer.isAddOn(fd, at: tool, signedBy: nil),
        AddOnPeer.isAddOn(fd, at: elsewhere, signedBy: leaf),
      ])
      return AddOnPeer.isAddOn(fd, at: tool, signedBy: leaf)
    })
    defer { b.end() }
    let netcat = Process(), input = Pipe(), output = Pipe()
    netcat.executableURL = tool
    netcat.standardInput = input
    netcat.standardOutput = output
    netcat.standardError = FileHandle.nullDevice
    defer { if netcat.isRunning { netcat.terminate() } }
    b.greeting = nil
    b.system.onOpen = { arguments in
      netcat.arguments = ["-U", arguments[3]]
      try? netcat.run()
    }
    b.addOns.turn(true, b.helper)
    try await b.until { !seen.all.isEmpty }
    #expect(seen.all == [[true, false, false, false]])
    let first = await Task.detached { output.fileHandleForReading.availableData }.value
    #expect(String(decoding: first, as: UTF8.self) == "on\n")
  }

  private final class Seen: @unchecked Sendable {
    private let lock = NSLock()
    private var value = [[Bool]]()
    func add(_ answers: [Bool]) { lock.withLock { value.append(answers) } }
    var all: [[Bool]] { lock.withLock { value } }
  }

}
