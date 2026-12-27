import Foundation

/// Something that is answered once, on any queue, and can be waited for.
final class Answer<T>: @unchecked Sendable {
  private let lock = NSLock()
  private var result: Result<T, Error>?
  private var waiting = [CheckedContinuation<T, Error>]()

  /// Only the first answer counts.
  func fire(_ answer: Result<T, Error>) {
    let resume: [CheckedContinuation<T, Error>] = lock.withLock {
      guard result == nil else { return [] }
      result = answer
      defer { waiting = [] }
      return waiting
    }
    resume.forEach { $0.resume(with: answer) }
  }

  func wait(seconds: Double, late: Error) async throws -> T {
    let timer = Task.detached {
      try await Task.sleep(for: .seconds(seconds))
      self.fire(.failure(late))
    }
    defer { timer.cancel() }
    return try await withCheckedThrowingContinuation { next in
      let ready: Result<T, Error>? = lock.withLock {
        if result == nil { waiting.append(next) }
        return result
      }
      if let ready { next.resume(with: ready) }
    }
  }
}

/// macOS sometimes never answers a request for the screen. Without a limit the widget would
/// wait with it, and nothing could be recorded any more. A late answer is dropped.
@MainActor func screenAnswer<T>(
  within seconds: Double = 10, _ work: @escaping @MainActor () async throws -> T
) async throws -> T {
  let answer = Answer<T>()
  let job = Task { @MainActor in
    do { answer.fire(.success(try await work())) } catch { answer.fire(.failure(error)) }
  }
  defer { job.cancel() }
  return try await answer.wait(seconds: seconds, late: Issue("macOS did not answer. Try again."))
}
