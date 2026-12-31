import AppKit
import DictationCore

/// What the widget shows. The views and the panel's size both follow this.
enum WidgetShows {
  case command, cancelling, asking, session, picking, filming, snapping, pasting, result, tossed, drafted, shelf, note, open, held,
    rest, receipt, recording, busy, kept
}

/// The panel's size for what the widget shows. It changes together with the views.
@MainActor enum WidgetSize {
  static func shows(_ s: Studio) -> WidgetShows {
    if s.cancelling || s.snapAsks { return .cancelling }
    if s.asking { return .asking }
    if s.speaking, s.snapState != .picking { return s.inSession ? .session : .recording }
    switch s.snapState {
    case .picking: return .picking
    case .filming: return .filming
    case .taking, .saving: return .snapping
    case .off: break
    }
    guard s.phase == .idle else { return .busy }
    if s.jobsOn?.commandMode == true && s.jobsOn?.commandPreview == false { return .command }
    if s.jobsOn == nil && s.transcribingCommands > 0 { return .busy }
    if s.pasting { return .pasting }
    // What just ended can be thrown away, over its card. A way to Drafts comes first.
    if s.kept?.recording == s.recordings, s.kept != nil, !s.adding, !s.working, !(s.noting && !s.noteAside), !s.offersDrafts {
      return .kept
    }
    if s.showsResult { return .result }
    if s.receipt == Studio.tossed || s.receipt == Studio.archived { return .tossed }
    guard s.receipt.isEmpty else { return s.offersDrafts ? .drafted : .receipt }
    if s.noting && !s.noteAside { return .note }
    if s.showsShelf { return .shelf }
    if s.showsQuickSettings || s.widgetHovered { return .open }
    return s.shelf == nil ? .rest : .held
  }
  /// How high a pill is while something is being captured. The panel leaves 3 points around it.
  nonisolated static let pill: CGFloat = 42
  /// The open widget leaves room above for the name of the icon under the pointer. With a held
  /// prompt it is wider, so the tray stays where it was and a click still lands on it.
  static func openWidth(held: Bool) -> CGFloat { held ? 460 : 260 }
  /// The recording pill, and what it has to say above it.
  static func recording(_ s: Studio) -> NSSize {
    // Both sides are as wide, so the pill stays in the middle.
    let side = max(pill, s.showsStack ? CaptureStack.width : 0)
    var size = NSSize(
      width: RecordingPill.room(s) + 8 + 2 * (HighlightCircle.gap + side), height: pill + 6)
    if let quiet = s.quietMicrophone {
      size.width = max(size.width, QuietPill.width(quiet) + 8)
      size.height += QuietPill.height + 6
    }
    if let prompt = s.circlePrompt {
      size.width = max(size.width, SmallNote.width(prompt) + 8)
      size.height += SmallNote.height + 6
    }
    let filming = s.snapState == .filming
    let notes = [s.foldedNote, filming ? s.faceNote : nil, filming ? s.filmNote : nil]
    for note in notes.compactMap({ $0 }) {
      size.width = max(size.width, FaceNotePill.width(note) + 8)
      size.height += FaceNotePill.height + 6
    }
    if let gone = s.deleted {
      size.width = max(size.width, UndoPill.width(gone.said) + 8)
      size.height += UndoPill.height + 6
    }
    if s.showsPreview || s.showsPeek && s.previewSettling {
      size.width = max(size.width, FilmPreview.width + 8)
      size.height += FilmPreview.height + 6
    } else if s.showsPeek {
      size.width = max(size.width, FilmPreview.width + 8)
      size.height += FilmPreview.peek
    }
    size.height += s.keysLineRoom
    return size
  }
  static func of(_ s: Studio) -> NSSize {
    switch shows(s) {
    case .command: return NSSize(width: 356, height: pill + 6)
    case .rest where s.jobsShown: return NSSize(width: 106, height: 28)
    case .picking, .rest: return NSSize(width: 50, height: 24)
    case .held: return NSSize(width: 44, height: 30)
    case .open:
      let width = openWidth(held: s.shelf != nil)
      return s.showsQuickSettings
        ? NSSize(width: max(width, QuickSettings.width + 6), height: QuickSettings.height + 48)
        : NSSize(width: width, height: 74)
    case .filming, .recording, .session: return SpaceBox.size(s)
    case .kept:
      let space = KeptSpace.size(s.kept)
      return NSSize(width: space.width, height: space.height + 30)
    case .snapping: return NSSize(width: 56, height: pill + 6)
    case .pasting: return NSSize(width: 130, height: pill + 6)
    case .shelf: return ShelfBox.size(s.shelf ?? Shelf())
    case .note: return NoteBox.size(s.noteDraft)
    case .result: return ResultBox.size(s)
    case .tossed, .drafted: return SlimBox.panel
    case .cancelling:
      return NSSize(width: SavePill.width(s) + 8, height: pill + 6 + s.keysLineRoom)
    case .asking: return TransformBox.size(s.ask)
    case .busy: return NSSize(width: 178, height: pill + 6)
    case .receipt:
      if s.receipt == "Pasted" { return NSSize(width: 96, height: 40) }
      // Long receipts, such as what to do next, need more room.
      return NSSize(width: max(240, CGFloat(s.receipt.count) * 7 + 60), height: 42)
    }
  }
}
