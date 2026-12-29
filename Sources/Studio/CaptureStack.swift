import DictationCore
import SwiftUI

/// While a recording runs, what it captured is one small stack at the pill. A click on it opens the
/// whole strip above the pill, where the live preview is. Another click, or a click anywhere else,
/// closes it again.
extension Studio {
  var showsStack: Bool {
    !captured.isEmpty && !cancelling
      && (phase == .recording || phase == .paused || snapState == .filming)
  }
  var trayShown: Bool { trayOpen && showsStack }
  func clickStack() {
    guard showsStack else { return }
    trayOpen.toggle()
  }
  /// A click that was not in the widget.
  func clickedOutside() {
    trayOpen = false
  }
  /// Small again, as every recording begins.
  func closeTray() {
    trayOpen = false
    largeCapture = nil
  }
  /// Watches for clicks elsewhere only while the strip is open. A drag out of it presses nothing
  /// outside, so it goes on. Clicks on the widget itself leave it open.
  func watchOutside(_ on: Bool) {
    trayMonitors.forEach(NSEvent.removeMonitor)
    trayMonitors = []
    guard on else { return }
    let presses: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    // Clicks in other apps, and then in our own other windows.
    let others = NSEvent.addGlobalMonitorForEvents(matching: presses) { [weak self] _ in
      MainActor.assumeIsolated { self?.clickedOutside() }
    }
    let ours = NSEvent.addLocalMonitorForEvents(matching: presses) { [weak self] event in
      MainActor.assumeIsolated { if !(event.window is DockPanel) { self?.clickedOutside() } }
      return event
    }
    trayMonitors = [others, ours].compactMap { $0 }
  }
  /// What the camera in the pill does, with the two taps that do the same.
  var cameraTip: Tip {
    guard let key = highlightShortcut?.label else { return Tip("Take a picture") }
    // One cap for each tap. A longer key would read as one chord, so it is spelled out.
    return key.count == 1
      ? Tip("Take a picture", keys: key + key) : Tip("Take a picture · tap \(key) twice")
  }
}

/// The last thing captured, as a tiny picture with a count. No taller than the pill.
struct CaptureStack: View {
  @ObservedObject var s: Studio
  @Environment(\.accessibilityReduceMotion) private var still
  static let width: CGFloat = 60, height: CGFloat = 40
  static let picture = CGSize(width: 40, height: 28)
  var body: some View {
    let count = s.captured.count, last = s.captured.last
    Button {
      s.clickStack()
    } label: {
      ZStack {
        if count > 1 {
          RoundedRectangle(cornerRadius: 5).fill(.white.opacity(0.22))
            .frame(width: Self.picture.width, height: Self.picture.height).offset(x: -4, y: -3)
        }
        if let last {
          // A new one lands on the stack.
          thumbnail(last).id(last.number)
            .transition(still ? .identity : .scale(scale: 1.5).combined(with: .opacity))
        }
      }
      .offset(x: -3, y: 1)
      .frame(width: Self.width, height: Self.height)
      .overlay(alignment: .bottomTrailing) {
        Text("\(count)").font(.system(size: 10.5, weight: .bold)).monospacedDigit()
          .foregroundStyle(paleInk).padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
          .background(paleFill, in: Capsule()).padding(3)
      }
      .onNight(12)
      .animation(still ? nil : .spring(response: 0.28, dampingFraction: 0.72), value: last?.number)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(count == 1 ? "1 capture" : "\(count) captures")
    .accessibilityHint(s.trayOpen ? "Closes them" : "Shows them")
  }
  private func thumbnail(_ item: Captured) -> some View {
    ZStack {
      RoundedRectangle(cornerRadius: 5).fill(night)
      if item.url != nil {
        CapturePicture(item: item, large: false, mark: false)
      } else if item.video {
        Image(systemName: "video.fill").font(.system(size: 11)).foregroundStyle(cancelRed)
      } else {
        ProgressView().controlSize(.small).scaleEffect(0.6)
      }
    }
    .frame(width: Self.picture.width, height: Self.picture.height)
    .clipShape(RoundedRectangle(cornerRadius: 5))
    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.white.opacity(0.3)))
  }
}
