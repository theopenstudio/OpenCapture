import Foundation
import Security

/// What an add-on that takes jobs says it is doing.
enum AddOnState: String, Sendable { case ready, working, paused, asks }

/// What became of the words said for one.
enum JobResult: Equatable, Sendable { case sent, tooLong, unreachable }

/// Is the program at the other end of a socket this add-on, signed like us?
enum AddOnPeer {
  /// Looked up by the audit token, which unlike a process ID is never another program's.
  static func code(_ fd: Int32) -> SecCode? {
    var token = audit_token_t(), size = socklen_t(MemoryLayout<audit_token_t>.size)
    guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 else { return nil }
    let audit = withUnsafeBytes(of: &token) { Data($0) }
    var code: SecCode?
    let attributes = [kSecGuestAttributeAudit: audit] as CFDictionary
    guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess
    else { return nil }
    return code
  }
  static func isAddOn(_ fd: Int32, at app: URL, signedBy leaf: String?) -> Bool {
    var requirement: SecRequirement?, onDisk: SecStaticCode?, path: CFURL?
    guard let leaf, let code = code(fd),
      SecRequirementCreateWithString("certificate leaf = H\"\(leaf)\"" as CFString, [], &requirement)
        == errSecSuccess,
      SecCodeCheckValidity(code, [], requirement) == errSecSuccess,
      SecCodeCopyStaticCode(code, [], &onDisk) == errSecSuccess, let onDisk,
      SecCodeCopyPath(onDisk, [], &path) == errSecSuccess, let path = path as URL?
    else { return false }
    return path.resolvingSymlinksInPath().path == app.resolvingSymlinksInPath().path
  }
}

/// The line to an add-on that takes jobs. OpenCapture listens on a socket in a folder that only
/// this user can open, starts the add-on with its path, and talks to nothing but that add-on.
/// Nothing here waits for the other side.
@MainActor final class AddOnLine {
  /// The most bytes a line may have, to it and from it, without the line end.
  static let longest = 4000, longestHeard = 200

  /// One start of the add-on, and the line to it.
  private final class Session {
    var folder: String?, listening: DispatchSourceRead?, reading: DispatchSourceRead?
    var fd: Int32 = -1
    var app: URL?, opened = false
    /// What it gets as soon as it is there.
    var queued = [String]()
    /// A released command may still be transcribing when the next begins.
    var streams = Set<Int>()
    var unsent = [UInt8](), waits = false
    var heard = [UInt8](), overlong = false
  }

  private let system: any AddOnSystem
  /// The bundle to start, checked now. Nil when it may not be started.
  private let bundle: () async -> URL?
  private let copies: (URL) -> [any AddOnProcess]
  private let peer: @Sendable (Int32, URL) -> Bool
  private let temporary: URL, wait: Double
  private var current: Session?
  private var stopped = false
  /// Jobs are being taken for it.
  private var taking = false
  var changed: (AddOnState?) -> Void = { _ in }
  /// It was gone while jobs were being taken. True when it had connected.
  var lost: (Bool) -> Void = { _ in }
  /// Nil until the add-on says, and again when it is gone.
  private(set) var state: AddOnState? { didSet { if state != oldValue { changed(state) } } }

  init(
    system: any AddOnSystem, temporary: URL, wait: Double,
    peer: @escaping @Sendable (Int32, URL) -> Bool, bundle: @escaping () async -> URL?,
    copies: @escaping (URL) -> [any AddOnProcess]
  ) {
    (self.system, self.temporary, self.wait) = (system, temporary, wait)
    (self.peer, self.bundle, self.copies) = (peer, bundle, copies)
  }

