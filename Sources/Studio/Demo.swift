import AppKit
import SwiftUI

/// A screen recording of one feature. The file's name says which.
struct DemoClip: Equatable {
  let slug: String, url: URL, made: Date
}
/// The demo that is being recorded.
struct Demo: Equatable {
  enum State { case starting, filming, saving }
  let feature: String
  var state = State.starting, started: Double, seconds = 0
}

/// One clip for each feature, in the app's own folder.
@MainActor final class DemoStore: ObservableObject {
  @Published private(set) var clips = [String: DemoClip]()
  let root: URL
  init(root: URL) {
    self.root = root
    reload()
  }
  func clip(_ slug: String) -> URL { root.appendingPathComponent(slug + ".mp4") }
  /// The folder is the truth, as with snaps.
  func reload() {
    let keys: Set<URLResourceKey> = [.contentModificationDateKey, .isRegularFileKey]
    var found = [String: DemoClip]()
    for feature in FeatureCatalog.all {
      let url = clip(feature.slug)
      guard let facts = try? url.resourceValues(forKeys: keys), facts.isRegularFile == true
      else { continue }
      found[feature.slug] = DemoClip(
        slug: feature.slug, url: url, made: facts.contentModificationDate ?? .distantPast)
    }
    if found != clips { clips = found }
  }
  /// Where a new clip is written. It is hidden, and the old clip stays, until this one is done.
  func newFile(_ slug: String) throws -> URL {
    try Files.dir(root)
    let url = root.appendingPathComponent(".\(slug).mp4")
    if Files.fm.fileExists(atPath: url.path) { try Files.fm.removeItem(at: url) }
    return url
  }
  /// What a crash in the middle of a demo left behind. macOS cannot play it.
  func removeUnfinished() {
    let files = (try? Files.fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
    for url in files where url.lastPathComponent.hasPrefix(".") && url.pathExtension == "mp4" {
      try? Files.fm.removeItem(at: url)
    }
  }
  /// Puts a finished file in its place and moves the clip it replaces to the Trash.
  func keep(_ file: URL, as slug: String, trash: (URL) throws -> URL) throws {
    let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    guard size > 0 else { throw Issue("The demo has no picture in it.") }
    try? Files.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    defer { reload() }
    let place = clip(slug)
    if Files.fm.fileExists(atPath: place.path) {
      do { _ = try trash(place) } catch {
        // Neither is lost: the new one gets a name of its own.
        var spare = root.appendingPathComponent(slug + "-2.mp4"), copy = 3
        while Files.fm.fileExists(atPath: spare.path) {
          spare = root.appendingPathComponent("\(slug)-\(copy).mp4")
          copy += 1
        }
        try Files.fm.moveItem(at: file, to: spare)
        throw Issue(
          "The old clip could not be moved to the Trash. The new one is next to it, as \(spare.lastPathComponent).")
      }
    }
    try Files.fm.moveItem(at: file, to: place)
  }
}

/// Record a demo: the whole screen, with the widget in it and everything still working.
extension Studio {
  func recordDemo(_ feature: Feature) {
    if let demo {
      if demo.feature != feature.slug || demo.state != .saving {
        message = "A demo is already recording. Finish it first."
      }
      return
    }
    guard phase == .idle, !pasting, snapState == .off else {
      message = "Finish what you are recording first, then record the demo."
      return
    }
    guard !quitting, let demoFilm, let display = demoDisplay() else { return }
    stopLearning()
    guard screenAllowed() else {
      toast("Allow Screen Recording, then record again", "rectangle.dashed.badge.record")
      permissions("Screen Recording")
      return
    }
    message = ""
    demo = Demo(feature: feature.slug, started: uptime)
    if feature.inWindow {
      if let page = feature.destination { goTo(page, section: feature.section) }
    } else {
      onStepAside()
    }
    // On screen before filming starts, or macOS could not leave it out.
    let hidden = onDemo(display)
    Task {
      do {
        // The window is gone from the first frame.
        try await Task.sleep(nanoseconds: 250_000_000)
        let url = try demos.newFile(feature.slug)
        demoFile = url
        try await demoFilm.start(
          .screen(display), to: url, sound: snapSound, hidden: hidden, level: { _ in },
          failed: { [weak self] in self?.demoStopped($0) })
        demoRuns = true
        demo?.started = uptime
        // Finish may have been pressed while it was starting.
        if demo?.state == .saving { await saveDemo() } else { demo?.state = .filming }
      } catch { demoFailed(error) }
    }
  }
  func finishDemo() {
    guard demo != nil, demo?.state != .saving else { return }
    demo?.state = .saving
    if demoRuns { Task { await saveDemo() } }
  }
  private func saveDemo() async {
    guard let slug = demo?.feature, let file = demoFile else { return }
    do {
      try await demoFilm?.stop()
      try demos.keep(file, as: slug, trash: snaps.trash)
      log(.demoSaved)
      endDemo(showing: slug)
    } catch { demoFailed(error) }
  }
  /// macOS ended the recording. What it wrote so far is still worth keeping.
  private func demoStopped(_ error: Error) {
    guard demo != nil, demo?.state != .saving else { return }
    message = error.localizedDescription
    finishDemo()
  }
  private func demoFailed(_ error: Error) {
    log(.demoFailed, errorCode: (error as NSError).code)
    message = "Couldn't record the demo. " + error.localizedDescription
    endDemo(showing: demo?.feature)
  }
  private func endDemo(showing slug: String?) {
    demo = nil
    demoFile = nil
    demoRuns = false
    _ = onDemo(nil)
    guard !quitting else { return }
    openFeature = slug
    onOpenStudio(.features)
  }
  func tickDemo() {
    guard let demo, demo.state == .filming else { return }
    let seconds = Int(uptime - demo.started)
    if demo.seconds != seconds { self.demo?.seconds = seconds }
  }
  /// A demo that is being recorded is finished first, so the file is complete.
  func settleDemo() async {
    quitting = true
    finishDemo()
    let limit = uptime + 16
    while demo != nil, uptime < limit { try? await Task.sleep(nanoseconds: 30_000_000) }
  }

