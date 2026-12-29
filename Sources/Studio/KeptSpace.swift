import SwiftUI

/// What a recording saved, while it can still be thrown away in one go. Doing nothing keeps it all.
struct KeptCaptures {
  let recording: Int, snaps: [Snap]
  var picked = Set<String>()
  var until: Double
  var pointed = false
  /// Set once they are deleted: what went, and where to in the Trash.
  var gone: [(url: URL, trash: URL)] = []
  var chosen: [Snap] { picked.isEmpty ? snaps : snaps.filter { picked.contains($0.id) } }
}

/// After a recording with two or more captures the working space stays above the resting bar for a
/// while. It never takes the keyboard, so the words are pasted where they should.
extension Studio {
  static let keptTime = 8.0

  /// True when the space takes the place of the shelf dropping by itself. What was circled is part of
  /// the prompt and is not offered.
  func offerKept(_ items: [Snap], of recording: Int) -> Bool {
    let saved = items.filter { item in snaps.snaps.contains { $0.id == item.id } }
    guard saved.count >= 2 else { return false }
    kept = KeptCaptures(recording: recording, snaps: saved, until: uptime + Self.keptTime)
    onHUD(true)
    return true
  }
  func pickKept(_ id: String) {
    guard kept != nil else { return }
    if kept?.picked.remove(id) == nil { kept?.picked.insert(id) }
  }
  func keptPointer(inside: Bool) {
    kept?.pointed = inside
    if !inside, kept?.gone.isEmpty == true { kept?.until = uptime + Self.keptTime }
  }
  /// Keep, Escape, and the time running out. Nothing is touched.
  func keepAll() {
    guard kept != nil else { return }
    kept = nil
    onHUD(true)
  }
  func deleteKept() {
    guard let now = kept, now.gone.isEmpty else { return }
    var gone: [(url: URL, trash: URL)] = [], failed = false
    for snap in now.chosen {
      do { gone.append((snap.url, try snaps.trash(snap.url))) } catch {
        message = error.localizedDescription
        failed = true
      }
    }
    snaps.reload()
    let urls = Set(gone.map(\.url.path))
    lastTake.removeAll { urls.contains($0.id) }
    // The card of one that is gone would have nothing behind its buttons.
    if let shown = shownSnap, urls.contains(shown.id) { clearResult() }
    guard !gone.isEmpty else { return toast("Could not move them to the Trash", "exclamationmark.circle") }
    kept?.gone = gone
    kept?.until = uptime + Self.undoDeleteTime
    if failed { message = "Some could not be moved to the Trash. " + message }
    onHUD(true)
  }
  func undoKept() {
    guard let gone = kept?.gone, !gone.isEmpty else { return }
    kept = nil
    var back = 0
    for one in gone where !Files.fm.fileExists(atPath: one.url.path) {
      if (try? Files.fm.moveItem(at: one.trash, to: one.url)) != nil { back += 1 }
    }
    snaps.reload()
    if back < gone.count { toast("Some are no longer in the Trash", "trash") }
    onHUD(true)
  }
  /// The next recording folds it at once. Its time stands still under the pointer, and while
  /// something else is on show, such as words being pasted.
  func followKept() {
    guard let now = kept else { return }
    if now.recording != recordings { return keepAll() }
    if now.gone.isEmpty, now.pointed || WidgetSize.shows(self) != .kept {
      kept?.until = uptime + Self.keptTime
    } else if uptime >= now.until {
      keepAll()
    }
  }
}

/// The captures of the recording that just ended, with Delete and Keep.
struct KeptSpace: View {
  @ObservedObject var s: Studio
  static let height: CGFloat = 150
  /// As wide as its tiles, up to the seven that fit, and never narrower than its buttons.
  static func width(_ kept: KeptCaptures) -> CGFloat {
    let count = CGFloat(min(kept.snaps.count, 7))
    return max(280, count * SpaceBox.tile.width + (count - 1) * SpaceBox.gap + SpaceBox.side * 2)
  }
  static func size(_ kept: KeptCaptures?) -> NSSize {
    guard let kept, kept.gone.isEmpty else {
      return NSSize(width: max(200, UndoPill.width(said(kept)) + 8), height: UndoPill.height + 8)
    }
    return NSSize(width: width(kept) + 6, height: height + 8)
  }
  private static func said(_ kept: KeptCaptures?) -> String { "\(kept?.gone.count ?? 0) moved to Trash" }

  var body: some View {
    if let kept = s.kept {
      if kept.gone.isEmpty {
        full(kept).pointerWatched { s.keptPointer(inside: $0) }
      } else {
        UndoPill(said: Self.said(kept)) { s.undoKept() }
      }
    }
  }
  private func full(_ kept: KeptCaptures) -> some View {
    VStack(spacing: 0) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: SpaceBox.gap) {
          ForEach(kept.snaps) { tile($0, chosen: kept.picked.contains($0.id)) }
        }.padding(.horizontal, SpaceBox.side).padding(.vertical, 3)
      }.frame(height: SpaceBox.tile.height + 6).padding(.top, 11)
      Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.horizontal, SpaceBox.side)
        .padding(.top, 8)
      HStack(spacing: 8) {
        Text("\(kept.snaps.count) saved").font(.system(size: 12, weight: .semibold))
        Spacer(minLength: 0)
        Button { s.deleteKept() } label: {
          Text(kept.picked.isEmpty ? "Delete all" : "Delete \(kept.picked.count)")
            .font(.system(size: 12, weight: .semibold)).padding(.horizontal, 10)
            .frame(height: PaleButton.height)
            .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        Button("Keep") { s.keepAll() }.buttonStyle(.pale)
      }.padding(.horizontal, SpaceBox.side).frame(maxHeight: .infinity)
    }.buttonStyle(.plain).frame(width: Self.width(kept), height: Self.height).onNight(16)
  }
  private func tile(_ snap: Snap, chosen: Bool) -> some View {
    Button { s.pickKept(snap.id) } label: {
      ZStack(alignment: .topTrailing) {
        Group {
          if let picture = s.snaps.thumbnail(snap) {
            Image(nsImage: picture).resizable().scaledToFill()
          } else {
            Color.white.opacity(0.08)
          }
        }.frame(width: SpaceBox.tile.width, height: SpaceBox.tile.height)
          .clipShape(RoundedRectangle(cornerRadius: 8))
          .overlay(
            RoundedRectangle(cornerRadius: 8)
              .strokeBorder(chosen ? paleFill : .white.opacity(0.15), lineWidth: chosen ? 2 : 1))
        if chosen {
          Image(systemName: "checkmark.circle.fill").font(.system(size: 17))
            .foregroundStyle(paleInk, paleFill).padding(5)
        }
        if snap.kind == .video {
          Image(systemName: "play.circle.fill").font(.system(size: 22)).foregroundStyle(.white, .black.opacity(0.5))
            .frame(width: SpaceBox.tile.width, height: SpaceBox.tile.height)
        }
      }.contentShape(Rectangle())
    }.accessibilityLabel(snap.name).accessibilityAddTraits(chosen ? .isSelected : [])
  }
}
