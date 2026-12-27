import AppKit
import ScreenCaptureKit

enum SnapCapture {
  static func picture(_ target: SnapTarget, hidden: [CGWindowID]) async throws -> CGImage {
    throw Issue("Pictures are not available.")
  }
}
/// Records with macOS's own recorder.
@MainActor final class SnapFilm: SnapFilming {
  func start(
    _ target: SnapTarget, to url: URL, sound: Bool, hidden: [CGWindowID],
    level: @escaping @MainActor (Double) -> Void, failed: @escaping @MainActor (Error) -> Void
  ) async throws { throw Issue("Video is not available.") }
  func stop() async throws {}
}