  @discardableResult func copyDemo(_ clip: DemoClip) -> Bool {
    promptBoard.clearContents()
    return promptBoard.writeObjects([clip.url as NSURL])
  }
  func deleteDemo(_ clip: DemoClip) {
    do { _ = try snaps.trash(clip.url) } catch {
      message = "Could not move the clip to the Trash. " + error.localizedDescription
    }
    demos.reload()
  }

  /// Opens a page, and the right part of Settings.
  func goTo(_ page: Page, section: String? = nil, setting: String? = nil) {
    stopLearning()
    openSetting = setting
    openSection = section
    self.page = page
  }
  /// The `?` next to a page's title.
  func explain(_ slug: String) {
    openFeature = slug
    goTo(.features)
  }
  /// The keys in use now, for the texts of the catalog.
  var featureKeys: [String: String] {
    let presses = pressShortcuts
    return FeatureCatalog.keys(
      keys.bindings, highlight: highlightShortcut, snap: presses[.snap], record: presses[.record],
      recordFace: presses[.recordFace], preview: presses[.preview], send: sendShortcut)
  }
}

/// The time and Finish, at the top of the display that is filmed. Left out of the video.
struct DemoBarView: View {
  static let size = NSSize(width: 190, height: 42)
  @ObservedObject var s: Studio
  var body: some View {
    let seconds = s.demo?.seconds ?? 0
    HStack(spacing: 9) {
      Circle().fill(cancelRed.opacity(s.demo?.state == .filming ? 1 : 0.35))
        .frame(width: 10, height: 10)
      Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
        .font(.system(size: 13, weight: .medium, design: .monospaced))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("Recording a demo, \(seconds) seconds")
      Group {
        if s.demo?.state == .saving {
          ProgressView().controlSize(.small).scaleEffect(0.8).accessibilityLabel("Saving the demo")
        } else {
          Button {
            s.finishDemo()
          } label: {
            Text("Finish").font(.system(size: 12, weight: .semibold)).foregroundStyle(paleInk)
              .frame(width: 72, height: 28).background(paleFill, in: Capsule()).contentShape(Capsule())
          }.buttonStyle(.plain).tip("Stop filming and save the demo")
        }
      }.frame(width: 72, height: 28)
    }.padding(.leading, 14).padding(.trailing, 4).frame(width: Self.size.width - 6, height: 36)
      .background(night, in: Capsule())
      .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.8).allowsHitTesting(false))
      .contentShape(Capsule())
      // It can be moved off what it covers, such as the shelf under the camera.
      .gesture(WindowDragGesture())
      .foregroundStyle(.white).environment(\.colorScheme, .dark)
      .frame(width: Self.size.width, height: Self.size.height)
  }
}
@MainActor final class DemoBar {
  private let studio: Studio
  private(set) var panel: NSPanel?
  init(studio: Studio) { self.studio = studio }
  var windows: [CGWindowID] {
    guard let panel, panel.windowNumber > 0 else { return [] }
    return [CGWindowID(panel.windowNumber)]
  }
  /// Under the menu bar and the camera, in the middle.
  static func frame(visible: NSRect) -> NSRect {
    let size = DemoBarView.size
    return NSRect(
      x: (visible.midX - size.width / 2).rounded(), y: (visible.maxY - size.height - 8).rounded(),
      width: size.width, height: size.height)
  }
  func show(on screen: NSScreen) {
    hide()
    let panel = DockPanel(
      contentRect: Self.frame(visible: screen.visibleFrame),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isFloatingPanel = true
    // Over the shelf under the camera, which could otherwise hide Finish.
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.contentView = WidgetHost(rootView: DemoBarView(s: studio))
    panel.orderFrontRegardless()
    self.panel = panel
  }
  func hide() {
    panel?.close()
    panel = nil
  }
}
