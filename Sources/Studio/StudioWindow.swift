import AppKit
import Combine
import SwiftUI

/// The window of the app. The page draws its own title bar, so the lights sit in the same row as search.
@MainActor final class StudioWindow: NSWindow {
  private var look: AnyCancellable?
  init(studio: Studio) {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 1180, height: 784),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    title = BrandMark.name
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    titlebarSeparatorStyle = .none
    // An empty toolbar only makes the title bar tall enough for the lights to line up with search.
    let bar = NSToolbar(identifier: "Studio")
    bar.showsBaselineSeparator = false
    toolbar = bar
    toolbarStyle = .unified
    isReleasedWhenClosed = false
    contentView = NSHostingView(rootView: StudioView(s: studio))
    look = studio.$library.map(\.preferences.appearance).removeDuplicates().sink { [weak self] in
      self?.appearance = ($0 ?? .dark).native
    }
  }
}
