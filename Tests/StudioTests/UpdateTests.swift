import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// Made-up apps of a few kilobytes in a temporary folder. Nothing is opened.
@MainActor private final class UpdateBench {
  let root = temporaryFolder(), app: URL, updates: Updates
  var opened = [URL]()
  var failed: Bool { updates.defaults.bool(forKey: Updates.failed) }
  private let suite = "updates-" + UUID().uuidString
  init() throws {
    app = root.appendingPathComponent("Applications/OpenCapture.app")
    updates = Updates(root: root, app: app)
    updates.defaults = try #require(UserDefaults(suiteName: suite))
    updates.open = { [unowned self] in opened.append($0) }
  }
  var folder: UpdateFolder { updates.folder }
  var old: URL { folder.old.appendingPathComponent("OpenCapture.app") }
  func end() {
    updates.defaults.removePersistentDomain(forName: suite)
    try? Files.fm.removeItem(at: root)
  }
  /// `signer` stands in for a certificate. Nil has only the hash of the build.
  func make(_ url: URL, _ version: String, id: String = "x.y", signer: String? = "one") throws {
    try? Files.fm.removeItem(at: url)
    let inside = url.appendingPathComponent("Contents/MacOS")
    try Files.fm.createDirectory(at: inside, withIntermediateDirectories: true)
    try Files.fm.copyItem(atPath: "/usr/bin/true", toPath: inside.path + "/a")
    let info: NSDictionary = [
      "CFBundleIdentifier": id, "CFBundleShortVersionString": version, "CFBundleExecutable": "a",
      "CFBundlePackageType": "APPL",
    ]
    try info.write(to: url.appendingPathComponent("Contents/Info.plist"))
    let sign = Process()
    sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    let rule = signer.map { ["-i", $0, "-r=designated => identifier \"\($0)\""] } ?? []
    sign.arguments = ["--force", "-s", "-"] + rule + [url.path]
    sign.standardError = FileHandle.nullDevice
    try sign.run()
    sign.waitUntilExit()
    try #require(sign.terminationStatus == 0)
  }
  func version(_ url: URL) -> String? {
    NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))?[
      "CFBundleShortVersionString"] as? String
  }
  func damage(_ url: URL) throws {
    try Data("half".utf8).write(to: url.appendingPathComponent("Contents/MacOS/a"))
  }
}
private final class Count: @unchecked Sendable { var value = 0 }

