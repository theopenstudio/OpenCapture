import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

@MainActor struct SettingsTests {
  /// The titles of the settings that are really on a page.
  private func titles(_ s: Studio, _ section: SettingsSection) async throws -> [String] {
    final class Box { var titles = [String]() }
    let box = Box()
    let host = NSHostingView(
      rootView: Options(s: s, section: section.rawValue)
        .onPreferenceChange(SettingTitles.self) { titles in MainActor.assumeIsolated { box.titles = titles } })
    host.frame = NSRect(x: 0, y: 0, width: 730, height: 1400)
    host.layoutSubtreeIfNeeded()
    for _ in 0..<50 where box.titles.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
    return box.titles
  }
  @Test func searchKnowsEverySettingByTheTitleOnThePage() async throws {
    let b = SnapBench()
    defer { b.end() }
    for section in SettingsSection.allCases {
      let shown = try await titles(b.s, section)
      let known = SettingPlace.all.filter { $0.section == section }.map(\.title)
      #expect(!known.isEmpty)
      #expect(shown.sorted() == known.sorted(), "\(section.rawValue)")
    }
    #expect(Set(SettingPlace.all.map(\.id)).count == SettingPlace.all.count)
  }
  @Test func everyPartIsListedOnceAndTheCatalogOnlyNamesParts() throws {
    let all = SettingsSection.allCases
    #expect(SettingsSection.groups.flatMap(\.sections) == all)
    #expect(Options(s: Studio(root: temporaryFolder())).sections == all.map(\.rawValue))
    for part in all {
      #expect(NSImage(systemSymbolName: part.icon, accessibilityDescription: nil) != nil, "\(part.icon)")
    }
    // "Settings → Words" in a text has to be a part too.
    let named = try Regex(#"\*\*Settings → ([^*]+)\*\*"#)
    for f in FeatureCatalog.all {
      if let section = f.section { #expect(SettingsSection(rawValue: section) != nil, "\(f.slug): \(section)") }
      for match in ([f.summary] + f.highlights).joined(separator: "\n").matches(of: named) {
        let name = String(match.output[1].substring ?? "")
        #expect(SettingsSection(rawValue: name) != nil, "\(f.slug): \(name)")
      }
    }
  }
  @Test func searchFindsASettingByOtherWords() {
    func first(_ text: String) -> SettingPlace? { SettingPlace.find(text.split(separator: " ").map(String.init)).first }
    #expect(first("dark mode")?.title == "Appearance")
    #expect(first("webcam")?.section == .snap)
    #expect(first("undo")?.section == .general)
    #expect(first("choose mic")?.title == "Microphone to use")
    #expect(first("nothing like this") == nil)
  }
  /// Search and "Take me there" also work while Settings is already open.
  @Test func anotherPartOpensWhileSettingsIsOpen() async throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    s.goTo(.settings, section: "Storage")
    let host = NSHostingView(rootView: Options(s: s))
    host.frame = NSRect(x: 0, y: 0, width: 730, height: 500)
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.close() }
    func taken() async throws -> Bool {
      for _ in 0..<100 where s.openSection != nil { try await Task.sleep(nanoseconds: 20_000_000) }
      return s.openSection == nil
    }
    #expect(try await taken())
    s.goTo(.settings, section: "Magic Capture")
    #expect(try await taken())
  }
  @Test func theLookIsSavedAndOldSettingsStayDark() throws {
    let b = SnapBench()
    defer { b.end() }
    #expect(b.s.library.preferences.appearance == nil)
    b.s.library.preferences.appearance = .light
    let data = try JSONEncoder().encode(b.s.library.preferences)
    #expect(try JSONDecoder().decode(Preferences.self, from: data).appearance == .light)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] != nil))
  func pictures() async throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    try WindowScene.fill(s)
    s.screen = false
    let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    s.models = try Files.catalog(repository.appendingPathComponent("Resources"))
    s.library.preferences.model = s.models[0].id
    s.library.terms = [Term("open capture", "OpenCapture", "Name"), Term("my site", "https://example.com/a/long/address", "Expansion")]
    s.library.feedback = [FeedbackNote(category: "Idea", text: "Let me sort the Drive by size.", version: "1.0")]
    s.page = .settings
    for part in SettingsSection.allCases {
      s.openSection = part.rawValue
      let name = "settings-" + part.rawValue.lowercased().replacingOccurrences(of: " ", with: "-")
      try await WindowScene.save(StudioView(s: s), name + "-wide")
      s.openSection = part.rawValue
      try await WindowScene.save(StudioView(s: s), name + "-small", NSSize(width: 790, height: 545))
    }
    try await WindowScene.save(
      Options(s: s, search: "keys").background(paper).environment(\.colorScheme, .dark), "settings-search",
      NSSize(width: 730, height: 500))
    try await WindowScene.save(
      Options(s: s, section: "Screen Snap", search: "saved in", wanted: "Videos are saved in").background(paper)
        .environment(\.colorScheme, .dark), "settings-found", NSSize(width: 730, height: 500), wait: 1)
    s.library.preferences.appearance = .light
    try await WindowScene.save(StudioView(s: s), "settings-light")
    s.library.preferences.appearance = nil
    for page in [Page.dictionary, .feedback] {
      s.page = page
      try await WindowScene.save(StudioView(s: s), "rows-" + page.rawValue.lowercased())
      try await WindowScene.save(
        StudioView(s: s), "rows-" + page.rawValue.lowercased() + "-small", NSSize(width: 790, height: 545))
    }
  }
}
