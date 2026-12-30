import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

private let sample = """
  # Changelog

  ## 1.10.0

  - **Ten.** The newest,
    on two lines.
  - A script for developers. <!-- developers -->

  ## 1.9.0

  - Nine.

  ## 1.8.1

  - Only for developers. <!-- developers -->

  ## 1.8.0

  - Eight.
  """

private let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent()

@MainActor private final class NewsBench {
  let b = SnapBench()
  var shown = [(versions: [String], news: Bool)]()
  var s: Studio { b.s }
  var seen: String? {
    get { s.defaults.string(forKey: WhatsNew.seenKey) }
    set { s.defaults.set(newValue, forKey: WhatsNew.seenKey) }
  }
  private let resources: URL
  init(_ version: String = "1.10.0", changelog: String? = sample) throws {
    resources = b.folder.appendingPathComponent("Resources")
    try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
    if let changelog {
      try changelog.write(
        to: resources.appendingPathComponent("CHANGELOG.md"), atomically: true, encoding: .utf8)
    }
    let studio = Studio(root: b.folder, resources: resources)
    studio.defaults = b.s.defaults
    studio.appVersion = version
    self.studio = studio
    studio.onWhatsNew = { [unowned self] in shown.append(($0.map(\.version), $1)) }
  }
  private var studio: Studio!
  var app: Studio { studio }
  func end() {
    s.defaults.removePersistentDomain(forName: b.folder.lastPathComponent)
    b.end()
  }
}

