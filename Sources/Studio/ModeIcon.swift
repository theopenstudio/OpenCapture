import SwiftUI

enum CaptureMode: String, CaseIterable {
  case speech = "Speech", magic = "Magic Capture", snap = "Snap"
}
/// The three modes as drawn shapes, in the current foreground style.
struct ModeIcon: View {
  let mode: CaptureMode
  var size: CGFloat = 18
  var body: some View {
    Image(systemName: mode == .speech ? "mouth" : mode == .magic ? "cursorarrow.rays" : "viewfinder")
      .font(.system(size: size * 0.8)).frame(width: size, height: size)
  }
}
