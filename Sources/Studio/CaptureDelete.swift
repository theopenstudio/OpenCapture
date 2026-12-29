import SwiftUI

/// Captures that were deleted a moment ago, and where each went, so they can come back.
struct DeletedCaptures {
  struct One { let item: Captured, trash: URL }
  let session: UUID, recording: Int, items: [One]
  var until: Double
  var said: String { "\(items.count) moved to Trash" }
}

/// Delete all of what this recording captured, or what is chosen. Always to the Trash, and Undo
/// brings it back. The voice and the words are never touched.
extension Studio {
  /// How long Undo stays.
  static let undoDeleteTime = 6.0

  /// The chosen ones, or all of them when none is chosen. One that is still being recorded or saved
  /// is left out.
  var deletable: [Captured] {
    let ready = captured.filter { $0.url != nil }
    let chosen = ready.filter { picked.contains($0.number) }
    return chosen.isEmpty ? ready : chosen
  }
  func deleteCaptured() {
    // Nothing goes from under a paste.
    guard !sessionPasting else { return }
    let gone = deletable.compactMap { item in
      dropCaptured(item.number).map { DeletedCaptures.One(item: item, trash: $0) }
    }
    guard !gone.isEmpty else { return }
    sessionNote = nil
    deleted = DeletedCaptures(
      session: sessionID, recording: recordings, items: gone, until: uptime + Self.undoDeleteTime)
    onHUD(true)
  }
  func undoDelete() {
    guard let deleted else { return }
    self.deleted = nil
    var back = 0
    for one in deleted.items {
      guard let url = one.item.url, !Files.fm.fileExists(atPath: url.path),
        (try? Files.fm.moveItem(at: one.trash, to: url)) != nil
      else { continue }
      back += 1
      dropped.remove(one.item.number)
      if one.item.kind == .circle { circles += 1 }
      captured.insert(one.item, at: captured.firstIndex { $0.number > one.item.number } ?? captured.endIndex)
    }
    snaps.reload()
    followHighlight()
    keepRecord()
    if back < deleted.items.count { note("Some are no longer in the Trash") }
    onHUD(true)
  }
  /// Undo leaves with its time, and with the recording it belongs to.
  func followDeleted() {
    guard let deleted,
      uptime >= deleted.until || deleted.session != sessionID || deleted.recording != recordings
    else { return }
    self.deleted = nil
    onHUD(true)
  }
}

/// Over the recording pill after captures were deleted. The strip may be gone with the last of them.
struct UndoPill: View {
  let s: Studio, said: String
  static let height: CGFloat = 32
  private static let side: CGFloat = 13, spacing: CGFloat = 10
  static func width(_ said: String) -> CGFloat {
    func wide(_ text: String, _ weight: NSFont.Weight) -> CGFloat {
      (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: weight)])
        .width.rounded(.up) + 1
    }
    return side * 2 + spacing + wide(said, .medium) + wide("Undo", .semibold)
  }
  var body: some View {
    HStack(spacing: Self.spacing) {
      Text(said).fontWeight(.medium).lineLimit(1).fixedSize()
      Button { s.undoDelete() } label: {
        Text("Undo").fontWeight(.semibold).foregroundStyle(jade).fixedSize()
          .frame(height: Self.height).contentShape(Rectangle())
      }.buttonStyle(.plain)
    }.font(.system(size: 11.5)).frame(width: Self.width(said), height: Self.height).onNightPill()
  }
}
