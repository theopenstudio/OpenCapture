import Foundation

/// Writes the library on a queue of its own, because the file grows with the history and the main
/// thread is where the next take starts. One write at a time, and always the newest state: what
/// came in while a write ran goes out in one more. Call it from the main thread.
final class LibraryWriter: @unchecked Sendable {
  let url: URL
  private let queue = DispatchQueue(label: "opencapture.library", qos: .userInitiated)
  private let lock = NSLock()
  // Guarded by `lock`.
  private var waiting: Library?
  /// What may happen once the state it was given with is on disk. Kept until a write succeeds.
  private var after = [() -> Void]()
  private var finished = [() -> Void](), outcome: Result<Void, Error>?
  /// On the main thread after every write, with the reason when it failed.
  var onWrite: (Error?) -> Void = { _ in }
  /// Runs on the queue before a write. Stands in for a slow disk, in tests.
  var beforeWriting: () -> Void = {}
  init(url: URL) { self.url = url }

  /// Returns at once.
  func write(_ library: Library, then: (() -> Void)? = nil) {
    lock.withLock {
      waiting = library
      if let then { after.append(then) }
    }
    queue.async { [self] in
      beforeWriting()
      writeWaiting()
      DispatchQueue.main.async { self.tell() }
    }
  }
  /// Waits until this state is on disk. When that fails, what was waiting before still waits.
  func writeNow(_ library: Library) throws {
    defer { tell() }
    try queue.sync {
      let given = lock.withLock { after.count }
      try save(library)
      done(given)
      lock.withLock { waiting = nil }
    }
  }
  /// Waits for everything that was asked for, and tries once more what failed.
  func flush() {
    queue.sync { writeWaiting() }
    tell()
  }

  private func writeWaiting() {
    // Nil when an earlier write took this state along.
    let (next, given) = lock.withLock { () -> (Library?, Int) in
      defer { waiting = nil }
      return (waiting, after.count)
    }
    guard let next else { return }
    do {
      try save(next)
      done(given)
    } catch {
      lock.withLock {
        if waiting == nil { waiting = next }
        outcome = .failure(error)
      }
    }
  }
  private func save(_ library: Library) throws {
    try JSONEncoder().encode(library).write(to: url, options: .atomic)
    try? Files.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
  private func done(_ given: Int) {
    lock.withLock {
      finished += after.prefix(given)
      after.removeFirst(given)
      outcome = .success(())
    }
  }
  private func tell() {
    let (ready, result) = lock.withLock { () -> ([() -> Void], Result<Void, Error>?) in
      defer { (finished, outcome) = ([], nil) }
      return (finished, outcome)
    }
    ready.forEach { $0() }
    switch result {
    case .success: onWrite(nil)
    case .failure(let error): onWrite(error)
    case nil: break
    }
  }
}
