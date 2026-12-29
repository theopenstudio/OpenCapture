import AppKit
import SwiftUI

/// The two ways the row under the shelf's big preview takes a capture off the list.
struct ShelfRemoval {
  static let archiveHelp = "Take it off the shelf. The file stays."
  let archive: () -> Void, trash: () -> Void
}

/// Which capture is next when one leaves the list: the one that moves into its place, or the one
/// before it when it was the last.
struct ShelfNext: Equatable {
  let id: String?, wasLast: Bool
  init(removing id: String, from ids: [String]) {
    guard let index = ids.firstIndex(of: id) else {
      (self.id, wasLast) = (nil, false)
      return
    }
    wasLast = index == ids.count - 1
    self.id = wasLast ? (index > 0 ? ids[index - 1] : nil) : ids[index + 1]
  }
}

extension Studio {
  /// Off the shelf, as one of a run of quick clicks. False when it is gone already.
  @discardableResult func shelveAway(_ snap: Snap) -> Bool {
    guard !snaps.isArchived(snap.url) else { return false }
    archiveSnaps([snap], run: true)
    return snaps.isArchived(snap.url)
  }
  /// To the Trash without waiting for the file. False when it is gone already.
  @discardableResult func trashAway(_ snap: Snap) -> Bool {
    let taken = snaps.tossLater(snap) { [weak self] error in
      self?.message = error.localizedDescription
      self?.toast("Could not move it to the Trash", "exclamationmark.circle")
    }
    guard taken else { return false }
    if shownSnap?.id == snap.id { clearResult() }
    // Another result stays on show, with what was typed in it. One toast, which updates.
    guard phase == .idle, snapState == .off, !showsResult else { return true }
    toast(Self.tossed, "trash")
    receiptUntil = uptime + 5
    return true
  }
  /// The Undo on the shelf, for whichever was done last. The shelf shows what came back.
  func undoShelf() {
    guard snaps.trashedLast, snaps.tossed != nil else { return undoArchive() }
    guard snaps.undoToss() else { return toast("It is no longer in the Trash", "trash") }
    guard receipt == Self.tossed else { return }
    receipt = ""
    clearResult()
    onHUD(false)
    onMenu()
  }
}

/// Says so when the pointer turns out to be on this view after `tick` changed: macOS sends nothing
/// when a view moves under a pointer that is still.
struct PointerRecheck: NSViewRepresentable {
  let tick: Int
  let found: () -> Void
  /// Tests answer for the pointer, in the window's own places.
  @MainActor static var pointer: (NSWindow) -> NSPoint = {
    $0.convertPoint(fromScreen: NSEvent.mouseLocation)
  }
  final class Surface: NSView {
    var tick = 0
    var found: () -> Void = {}
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    func look() {
      guard let window, visibleRect.contains(convert(PointerRecheck.pointer(window), from: nil))
      else { return }
      found()
    }
  }
  func makeNSView(context: Context) -> Surface {
    let view = Surface()
    view.tick = tick
    return view
  }
  func updateNSView(_ view: Surface, context: Context) {
    view.found = found
    guard view.tick != tick else { return }
    view.tick = tick
    // After the strip has its new places.
    DispatchQueue.main.async { [weak view] in view?.look() }
  }
}