@MainActor struct UpdateTests {
  @Test func onlyANewerWholeCopyOfThisAppCounts() async throws {
    let b = try UpdateBench()
    defer { b.end() }
    try b.make(b.app, "1.9.0")
    await b.updates.look()
    #expect(b.updates.ready == nil)
    for (version, id, signer, offered) in [
      ("1.9.0", "x.y", "one", false), ("1.8.9", "x.y", "one", false),
      ("1.10.0", "other", "one", false), ("1.10.0", "x.y", "two", false),
      ("1.10.0", "x.y", "one", true),
    ] {
      try b.make(b.folder.waiting, version, id: id, signer: signer)
      await b.updates.look()
      #expect(b.updates.ready == (offered ? version : nil), "\(version) \(id) \(signer)")
    }
    try b.make(b.folder.waiting, "1.11.0")
    try b.damage(b.folder.waiting)
    await b.updates.look()
    #expect(b.updates.ready == nil)
    // A link is not a copy: only the link would move.
    let real = b.root.appendingPathComponent("Elsewhere.app")
    try b.make(real, "1.12.0")
    try Files.fm.removeItem(at: b.folder.waiting)
    try Files.fm.createSymbolicLink(at: b.folder.waiting, withDestinationURL: real)
    #expect(b.folder.find() == nil)
  }
  @Test func anAppWithoutIdentityTakesAnyWholeCopy() throws {
    let b = try UpdateBench()
    defer { b.end() }
    try b.make(b.app, "1.9.0", signer: nil)
    try b.make(b.folder.waiting, "1.10.0")
    #expect(b.folder.find() != nil && b.folder.isWhole())
  }
  @Test func eachCopyIsReadOnce() async throws {
    let b = try UpdateBench(), reads = Count()
    defer { b.end() }
    b.updates.whole = {
      reads.value += 1
      return $0.isWhole()
    }
    try b.make(b.app, "1.9.0")
    try b.make(b.folder.waiting, "1.10.0")
    for _ in 0..<3 { await b.updates.look() }
    #expect(reads.value == 1 && b.updates.ready == "1.10.0")
    // Another copy of the same version, beside the first so it cannot get its number.
    let next = b.root.appendingPathComponent("Next.app")
    try b.make(next, "1.10.0")
    try b.damage(next)
    try Files.fm.removeItem(at: b.folder.waiting)
    try Files.fm.moveItem(at: next, to: b.folder.waiting)
    for _ in 0..<3 { await b.updates.look() }
    #expect(reads.value == 2 && b.updates.ready == nil)
  }
  @Test func quittingSwitchesAndOnlyTheButtonOpensItAgain() async throws {
    for restarting in [false, true] {
      let b = try UpdateBench()
      defer { b.end() }
      try b.make(b.app, "1.9.0")
      b.updates.begin { false }
      // Put there a moment before quitting, so nothing has looked at it yet.
      try b.make(b.folder.waiting, "1.10.0")
      b.updates.restarting = restarting
      await b.updates.finish()
      #expect(b.version(b.app) == "1.10.0" && b.version(b.old) == "1.9.0")
      #expect(!Files.fm.fileExists(atPath: b.folder.waiting.path))
      #expect(b.opened == (restarting ? [b.app] : []) && !b.failed)
    }
  }
  @Test func aRefusedMoveKeepsTheOldAppAndSaysSo() async throws {
    let b = try UpdateBench()
    defer { b.end() }
    try b.make(b.app, "1.9.0")
    try b.make(b.folder.waiting, "1.10.0")
    b.updates.begin { false }
    // It goes away after it was checked.
    b.updates.whole = {
      try? Files.fm.removeItem(at: $0.waiting)
      return true
    }
    b.updates.restarting = true
    await b.updates.finish()
    #expect(b.version(b.app) == "1.9.0" && b.opened == [b.app] && b.failed)
    #expect(!b.folder.swap() && b.version(b.app) == "1.9.0")

    let s = Studio(root: b.root.appendingPathComponent("Library"))
    s.updates.defaults = b.updates.defaults
    s.beginUpdates()
    #expect(s.message.contains("could not switch") && !b.failed)
  }
  /// A second OpenCapture quits at once. It must not change the app the first one runs from.
  @Test func aCopyThatNeverStartedChangesNothing() async throws {
    let b = try UpdateBench()
    defer { b.end() }
    try b.make(b.app, "1.9.0")
    try b.make(b.folder.waiting, "1.10.0")
    await b.updates.finish()
    #expect(b.version(b.app) == "1.9.0" && b.version(b.folder.waiting) == "1.10.0")
  }
  @Test func theOldVersionGoesWhenTheNewOneHasStartedWell() async throws {
    let b = try UpdateBench()
    defer { b.end() }
    try b.make(b.app, "1.10.0")
    try b.make(b.old, "1.9.0")
    try b.make(b.folder.waiting, "1.9.5")
    var well = false
    b.updates.begin { well }
    try await Task.sleep(nanoseconds: 100_000_000)
    #expect(b.version(b.old) == "1.9.0")
    well = true
    b.updates.tick()
    for _ in 0..<100 where Files.fm.fileExists(atPath: b.folder.waiting.path) {
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(b.version(b.old) == nil && b.version(b.folder.waiting) == nil)
    // A newer one that waits is never tidied away.
    try b.make(b.folder.waiting, "1.11.0")
    b.folder.tidy()
    #expect(b.version(b.folder.waiting) == "1.11.0" && b.version(b.app) == "1.10.0")
  }

  // MARK: When it is offered

  @Test func nothingIsOfferedWhileSomethingCouldBeLost() async throws {
    let b = try UpdateBench()
    defer { b.end() }
    try b.make(b.app, "1.9.0")
    try b.make(b.folder.waiting, "1.10.0")
    let s = Studio(root: b.root, app: b.app)
    var quits = 0
    s.updates.quit = { quits += 1 }
    await s.updates.look()
    #expect(s.offersUpdate == "1.10.0")
    let work: [(String, () -> Void, () -> Void)] = [
      ("recording", { s.phase = .recording }, { s.phase = .idle }),
      ("paused", { s.phase = .paused }, { s.phase = .idle }),
      ("transcribing", { s.phase = .transcribing }, { s.phase = .idle }),
      ("cleaning", { s.phase = .cleaning }, { s.phase = .idle }),
      ("microphone", { s.openingMicrophone = true }, { s.openingMicrophone = false }),
      ("pasting", { s.pasting = true }, { s.pasting = false }),
      ("picking", { s.snapState = .picking }, { s.snapState = .off }),
      ("filming", { s.snapState = .filming }, { s.snapState = .off }),
      ("saving a video", { s.snapState = .saving }, { s.snapState = .off }),
      ("demo", { s.demo = Demo(feature: "dictate", started: 0) }, { s.demo = nil }),
      ("note box", { s.noting = true }, { s.noting = false }),
      ("note", { s.noteDraft = "An idea" }, { s.noteDraft = "" }),
      ("adding words", { s.adding = true }, { s.adding = false }),
      ("changing words", { s.working = true }, { s.working = false }),
      ("field in the window", { s.unsaved = ["correction"] }, { s.unsaved = [] }),
      ("model download", { s.installing = "model" }, { s.installing = nil }),
      ("setup", { s.setup = SetupStep.allCases[0] }, { s.setup = nil }),
      ("tour question", { s.tourAsking = true }, { s.tourAsking = false }),
      ("tour", { s.tour = Tour(TourFacts(), at: 0) }, { s.tour = nil }),
      ("prompt that is not kept", {
        s.library.preferences.forgetsPrompts = true
        s.shelf = Shelf(text: "words")
      }, { s.shelf = nil }),
    ]
    for (name, start, end) in work {
      start()
      #expect(s.offersUpdate == nil, "\(name)")
      s.restartToUpdate()
      #expect(quits == 0 && !s.updates.restarting, "\(name)")
      end()
      #expect(s.offersUpdate == "1.10.0", "\(name)")
    }
    s.restartToUpdate()
    #expect(quits == 1 && s.updates.restarting)
  }
  @Test func theButtonIsInThePanelTheWindowAndTheMenu() async throws {
    let b = try UpdateBench()
    defer { b.end() }
    try b.make(b.app, "1.9.0")
    let s = Studio(root: b.root, app: b.app), delegate = AppDelegate(studio: s)
    let menu = delegate.makeStatusMenu()
    func offered() throws -> [Bool] {
      delegate.menuNeedsUpdate(menu)
      let item = try #require(menu.item(withTitle: "Update Ready, Restart"))
      #expect(item.action == #selector(AppDelegate.restartToUpdate) && item.toolTip != nil)
      return [
        NSHostingView(rootView: UpdateRow(s: s)).fittingSize.height > 0,
        NSHostingView(rootView: UpdateBanner(s: s)).fittingSize.height > 0, !item.isHidden,
      ]
    }
    #expect(try offered() == [false, false, false])
    try b.make(b.folder.waiting, "1.10.0")
    await s.updates.look()
    #expect(try offered() == [true, true, true])
    s.phase = .recording
    #expect(try offered() == [false, false, false])
  }
  /// Text in a field counts until it is saved or its page is left.
  @Test func aFieldWithUnsavedTextIsNoticed() async throws {
    let s = Studio(root: temporaryFolder())
    struct Field: View {
      @ObservedObject var s: Studio
      let waiting: Bool
      var body: some View { Text("x").unsaved("field", waiting, s) }
    }
    let host = NSHostingView(rootView: Field(s: s, waiting: true))
    func settle() async throws {
      host.layoutSubtreeIfNeeded()
      for _ in 0..<10 { try await Task.sleep(nanoseconds: 10_000_000) }
    }
    host.frame.size = NSSize(width: 50, height: 50)
    try await settle()
    #expect(s.unsaved == ["field"])
    host.rootView = Field(s: s, waiting: false)
    try await settle()
    #expect(s.unsaved.isEmpty)
  }

  /// Set OPENCAPTURE_VIEW_CAPTURES to a folder to save pictures. Nothing appears on screen.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func captures() async throws {
    let to = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"]!)
    let b = try UpdateBench()
    defer { b.end() }
    try b.make(b.app, "1.9.0")
    try b.make(b.folder.waiting, "1.10.0")
    let s = Studio(root: b.root, app: b.app)
    s.ready = true
    await s.updates.look()
    func save(_ view: some View, _ size: NSSize?, _ name: String) throws {
      let host = NSHostingView(rootView: view)
      host.frame.size = size ?? host.fittingSize
      host.layoutSubtreeIfNeeded()
      let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: image)
      try image.representation(using: .png, properties: [:])?.write(
        to: to.appendingPathComponent(name + ".png"))
    }
    try save(StudioView(s: s), NSSize(width: 930, height: 650), "update-window")
    try save(TrayView(s: s, usage: UsageMonitor(), scrolls: false) { _ in }, nil, "update-tray")
  }
}