@MainActor struct WhatsNewTests {
  @Test func theChangelogIsReadForPeopleWhoUseTheApp() {
    let all = WhatsNew.releases(sample)
    #expect(all.map(\.version) == ["1.10.0", "1.9.0", "1.8.0"])
    #expect(all[0].lines == ["**Ten.** The newest, on two lines."])
    #expect(WhatsNew.releases("").isEmpty && WhatsNew.releases("## Soon\n- Later.").isEmpty)
    #expect(WhatsNew.releases("## 2.0.0\r\n\r\n- Windows lines.\r\n").first?.lines == ["Windows lines."])
  }
  @Test func versionsAreComparedByNumber() {
    let all = WhatsNew.releases(sample)
    func unseen(_ seen: String?, _ current: String = "1.10.0") -> [String] {
      WhatsNew.unseen(all, current: current, seen: seen).map(\.version)
    }
    #expect(unseen("1.8.0") == ["1.10.0", "1.9.0"])
    #expect(unseen("1.9.0") == ["1.10.0"])
    #expect(unseen("1.10.0").isEmpty && unseen("1.11.0").isEmpty)
    #expect(unseen(nil) == ["1.10.0"])
    // A newer version in the file than the app is not news yet.
    #expect(unseen("1.8.0", "1.9.0") == ["1.9.0"])
  }
  @Test func theRealChangelogHasThisVersionAndNoDeveloperLines() throws {
    let all = WhatsNew.read(repository)
    let script = try String(
      contentsOf: repository.appendingPathComponent("Scripts/build-app.py"), encoding: .utf8)
    let version = try #require(
      script.firstMatch(of: #/CFBundleShortVersionString="([0-9.]+)"/#)?.1)
    #expect(all.first?.version == String(version))
    #expect(script.contains(#"base/"CHANGELOG.md",resources/"CHANGELOG.md""#))
    let words = all.flatMap(\.lines).joined(separator: "\n")
    #expect(!words.contains("<!--") && !words.contains("Scripts/"))
    for line in all.flatMap(\.lines) { #expect((try? AttributedString(markdown: line)) != nil) }
  }

  /// The Studio of the bench has no library yet, which is what a first install looks like.
  private func front(_ b: NewsBench) { b.app.showNewsIfDue() }

  @Test func aFirstInstallOnlyRemembersTheVersion() throws {
    let b = try NewsBench()
    defer { b.end() }
    b.app.beginWhatsNew(returning: false)
    #expect(b.seen == "1.10.0")
    front(b)
    #expect(b.shown.isEmpty)
  }
  @Test func someoneWhoWasHereBeforeSeesThisVersionOnce() throws {
    for mark in ["returning", "history", "setup", "tour"] {
      let b = try NewsBench()
      defer { b.end() }
      if mark == "history" { b.app.library.entries = [WindowScene.entry("Hello", "Notes", 1, Date())] }
      if mark == "setup" { b.app.defaults.set(true, forKey: Studio.setupDone) }
      if mark == "tour" { b.app.defaults.set(true, forKey: Studio.tourDone) }
      b.app.beginWhatsNew(returning: mark == "returning")
      #expect(b.seen == nil, "\(mark)")
      front(b)
      front(b)
      #expect(b.shown.map(\.versions) == [["1.10.0"]] && b.shown[0].news, "\(mark)")
      #expect(b.seen == "1.10.0")
    }
  }
  @Test func everythingSinceTheLastVersionIsShownOnce() throws {
    let b = try NewsBench()
    defer { b.end() }
    b.seen = "1.8.0"
    b.app.beginWhatsNew(returning: true)
    front(b)
    front(b)
    #expect(b.shown.map(\.versions) == [["1.10.0", "1.9.0"]] && b.seen == "1.10.0")
  }
  @Test func theSameOrAnOlderVersionShowsNothing() throws {
    for seen in ["1.10.0", "1.11.0"] {
      let b = try NewsBench()
      defer { b.end() }
      b.seen = seen
      front(b)
      #expect(b.shown.isEmpty && b.seen == seen)
    }
  }
  @Test func itWaitsWhileSomethingIsGoingOn() throws {
    let b = try NewsBench()
    defer { b.end() }
    b.seen = "1.9.0"
    let s = b.app
    let busy: [(String, () -> Void, () -> Void)] = [
      ("recording", { s.phase = .recording }, { s.phase = .idle }),
      ("paused", { s.phase = .paused }, { s.phase = .idle }),
      ("transcribing", { s.phase = .transcribing }, { s.phase = .idle }),
      ("pasting", { s.pasting = true }, { s.pasting = false }),
      ("filming", { s.snapState = .filming }, { s.snapState = .off }),
      ("setup", { s.setup = .permissions }, { s.setup = nil }),
      ("tour question", { s.tourAsking = true }, { s.tourAsking = false }),
      (
        "tour", { s.tour = Tour(s.tourFacts, at: s.uptime, from: nil) }, { s.tour = nil }
      ),
    ]
    for (name, start, stop) in busy {
      start()
      front(b)
      #expect(b.shown.isEmpty && b.seen == "1.9.0", "\(name)")
      stop()
    }
    front(b)
    #expect(b.shown.map(\.versions) == [["1.10.0"]])
  }
  @Test func itCanBeOpenedAgain() throws {
    let b = try NewsBench("1.9.0")
    defer { b.end() }
    b.seen = "1.8.0"
    b.app.showWhatsNew()
    b.app.showWhatsNew()
    front(b)
    #expect(b.shown.map(\.versions) == [["1.9.0", "1.8.0"], ["1.9.0", "1.8.0"]])
    #expect(!b.shown[0].news && b.seen == "1.9.0")
  }
  @Test func openingItShowsAllThatWasMissed() throws {
    let many = (1...9).reversed().map { "## 2.\($0).0\n\n- Number \($0).\n" }.joined(separator: "\n")
    let b = try NewsBench("2.9.0", changelog: many)
    defer { b.end() }
    b.seen = "2.2.0"
    b.app.showWhatsNew()
    b.app.showWhatsNew()
    #expect(b.shown.map(\.versions.count) == [7, WhatsNew.recent])
  }
  @Test func aMissingOrUnreadableChangelogShowsNothing() throws {
    for bad in [false, true] {
      let b = try NewsBench(changelog: nil)
      defer { b.end() }
      if bad {
        try Data([0xff, 0xfe, 0xfd]).write(
          to: b.app.resources.appendingPathComponent("CHANGELOG.md"))
      }
      b.seen = "1.8.0"
      front(b)
      b.app.showWhatsNew()
      #expect(b.shown.isEmpty && b.seen == "1.8.0")
    }
  }
  @Test func theMenuAndTheSettingsOfferIt() throws {
    let delegate = AppDelegate(studio: Studio(root: temporaryFolder()))
    let item = try #require(delegate.makeStatusMenu().item(withTitle: WhatsNew.menu))
    #expect(item.action == #selector(AppDelegate.whatsNew) && item.toolTip != nil)
    #expect(SettingPlace.all.contains { $0.title == "What's new" && $0.section == .general })
  }
  @Test func theWindowFitsWhatItSaysAndClosesWithEsc() {
    let s = Studio(root: temporaryFolder())
    s.appVersion = "1.10.0"
    let short = WhatsNewWindow(studio: s, releases: [WhatsNew.releases(sample)[1]], news: true)
    let long = WhatsNewWindow(studio: s, releases: WhatsNew.read(repository), news: true)
    defer {
      short.close()
      long.close()
    }
    #expect(short.frame.height < long.frame.height && long.frame.height <= 600)
    #expect(long.frame.width == WhatsNewView.width && !long.isReleasedWhenClosed)
  }

  /// Set OPENCAPTURE_VIEW_CAPTURES to a folder to save pictures. Nothing appears on screen.
  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func captures() async throws {
    let all = WhatsNew.read(repository), current = all[0].version
    let size = NSSize(width: WhatsNewView.width, height: 560)
    for (name, scheme) in [("dark", ColorScheme.dark), ("light", .light)] {
      try await WindowScene.save(
        WhatsNewView(releases: Array(all.prefix(3)), current: current, scheme: scheme),
        "whats-new-" + name, size)
    }
    // One version, in a window of the height the app gives it.
    let studio = Studio(root: temporaryFolder())
    studio.appVersion = all[1].version
    let window = WhatsNewWindow(studio: studio, releases: [all[1]], news: false)
    defer { window.close() }
    try await WindowScene.save(
      WhatsNewView(releases: [all[1]], current: all[1].version, news: false, scheme: .dark),
      "whats-new-one", window.frame.size)
  }
}
