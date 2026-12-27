import SwiftUI

/// Copy, Path, Pin and Toss for one snap. Used by the widget, the camera shelf and the menu bar.
struct SnapActions: View {
  @ObservedObject var s: Studio
  let snap: Snap
  var body: some View { EmptyView() }
}
extension View {
  /// Drags the snap's file into other apps.
  func dragsSnap(_ snap: Snap) -> some View {
    onDrag { NSItemProvider(contentsOf: snap.url) ?? NSItemProvider() }
  }
}
