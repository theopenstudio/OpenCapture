import AVFoundation
import AppKit
import ScreenCaptureKit

/// How long the start of a video took, in seconds since the Mac started.
struct FilmTiming: Equatable {
  /// The recorder was asked to start, knew what to film, and had its first picture in the file.
  var asked: Double, found = 0.0, picture = 0.0
}

/// What macOS lets us film. Asking takes a moment, so it is asked ahead of time and a video can
/// start at once. This only looks up names and sizes. It records nothing.
@MainActor final class ScreenContent {
  static let shared = ScreenContent()
  /// The part of an answer that can go out of date in a way that matters.
  struct Facts: Equatable {
    var displays = [CGDirectDisplayID: CGRect](), windows = Set<CGWindowID>()
    /// OpenCapture itself is in it, so it can be left out as a whole.
    var hasUs = false
  }
  private var known: SCShareableContent?, asking: Task<Void, Never>?, pending: DispatchWorkItem?
  /// The answer is current again after displays or our own window changed.
  var changed: @MainActor () -> Void = {}
  private var observers = [NSObjectProtocol](), warmed = false
  /// Asks macOS. Tests answer in its place.
  var ask: @MainActor () async throws -> SCShareableContent = {
    try await .excludingDesktopWindows(false, onScreenWindowsOnly: true)
  }
  /// How long macOS may take to answer ahead of time, in seconds.
  var patience = 10.0

  /// A video may start from an older answer when the display is as it was, and every ordinary
  /// window of ours is in it. Windows of other apps do not matter: they are filmed anyway.
  nonisolated static func covers(
    _ facts: Facts, display: CGDirectDisplayID?, frame: CGRect, windows: Set<CGWindowID>
  ) -> Bool {
    guard let display, facts.hasUs else { return false }
    return facts.displays[display] == frame && windows.isSubset(of: facts.windows)
  }
  private static func facts(_ content: SCShareableContent) -> Facts {
    Facts(
      displays: Dictionary(content.displays.map { ($0.displayID, $0.frame) }) { first, _ in first },
      windows: Set(content.windows.map(\.windowID)),
      hasUs: content.applications.contains { $0.processID == getpid() })
  }
  /// The windows people know as OpenCapture's. They are filmed like any other app's.
  static var ordinary: Set<CGWindowID> {
    Set(
      (NSApp?.windows ?? []).filter { $0.isVisible && $0.styleMask.contains(.titled) }
        .compactMap(\.captureID))
  }

  /// The windows with the line of highlighting, while that belongs in the video.
  static var line: () -> Set<CGWindowID> = { [] }
  static var filmed: Set<CGWindowID> { ordinary.union(line()) }

  func content(for screen: NSScreen) async throws -> SCShareableContent {
    if let known, let number = screen.number,
      Self.covers(
        Self.facts(known), display: number, frame: CGDisplayBounds(number), windows: Self.filmed)
    {
      return known
    }
    let fresh = try await ask()
    known = fresh
    return fresh
  }
  /// The next video would start from an older answer.
  var isKnown: Bool { known != nil }
  func forget() { known = nil }

  /// Keeps the answer current: at launch, and when displays or our own window change.
  func follow(allowed: @escaping @MainActor () -> Bool) {
    guard observers.isEmpty else { return }
    let center = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
    func watch(_ center: NotificationCenter, _ name: Notification.Name, ordinary: Bool = false) {
      observers.append(
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
          let titled = (note.object as? NSWindow)?.styleMask.contains(.titled) == true
          guard !ordinary || titled else { return }
          MainActor.assumeIsolated { self?.refresh(allowed) }
        })
    }
    watch(center, NSApplication.didChangeScreenParametersNotification)
    watch(workspace, NSWorkspace.didWakeNotification)
    watch(workspace, NSWorkspace.screensDidWakeNotification)
    watch(center, NSWindow.didChangeOcclusionStateNotification, ordinary: true)
    refresh(allowed)
  }
  /// Several changes come together, so it waits for them to settle.
  func refresh(_ allowed: @escaping @MainActor () -> Bool) {
    pending?.cancel()
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        guard let self, self.asking == nil, allowed() else { return }
        self.asking = Task {
          defer { self.asking = nil }
          // macOS sometimes never answers. The next change asks again.
          guard let fresh = try? await screenAnswer(within: self.patience, self.ask)
          else { return self.forget() }
          self.known = fresh
          self.changed()
          self.warm(fresh)
        }
      }
    }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
  }
  /// The first video after launch would wait while macOS loads what it records with. Making these
  /// once loads it. Nothing is started, and no file is made.
  private func warm(_ content: SCShareableContent) {
    guard !warmed, let display = content.displays.first else { return }
    warmed = true
    let filter = SCContentFilter(display: display, excludingWindows: [])
    _ = SCStream(filter: filter, configuration: SCStreamConfiguration(), delegate: nil)
    DispatchQueue.global(qos: .utility).async {
      let nowhere = FileManager.default.temporaryDirectory
        .appendingPathComponent("opencapture-warm-\(UUID().uuidString).mp4")
      guard let writer = try? AVAssetWriter(outputURL: nowhere, fileType: .mp4) else { return }
      let input = AVAssetWriterInput(
        mediaType: .video,
        outputSettings: [
          AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 1280, AVVideoHeightKey: 720,
        ])
      if writer.canAdd(input) { writer.add(input) }
    }
  }
}

extension NSWindow {
  /// Its number for macOS's recorder. A window without one, or with a number that does not fit, as
  /// some in the menu bar have, cannot be filmed or left out by it.
  var captureID: CGWindowID? { Self.captureID(windowNumber) }
  nonisolated static func captureID(_ number: Int) -> CGWindowID? {
    number > 0 ? CGWindowID(exactly: number) : nil
  }
}
extension NSScreen {
  var number: CGDirectDisplayID? {
    deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID
  }
}
extension SnapTarget {
  var screen: NSScreen {
    switch self {
    case .area(_, let screen), .window(_, let screen), .screen(let screen): return screen
    }
  }
}