  /// On starts it, so that it shows itself and loads what it needs. Off starts nothing.
  func turn(_ on: Bool) {
    guard on else {
      taking = false
      if let current { send("off", current) }
      return
    }
    guard let session = session() else { return }
    taking = true
    send("on", session)
    Task { _ = await connected(by: deadline()) }
  }
  /// Connect while the person speaks. Preview lines never count as jobs.
  func beginPreview() {
    guard let session = session() else { return }
    send("preview", session)
    Task { _ = await connected(by: deadline()) }
  }
  /// Streams belong to one connection. Never reconnect to replay a command after a failure.
  var streaming: Bool { current?.streams.isEmpty == false }
  func beginStream(_ turn: Int) {
    guard turn > 0, let session = session(), session.streams.insert(turn).inserted else { return }
    send("stream \(turn)", session)
    Task { _ = await connected(by: deadline(), existing: session) }
  }
  func partial(_ words: String, turn: Int) {
    guard let session = current, session.streams.contains(turn) else { return }
    let words = Self.plain(words)
    let line = "stream-part \(turn) \(words)"
    // A tail alone could turn a negated request into a different command.
    guard !words.isEmpty, line.utf8.count <= Self.longest else { return }
    send(line, session)
  }
  func cancelStream(_ turn: Int? = nil) {
    guard let session = current else { return }
    for id in session.streams where turn == nil || turn == id {
      session.streams.remove(id)
      if session.fd < 0 {
        session.queued.removeAll { $0 == "stream \(id)" || $0.hasPrefix("stream-part \(id) ") }
      } else {
        send("stream-cancel \(id)", session)
      }
    }
  }
  func finishStream(_ words: String, turn: Int) async -> JobResult {
    guard let session = current, session.streams.contains(turn) else { return .unreachable }
    let words = Self.plain(words)
    let line = "stream-final \(turn) \(words)"
    guard !words.isEmpty, line.utf8.count <= Self.longest else {
      cancelStream(turn)
      return words.isEmpty ? .unreachable : .tooLong
    }
    session.queued.removeAll { $0.hasPrefix("stream-part \(turn) ") }
    guard await connected(by: deadline(), existing: session) != nil else { return .unreachable }
    receive(session)
    guard current === session, session.streams.remove(turn) != nil else { return .unreachable }
    send(line, session)
    return current === session ? .sent : .unreachable
  }
  /// Says something to the one that runs.
  func tell(_ line: String) {
    if let current { send(line, current) }
  }
  /// Has it show itself.
  func open() async {
    if let session = await connected(by: deadline()) { send("open", session) }
  }
  func job(_ words: String, command: Bool = false) async -> JobResult {
    let line = (command ? "command " : "job ") + Self.plain(words)
    guard line.utf8.count <= Self.longest else { return .tooLong }
    guard let session = await connected(by: deadline()) else { return .unreachable }
    receive(session)
    guard current === session else { return .unreachable }
    send(line, session)
    return current === session ? .sent : .unreachable
  }
  /// What is heard of a sentence that is still being said. Longer than a line may be, it keeps the
  /// last part, from the start of a word.
  static func hearing(_ words: String, preview: Bool = false) -> String {
    let prefix = preview ? "preview" : "hearing"
    var words = Substring(plain(words))
    var over = prefix.utf8.count + 1 + words.utf8.count - longest
    if over > 0 {
      while over > 0, let first = words.first {
        over -= first.utf8.count
        words.removeFirst()
      }
      if let space = words.firstIndex(of: " ") { words = words[words.index(after: space)...] }
    }
    return words.isEmpty ? prefix : prefix + " " + words
  }
  /// Says goodbye and takes the line down. Never waits.
  func stop() {
    stopped = true
    guard let session = current else { return }
    if session.fd >= 0 {
      if taking { send("off", session) }
      send("quit", session)
    }
    drop(session)
  }

