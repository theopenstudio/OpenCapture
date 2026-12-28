import AppKit
import DictationCore

/// What the widget shows. The views and the panel's size both follow this.
enum WidgetShows {
  case cancelling, asking, picking, filming, snapping, pasting, result, tossed, drafted, shelf, note, open, held,
    rest, receipt, recording, busy
}

/// The panel's size for what the widget shows. It changes together with the views.
@MainActor enum WidgetSize {
  static func shows(_ s: Studio) -> WidgetShows {
    if s.cancelling || s.snapAsks { return .cancelling }
    if s.asking { return .asking }
    switch s.snapState {
    case .picking: return .picking
    case .filming: return .filming
    case .taking, .saving: return .snapping
    case .off: break
    }
    if s.phase == .recording || s.phase == .paused { return .recording }
    guard s.phase == .idle else { return .busy }
    if s.pasting { return .pasting }
    if s.showsResult { return .result }
    if s.receipt == Studio.tossed { return .tossed }
    guard s.receipt.isEmpty else { return s.offersDrafts ? .drafted : .receipt }
    if s.noting { return .note }
    if s.showsShelf { return .shelf }
    if s.showsQuickSettings || s.widgetHovered { return .open }
    return s.shelf == nil ? .rest : .held
  }
  /// The open widget leaves room above for the name of the icon under the pointer. With a held
  /// prompt it is wider, so the tray stays where it was and a click still lands on it.
  static func openWidth(held: Bool) -> CGFloat { held ? 380 : 260 }
  static func of(_ s: Studio) -> NSSize {
    switch shows(s) {
    case .picking, .rest: return NSSize(width: 54, height: 20)
    case .held: return NSSize(width: 44, height: 30)
    case .open:
      let width = openWidth(held: s.shelf != nil)
      return s.showsQuickSettings
        ? NSSize(width: max(width, QuickSettings.width + 6), height: QuickSettings.height + 48)
        : NSSize(width: width, height: 74)
    case .filming, .recording:
      var size = NSSize(width: RecordingPill.width(s) + 8, height: 42)
      if let quiet = s.quietMicrophone {
        size.width = max(size.width, QuietPill.width(quiet) + 8)
        size.height += QuietPill.height + 6
      }
      if shows(s) == .filming, let note = s.faceNote {
        size.width = max(size.width, FaceNotePill.width(note) + 8)
        size.height += FaceNotePill.height + 6
      }
      return size
    case .snapping: return NSSize(width: 56, height: 42)
    case .pasting: return NSSize(width: 130, height: 42)
    case .shelf: return ShelfBox.size(s.shelf ?? Shelf())
    case .note: return NoteBox.size(s.noteDraft)
    case .result: return ResultBox.size(s)
    case .tossed: return NSSize(width: 220, height: 42)
    case .drafted:
      return NSSize(width: CGFloat(s.receipt.count) * 7 + 150, height: 42)
    case .cancelling: return NSSize(width: SavePill.width(s) + 8, height: 42)
    case .asking: return TransformBox.size(s.ask)
    case .busy: return NSSize(width: 178, height: 42)
    case .receipt:
      if s.receipt == "Pasted" { return NSSize(width: 96, height: 40) }
      // Long receipts, such as what to do next, need more room.
      return NSSize(width: max(240, CGFloat(s.receipt.count) * 7 + 60), height: 42)
    }
  }
}
