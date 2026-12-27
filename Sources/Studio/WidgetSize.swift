import AppKit
import DictationCore

/// The panel's size for what the widget shows. It changes together with the views.
@MainActor enum WidgetSize {
  static func of(_ s: Studio) -> NSSize {
    if s.phase == .idle, s.pasting {
      return NSSize(width: 130, height: 42)
    } else if s.showsShelf, let shelf = s.shelf {
      return ShelfBox.size(shelf)
    } else if s.phase == .idle, s.receipt.isEmpty, s.previewText.isEmpty,
      s.shelf != nil
    {
      return NSSize(width: 190, height: 42)
    } else if s.phase == .idle, s.receipt == Studio.promptPasted {
      return NSSize(width: 250, height: 42)
    } else if s.phase == .idle, !s.previewText.isEmpty {
      let lines = max(1, min(4, Int(ceil(Double(s.previewText.count) / 43))))
      return NSSize(width: 330, height: CGFloat(70 + lines * 17))
    } else if s.phase == .idle, s.receipt.isEmpty {
      return s.widgetHovered
        ? NSSize(width: 134, height: 40) : NSSize(width: 54, height: 20)
    } else if s.phase == .idle && s.receipt == "Pasted" {
      return NSSize(width: 96, height: 40)
    } else if s.cancelling {
      return NSSize(width: 252, height: 42)
    } else if s.asking {
      return TransformBox.size(s.ask)
    } else if s.phase == .recording || s.phase == .paused {
      return NSSize(
        width: s.agentTake
          ? (s.recordingLocked ? 294 : 258) : s.recordingLocked ? 244 : 181, height: 42)
    } else {
      // Long receipts, such as what to do next, need more room.
      let room = s.phase == .idle ? max(240, CGFloat(s.receipt.count) * 7 + 60) : 178
      return NSSize(width: room, height: 42)
    }
  }
}