  /// One line of words: what would act as a key when typed becomes a space.
  static func plain(_ words: String) -> String {
    words.unicodeScalars.split {
      $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0)
    }.map { String($0) }.joined(separator: " ").trimmingCharacters(in: .whitespaces)
  }

  // MARK: The line

  private static var now: Double { ProcessInfo.processInfo.systemUptime }
  private func deadline() -> Double { Self.now + wait }
  private static func pause() async { try? await Task.sleep(nanoseconds: 20_000_000) }

  /// The one that runs, or a new start.
  private func session() -> Session? {
    guard !stopped else { return nil }
    if let session = current {
      if session.fd >= 0 {
        // It may have ended just now.
        receive(session)
      } else if session.opened, let app = session.app, copies(app).isEmpty {
        // It ended before it connected.
        drop(session)
      }
    }
    if let current { return current }
    let session = Session()
    current = session
    Task { await start(session) }
    return session
  }
  private func connected(by limit: Double, existing: Session? = nil) async -> Session? {
    guard let session = existing ?? session() else { return nil }
    while current === session, session.fd < 0, Self.now < limit { await Self.pause() }
    guard current === session else { return nil }
    if session.fd >= 0 { return session }
    // It is of no use without the line.
    if let app = session.app { copies(app).forEach { $0.terminate() } }
    drop(session)
    return nil
  }
  private func start(_ session: Session) async {
    let app = await bundle()
    guard current === session else { return }
    guard let app, let socket = listen(session, for: app) else { return drop(session) }
    session.app = app
    await system.open(
      app, arguments: ["--add-on", "\(getpid())", "--socket", socket], newInstance: true)
    session.opened = true
    // Given up on while it was starting, and nothing newer to mistake it for.
    if current == nil { copies(app).forEach { $0.terminate() } }
  }
  /// A socket in a new folder of its own. Returns its path.
  private func listen(_ session: Session, for app: URL) -> String? {
    var template = (temporary.path + "/oc-XXXXXX").utf8CString.map { $0 }
    guard let made = mkdtemp(&template) else { return nil }
    let folder = String(cString: made), path = folder + "/line"
    session.folder = folder
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    Self.prepare(fd)
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard bound == 0, Darwin.listen(fd, 4) == 0 else {
      close(fd)
      return nil
    }
    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
    source.setEventHandler { [weak self, weak session] in
      MainActor.assumeIsolated {
        if let session { self?.accept(fd, session, app) }
      }
    }
    source.setCancelHandler { close(fd) }
    session.listening = source
    source.resume()
    return path
  }
  /// Never blocks, raises no signal, and is not passed on to a child.
  private static func prepare(_ fd: Int32) {
    var on: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
  }
  private func accept(_ listener: Int32, _ session: Session, _ app: URL) {
    let fd = Darwin.accept(listener, nil, nil)
    guard fd >= 0 else { return }
    Self.prepare(fd)
    let peer = peer
    Task {
      let isAddOn = await Task.detached { peer(fd, app) }.value
      // Anyone else is turned away, and the add-on can still come.
      guard isAddOn, current === session, session.fd < 0 else {
        close(fd)
        return
      }
      adopt(fd, session)
    }
  }
  private func adopt(_ fd: Int32, _ session: Session) {
    session.fd = fd
    stopListening(session)
    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
    source.setEventHandler { [weak self, weak session] in
      MainActor.assumeIsolated {
        if let session { self?.receive(session) }
      }
    }
    source.setCancelHandler { close(fd) }
    session.reading = source
    source.resume()
    let queued = session.queued
    session.queued = []
    for line in queued { send(line, session) }
  }
  private func send(_ line: String, _ session: Session) {
    guard session.fd >= 0 else {
      if line.hasPrefix("stream-part "), let turn = line.split(separator: " ").dropFirst().first {
        session.queued.removeAll { $0.hasPrefix("stream-part \(turn) ") }
        session.queued.append(line)
        return
      }
      if line == "preview" || line == "preview-end" || line.hasPrefix("preview ") {
        // A slow launch must not replay old words or close a newer preview.
        session.queued.removeAll { $0.hasPrefix("preview ") || (line == "preview" && $0.hasPrefix("preview")) }
        session.queued.append(line)
        return
      }
      // The last of on and off, and of listening and quiet, is what holds.
      let opposites = [["on", "off"], ["listening", "quiet"]].first { $0.contains(line) } ?? [line]
      // Of what is being heard, only the newest.
      let heard = { (other: String) in other.hasPrefix("hearing") || other == "heard nothing" }
      session.queued.removeAll { heard(line) ? heard($0) : opposites.contains($0) }
      session.queued.append(line)
      return
    }
    // Words so far are replaced by the next ones, so one that reads slowly misses some.
    if line.hasPrefix("hearing ") || line.hasPrefix("preview ") || line.hasPrefix("stream-part "),
      !session.unsent.isEmpty { return }
    // One that no longer reads gets no more.
    guard session.unsent.count < 65_536 else { return drop(session) }
    session.unsent += Array((line + "\n").utf8)
    flush(session)
  }
  private func flush(_ session: Session) {
    while current === session, !session.unsent.isEmpty {
      let sent = session.unsent.withUnsafeBytes {
        Darwin.send(session.fd, $0.baseAddress, $0.count, 0)
      }
      if sent > 0 {
        session.unsent.removeFirst(sent)
      } else if errno == EAGAIN {
        guard !session.waits else { return }
        session.waits = true
        Task {
          await Self.pause()
          session.waits = false
          flush(session)
        }
        return
      } else if errno != EINTR {
        return drop(session)
      }
    }
  }
  private func receive(_ session: Session) {
    var buffer = [UInt8](repeating: 0, count: 1024)
    while current === session, session.fd >= 0 {
      let count = recv(session.fd, &buffer, buffer.count, 0)
      if count > 0 {
        for byte in buffer[0..<count] {
          if byte == UInt8(ascii: "\n") {
            if !session.overlong { hear(String(decoding: session.heard, as: UTF8.self)) }
            (session.heard, session.overlong) = ([], false)
          } else if session.heard.count < Self.longestHeard {
            session.heard.append(byte)
          } else {
            session.overlong = true
          }
        }
      } else if count < 0, errno == EAGAIN {
        return
      } else if count == 0 || errno != EINTR {
        return drop(session)
      }
    }
  }
  private func hear(_ line: String) {
    guard line.hasPrefix("state "), let said = AddOnState(rawValue: String(line.dropFirst(6)))
    else { return }
    state = said
  }
  private func stopListening(_ session: Session) {
    session.listening?.cancel()
    session.listening = nil
    if let folder = session.folder {
      unlink(folder + "/line")
      rmdir(folder)
      session.folder = nil
    }
  }
  /// The line is over. The next need starts the add-on again, on a new one.
  private func drop(_ session: Session) {
    guard current === session else { return }
    current = nil
    stopListening(session)
    session.reading?.cancel()
    session.reading = nil
    let connected = session.fd >= 0
    session.fd = -1
    state = nil
    if taking || !session.streams.isEmpty, !stopped {
      taking = false
      lost(connected)
    }
  }
}
