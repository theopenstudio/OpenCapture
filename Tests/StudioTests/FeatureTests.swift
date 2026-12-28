import AVFoundation
import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

@MainActor struct FeatureTests {
  private let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  private func text(_ path: String) throws -> String {
    try String(contentsOf: repository.appendingPathComponent(path), encoding: .utf8)
  }

  // MARK: The catalog

  @Test func everyEntryFollowsTheRules() throws {
    let all = FeatureCatalog.all
    #expect(Set(all.map(\.slug)).count == all.count && Set(all.map(\.title)).count == all.count)
    #expect(Set(all.map(\.topic)) == Set(FeatureTopic.allCases))
    let changes = try text("CHANGELOG.md")
    let keys = FeatureCatalog.standardKeys
    #expect(Set(keys.keys) == Set(FeatureCatalog.tokens))
    for f in all {
      #expect(f.slug.range(of: "^[a-z0-9]+(-[a-z0-9]+)*$", options: .regularExpression) != nil)
      #expect(f.title.split(separator: " ").count <= 7, "\(f.slug): \(f.title)")
      #expect((2...6).contains(f.intents.count), "\(f.slug)")
      let words = ([f.title, f.summary] + f.highlights + f.intents).joined(separator: "\n")
      for bad in ["\u{2014}", "\u{2013}", ";", "ARI-", "http"] {
        #expect(!words.contains(bad), "\(f.slug) has \(bad)")
      }
      let filled = FeatureCatalog.fill(words, keys)
      #expect(!filled.contains("{") && !filled.contains("}"), "\(f.slug): \(filled)")
      #expect(filled.components(separatedBy: "**").count % 2 == 1, "\(f.slug) has an open bold mark")
      // 1.13.0 is written in the changelog when it is released.
      #expect(
        [FeatureCatalog.first, "1.13.0"].contains(f.since)
          || changes.contains("## \(f.since)\n"), "\(f.slug): \(f.since)")
      if case .symbol(let name) = f.icon {
        #expect(
          NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil,
          "\(f.slug): \(name)")
      }
      #expect(!f.inWindow || f.destination != nil, "\(f.slug)")
      if let section = f.section {
        #expect(f.destination == .settings)
        #expect(Options(s: Studio(root: temporaryFolder())).sections.contains(section), "\(f.slug): \(section)")
      }
    }
  }
  @Test func everyControlHasAnEntry() {
    let slugs =
      WidgetTip.allCases.map(\.feature) + Page.allCases.map(\.feature)
      + CaptureMode.allCases.map(\.feature) + Action.allCases.map(\.feature)
    for slug in slugs { #expect(FeatureCatalog.feature(slug) != nil, "\(slug)") }
  }
  /// To write the file again: OPENSPEECH_WRITE_FEATURES=1 swift test --filter FeatureTests
  @Test func theFileInTheRepositoryIsUpToDate() throws {
    let made = FeatureCatalog.markdown()
    if ProcessInfo.processInfo.environment["OPENSPEECH_WRITE_FEATURES"] == "1" {
      try made.write(
        to: repository.appendingPathComponent("FEATURES.md"), atomically: true, encoding: .utf8)
    }
    let current = (try? text("FEATURES.md")) == made
    #expect(current, "FEATURES.md is out of date. Run this test with OPENSPEECH_WRITE_FEATURES=1.")
    for f in FeatureCatalog.all { #expect(made.contains("(#\(f.slug))")) }
  }
  @Test func searchFindsWhatPeopleType() {
    func slugs(_ query: String) -> [String] { FeatureCatalog.find(query).map(\.slug) }
    #expect(slugs("comma").contains("spoken-commands"))
    #expect(slugs("I pressed ESC by mistake") == ["save-this"])
    #expect(slugs("How do I record the screen?").contains("demos"))
    #expect(slugs("recording drafts").contains("drafts"))
    #expect(slugs("xyzzy").isEmpty)
    for f in FeatureCatalog.all {
      #expect(slugs(f.title).contains(f.slug), "\(f.title)")
      for intent in f.intents { #expect(slugs(intent).contains(f.slug), "\(intent)") }
    }
  }
  @Test func textsShowTheKeysInUse() throws {
    let b = SnapBench()
    defer { b.end() }
    let before = b.s.featureKeys
    #expect(before["snap"] == b.s.snapShortcut?.label)
    b.s.library.preferences.snapOff = true
    #expect(b.s.featureKeys["snap"] == "the Snap keys")
    let dictate = try #require(FeatureCatalog.feature("dictate"))
    #expect(FeatureCatalog.fill(dictate.summary, before).contains(before["dictate"]!))
  }
  @Test func helpAndTakeMeThereOpenTheRightPlace() {
    let b = SnapBench()
    defer { b.end() }
    b.s.page = .history
    b.s.explain(b.s.page.feature)
    #expect(b.s.page == .features && b.s.openFeature == "history")
    b.s.goTo(.settings, section: "Storage")
    #expect(b.s.page == .settings && b.s.openSection == "Storage")
    b.s.goTo(.desk)
    #expect(b.s.openSection == nil)
  }

  // MARK: Demos

  /// A demo with nothing real behind it.
  @MainActor private final class DemoBench {
    let b = SnapBench(), film = FakeFilm()
    var bar = [Bool](), aside = 0, opened = [Page]()
    var s: Studio { b.s }
    init() {
      s.demoFilm = film
      s.demoDisplay = { NSScreen.screens.first }
      s.onDemo = { [unowned self] screen in
        bar.append(screen != nil)
        return screen == nil ? [] : [77]
      }
      s.onStepAside = { [unowned self] in aside += 1 }
      s.onOpenStudio = { [unowned self] in opened.append($0) }
    }
    var bin: URL { b.folder.appendingPathComponent("Bin") }
    func clip(_ slug: String) -> URL { b.folder.appendingPathComponent("Demos/\(slug).mp4") }
    func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
    func record(_ slug: String) throws { s.recordDemo(try #require(FeatureCatalog.feature(slug))) }
    func files() -> [String] {
      ((try? FileManager.default.contentsOfDirectory(atPath: b.folder.appendingPathComponent("Demos").path)) ?? []).sorted()
    }
  }

  @Test func aDemoIsFilmedAndShownOnItsFeature() async throws {
    let d = DemoBench()
    defer { d.b.end() }
    try d.record("dictate")
    #expect(d.s.demo?.feature == "dictate" && d.s.demo?.state == .starting)
    #expect(d.aside == 1 && d.bar == [true])
    try await d.b.until { d.s.demo?.state == .filming }
    // Everything in the widget still works.
    #expect(d.s.snapState == .off && d.s.phase == .idle)
    #expect(d.film.url?.lastPathComponent == ".dictate.mp4" && d.s.demos.clips.isEmpty)
    d.s.demo?.started -= 65
    d.s.tickDemo()
    #expect(d.s.demo?.seconds == 65)
    d.s.finishDemo()
    d.s.finishDemo()
    try await d.b.until { d.s.demo == nil }
    #expect(d.film.stopped == 1 && d.bar == [true, false] && d.opened == [.features])
    #expect(d.s.openFeature == "dictate" && d.s.message.isEmpty)
    #expect(d.s.demos.clips["dictate"]?.url.lastPathComponent == "dictate.mp4")
    #expect(d.files() == ["dictate.mp4"])
    let mode = try FileManager.default.attributesOfItem(atPath: d.clip("dictate").path)[.posixPermissions]
    #expect((mode as? NSNumber)?.intValue == 0o600)
    #expect(StorageUsage.measure(root: d.b.folder, resources: d.b.folder).demos == 5)
  }
  @Test func aDemoOfThePageItselfKeepsTheWindow() async throws {
    let d = DemoBench()
    defer { d.b.end() }
    let feature = try #require(FeatureCatalog.all.first { $0.inWindow && $0.section != nil })
    d.s.recordDemo(feature)
    #expect(d.aside == 0 && d.s.page == feature.destination && d.s.openSection == feature.section)
    d.s.finishDemo()
    try await d.b.until { d.s.demo == nil }
  }
  @Test func finishWorksWhileItIsStillStarting() async throws {
    let d = DemoBench()
    defer { d.b.end() }
    d.film.slow = true
    try d.record("pause")
    d.s.finishDemo()
    #expect(d.s.demo?.state == .saving && d.film.stopped == 0)
    try await d.b.until { d.s.demo == nil }
    #expect(d.film.stopped == 1 && d.s.demos.clips["pause"] != nil)
  }
  @Test func recordingAgainReplacesTheClipOnlyWhenItIsDone() async throws {
    let d = DemoBench()
    defer { d.b.end() }
    try Files.dir(d.b.folder.appendingPathComponent("Demos"))
    try Data("old".utf8).write(to: d.clip("tray"))
    d.s.demos.reload()
    try d.record("tray")
    try await d.b.until { d.s.demo?.state == .filming }
    #expect(d.read(d.clip("tray")) == "old")
    d.s.finishDemo()
    try await d.b.until { d.s.demo == nil }
    #expect(d.read(d.clip("tray")) == "video")
    #expect(d.read(d.bin.appendingPathComponent("tray.mp4")) == "old")
    // With no Trash to move it to, neither one is lost.
    struct NoTrash: Error {}
    d.s.snaps.trash = { _ in throw NoTrash() }
    try Data("kept".utf8).write(to: d.clip("tray"))
    try d.record("tray")
    try await d.b.until { d.s.demo?.state == .filming }
    d.s.finishDemo()
    try await d.b.until { d.s.demo == nil }
    #expect(d.read(d.clip("tray")) == "kept" && d.read(d.clip("tray-2")) == "video")
    #expect(d.s.message.contains("tray-2.mp4"))
  }
  @Test func aDemoThatCannotStartKeepsTheOldClip() async throws {
    final class Broken: SnapFilming {
      func start(
        _ target: SnapTarget, to url: URL, sound: Bool, hidden: [CGWindowID],
        level: @escaping @MainActor (Double) -> Void, failed: @escaping @MainActor (Error) -> Void
      ) async throws { throw Issue("No screen.") }
      func stop() async throws {}
    }
    let d = DemoBench()
    defer { d.b.end() }
    try Files.dir(d.b.folder.appendingPathComponent("Demos"))
    try Data("old".utf8).write(to: d.clip("tray"))
    d.s.demos.reload()
    d.s.demoFilm = Broken()
    try d.record("tray")
    try await d.b.until { d.s.demo == nil }
    #expect(d.s.message.contains("No screen.") && d.bar.last == false && d.opened == [.features])
    #expect(d.read(d.clip("tray")) == "old" && !FileManager.default.fileExists(atPath: d.bin.path))
  }
  @Test func whatMacOSStoppedIsKept() async throws {
    let d = DemoBench()
    defer { d.b.end() }
    try d.record("history")
    try await d.b.until { d.s.demo?.state == .filming }
    d.film.failed?(Issue("The display was turned off."))
    try await d.b.until { d.s.demo == nil }
    #expect(d.s.demos.clips["history"] != nil && d.s.message == "The display was turned off.")
  }
  @Test func aDemoWaitsForWhateverIsRecording() async throws {
    let d = DemoBench()
    defer { d.b.end() }
    d.s.phase = .recording
    try d.record("tray")
    #expect(d.s.demo == nil && !d.s.message.isEmpty && d.bar.isEmpty && d.aside == 0)
    d.s.phase = .idle
    d.s.snap()
    #expect(d.s.snapState != .off)
    d.s.message = ""
    try d.record("tray")
    #expect(d.s.demo == nil && !d.s.message.isEmpty)
    d.b.picker.choose(nil)
    try await d.b.until { d.s.snapState == .off }
    try d.record("tray")
    #expect(d.s.demo?.feature == "tray" && d.s.message.isEmpty)
    // One at a time.
    try d.record("history")
    #expect(d.s.demo?.feature == "tray" && !d.s.message.isEmpty)
    d.s.finishDemo()
    try await d.b.until { d.s.demo == nil }
  }
  @Test func aSnapCanBeTakenDuringADemo() async throws {
    let d = DemoBench()
    defer { d.b.end() }
    try d.record("snap-picture")
    try await d.b.until { d.s.demo?.state == .filming }
    _ = try await d.b.snapPicture()
    #expect(d.s.demo?.state == .filming && d.film.stopped == 0)
    d.s.finishDemo()
    try await d.b.until { d.s.demo == nil }
  }
  @Test func quittingFinishesTheDemo() async throws {
    let d = DemoBench()
    defer { d.b.end() }
    try d.record("models")
    try await d.b.until { d.s.demo?.state == .filming }
    await d.s.settleDemo()
    #expect(d.s.demo == nil && d.film.stopped == 1 && d.read(d.clip("models")) == "video")
    // The window does not come back while the app is leaving.
    #expect(d.opened.isEmpty)
    try d.record("models")
    #expect(d.s.demo == nil)
  }
  @Test func clipsAreCopiedDeletedAndCleanedUp() async throws {
    let d = DemoBench()
    defer { d.b.end() }
    try Files.dir(d.b.folder.appendingPathComponent("Demos"))
    for name in ["tray.mp4", ".history.mp4", "something-else.mp4"] {
      try Data("video".utf8).write(to: d.b.folder.appendingPathComponent("Demos/" + name))
    }
    let again = DemoStore(root: d.b.folder.appendingPathComponent("Demos"))
    // Reading the folder changes nothing in it: another copy of the app may be filming.
    #expect(Array(again.clips.keys) == ["tray"] && d.files().contains(".history.mp4"))
    again.removeUnfinished()
    #expect(d.files() == ["something-else.mp4", "tray.mp4"])
    d.s.demos.reload()
    let clip = try #require(d.s.demos.clips["tray"])
    #expect(d.s.copyDemo(clip))
    #expect(
      (d.b.board.readObjects(forClasses: [NSURL.self]) as? [URL])?.first?.lastPathComponent
        == "tray.mp4")
    d.s.deleteDemo(clip)
    #expect(d.s.demos.clips.isEmpty)
    #expect(d.read(d.bin.appendingPathComponent("tray.mp4")) == "video")
  }
  @Test func theBarIsAtTheTopInTheMiddle() {
    let visible = NSRect(x: 1512, y: 40, width: 1920, height: 1015)
    let frame = DemoBar.frame(visible: visible)
    #expect(frame.midX == visible.midX && visible.contains(frame) && frame.maxY > visible.maxY - 12)
  }

  // MARK: Pictures

  private func capture(_ view: some View, _ size: NSSize, _ name: String, dark: Bool = false, wait: Double = 0.2)
    async throws
  {
    guard let folder = ProcessInfo.processInfo.environment["OPENSPEECH_VIEW_CAPTURES"] else { return }
    let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key))
    let window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = host
    window.orderBack(nil)
    defer { window.close() }
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(nanoseconds: UInt64(wait * 1e9))
    host.layoutSubtreeIfNeeded()
    let image = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    image.size = size
    host.cacheDisplay(in: host.bounds, to: image)
    try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    try image.representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
  }
  /// A real video, so the player has something to show.
  private func video(_ url: URL) async throws {
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 960, AVVideoHeightKey: 600,
      ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
    writer.add(input)
    #expect(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    for frame in 0..<10 {
      var buffer: CVPixelBuffer?
      CVPixelBufferCreate(nil, 960, 600, kCVPixelFormatType_32BGRA, nil, &buffer)
      let made = try #require(buffer)
      CVPixelBufferLockBaseAddress(made, [])
      memset(CVPixelBufferGetBaseAddress(made)!, 150, CVPixelBufferGetDataSize(made))
      CVPixelBufferUnlockBaseAddress(made, [])
      while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
      adaptor.append(made, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
    }
    input.markAsFinished()
    await writer.finishWriting()
    #expect(writer.status == .completed)
  }
  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENSPEECH_VIEW_CAPTURES"] != nil))
  func captures() async throws {
    let d = DemoBench()
    defer { d.b.end() }
    let s = d.s, window = NSSize(width: 960, height: 680), small = NSSize(width: 790, height: 545)
    s.page = .history
    try await capture(StudioView(s: s), window, "features-01-help-button")
    s.page = .features
    try await capture(StudioView(s: s), window, "features-02-page")
    s.openFeature = "dictate"
    try await capture(StudioView(s: s), small, "features-03-open-smallest-window")
    try Files.dir(d.b.folder.appendingPathComponent("Demos"))
    try await video(d.clip("tray"))
    s.demos.reload()
    s.openFeature = "tray"
    try await capture(StudioView(s: s), NSSize(width: 960, height: 760), "features-04-clip", wait: 0.9)
    s.openFeature = nil
    try await capture(
      FeaturesPage(s: s, search: "video").frame(width: 760, height: 560).background(paper)
        .foregroundStyle(ink).tint(fern), NSSize(width: 760, height: 560), "features-05-search")
    try await capture(
      FeaturesPage(s: s, search: "xyzzy").frame(width: 760, height: 200).background(paper)
        .foregroundStyle(ink).tint(fern), NSSize(width: 760, height: 200), "features-06-nothing")
    s.demo = Demo(feature: "tray", state: .filming, started: 0, seconds: 83)
    s.openFeature = "tray"
    try await capture(StudioView(s: s), NSSize(width: 960, height: 760), "features-07-recording", wait: 0.6)
    let bar = ZStack {
      Color(white: 0.55)
      DemoBarView(s: s)
    }
    try await capture(bar, DemoBarView.size, "demo-bar-filming", dark: true)
    s.demo?.state = .saving
    try await capture(bar, DemoBarView.size, "demo-bar-saving", dark: true)
    s.demo = nil
  }
}
