import DictationCore
import SwiftUI

/// The parts the pointer can rest on to keep the tray open.
enum TrayPart { case stack, tray }

/// While a recording runs, what it captured is one small stack at the pill. The pointer on it opens
/// the whole tray above the pill, which closes again once the pointer is gone.
extension Studio {
  var showsStack: Bool {
    !captured.isEmpty && !cancelling
      && (phase == .recording || phase == .paused || snapState == .filming)
  }
  var trayShown: Bool { trayOpen && showsStack }
  func trayPointer(_ part: TrayPart, inside: Bool) {
    if inside { trayParts.insert(part) } else { trayParts.remove(part) }
    trayHover.pointer(inside: !trayParts.isEmpty, at: uptime)
    followTray()
  }
  func clickStack() {
    trayHover.click()
    followTray()
  }
  /// Opens or closes what is due, and comes back when something else will be.
  func followTray() {
    trayWork?.cancel()
    trayWork = nil
    trayHover.look(at: uptime, held: trayDragging || !picked.isEmpty)
    if trayOpen != trayHover.isOpen {
      trayOpen = trayHover.isOpen
      if !trayOpen { largeCapture = nil }
    }
    guard let due = trayHover.due else { return }
    let work = DispatchWorkItem { [weak self] in self?.followTray() }
    trayWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, due - uptime), execute: work)
  }
  /// Small again, as every recording begins.
  func closeTray() {
    trayWork?.cancel()
    trayWork = nil
    trayHover = TrayHover()
    trayParts = []
    trayDragging = false
    trayOpen = false
    largeCapture = nil
  }
  /// What the camera in the pill does, with the two taps that do the same.
  var cameraTip: Tip {
    guard let key = highlightShortcut?.label else { return Tip("Take a picture") }
    // One cap for each tap. A longer key would read as one chord, so it is spelled out.
    return key.count == 1
      ? Tip("Take a picture", keys: key + key) : Tip("Take a picture · tap \(key) twice")
  }
}

extension View {
  /// What the recording captured sits at the left of the pill, no taller than the pill.
  func withCaptureStack(_ s: Studio) -> some View {
    overlay(alignment: .leading) {
      if s.showsStack {
        // The pill keeps room at its left for the eyes while they are closed.
        CaptureStack(s: s).offset(
          x: RecordingPill.room(s) - RecordingPill.width(s) - CaptureStack.gap - CaptureStack.width)
      }
    }
  }
}

/// The last thing captured, as a tiny picture with a count. No taller than the pill.
struct CaptureStack: View {
  @ObservedObject var s: Studio
  @Environment(\.accessibilityReduceMotion) private var still
  static let width: CGFloat = 60, height: CGFloat = 40, gap: CGFloat = 6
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
    .pointerWatched { s.trayPointer(.stack, inside: $0) }
    .onDisappear { s.trayPointer(.stack, inside: false) }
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
