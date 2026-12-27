import AppKit

/// Darkens the displays while you pick what to snap.
@MainActor final class SnapPicker: SnapPicking {
  func pick(done: @escaping @MainActor (SnapChoice?) -> Void) { done(nil) }
  func cancel() {}
}
