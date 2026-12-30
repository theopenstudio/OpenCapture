import AppKit
import Combine
import SwiftUI

/// One version of CHANGELOG.md, with the lines that are for the people who use the app.
struct Release: Equatable, Identifiable {
  let version: String
  var lines: [String]
  var id: String { version }
}

/// What changed, read from the CHANGELOG.md that is bundled with the app.
enum WhatsNew {
  static let title = "New since you were last here", menu = "What's New…"
  /// The newest version this person has been told about.
  static let seenKey = "whatsNewSeen"
  /// Ends a line of CHANGELOG.md that is only for developers. GitHub does not show it.
  static let developers = "<!-- developers -->"
  /// How many versions it shows when somebody opens it.
  static let recent = 5

  static func isNewer(_ version: String, than other: String) -> Bool {
    UpdateFolder.isNewer(version, than: other)
  }
  /// Newest first. A version with nothing for the people who use the app is left out.
  static func releases(_ changelog: String) -> [Release] {
    var all = [Release](), here: Release?, line: String?
    func endLine() {
      if let line, !line.contains(developers) { here?.lines.append(line) }
      line = nil
    }
    func endRelease() {
      endLine()
      if let here, !here.lines.isEmpty { all.append(here) }
      here = nil
    }
    for raw in changelog.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let text = raw.trimmingCharacters(in: .whitespaces)
      if raw.hasPrefix("## ") {
        endRelease()
        let version = String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        if version.range(of: #"^\d+(\.\d+)+$"#, options: .regularExpression) != nil {
          here = Release(version: version, lines: [])
        }
      } else if raw.hasPrefix("- ") {
        endLine()
        line = String(text.dropFirst(2))
      } else if raw.hasPrefix(" "), !text.isEmpty, line != nil {
        line! += " " + text
      } else {
        endLine()
      }
    }
    endRelease()
    return all.sorted { isNewer($0.version, than: $1.version) }
  }
  /// Nothing when the file is missing or cannot be read.
  static func read(_ resources: URL) -> [Release] {
    let file = resources.appendingPathComponent("CHANGELOG.md")
    return (try? String(contentsOf: file, encoding: .utf8)).map(releases) ?? []
  }
  /// What came after `seen`, up to this version. Someone who was never told gets this version only.
  static func unseen(_ all: [Release], current: String, seen: String?) -> [Release] {
    all.filter { release in
      guard let seen else { return release.version == current }
      return isNewer(release.version, than: seen) && !isNewer(release.version, than: current)
    }
  }
}

extension Studio {
  /// At launch, before anything else is saved. Someone new is told nothing: this version is where
  /// they start.
  func beginWhatsNew(returning: Bool) {
    guard !appVersion.isEmpty, defaults.string(forKey: WhatsNew.seenKey) == nil else { return }
    let used =
      returning || !library.entries.isEmpty || defaults.bool(forKey: Self.setupDone)
      || defaults.bool(forKey: Self.tourDone)
    if !used { defaults.set(appVersion, forKey: WhatsNew.seenKey) }
  }
  /// Not over a recording, words on their way, the setup or the tour.
  var mayShowWhatsNew: Bool {
    mayStartTour && !delivering && jobsOn == nil && setup == nil && !touring
  }
  /// The app has come to the front. Shows what is new, once. Otherwise it waits for the next time.
  func showNewsIfDue() {
    guard !appVersion.isEmpty, mayShowWhatsNew else { return }
    let seen = defaults.string(forKey: WhatsNew.seenKey)
    if let seen, !WhatsNew.isNewer(appVersion, than: seen) { return }
    let all = WhatsNew.read(resources)
    guard !all.isEmpty else { return }
    let news = WhatsNew.unseen(all, current: appVersion, seen: seen)
    defaults.set(appVersion, forKey: WhatsNew.seenKey)
    if !news.isEmpty { onWhatsNew(news, true) }
  }
  /// Somebody asked for it: this version and the ones before, and all that was not seen yet.
  func showWhatsNew() {
    let all = WhatsNew.read(resources).filter { !WhatsNew.isNewer($0.version, than: appVersion) }
    guard !all.isEmpty else { return }
    let seen = defaults.string(forKey: WhatsNew.seenKey)
    let unseen = seen.map { WhatsNew.unseen(all, current: appVersion, seen: $0).count } ?? 0
    // Before the window: opening it brings the app forward, which must not show it again.
    if seen.map({ WhatsNew.isNewer(appVersion, than: $0) }) ?? true {
      defaults.set(appVersion, forKey: WhatsNew.seenKey)
    }
    onWhatsNew(Array(all.prefix(max(WhatsNew.recent, unseen))), false)
  }
}

/// The versions, newest first.
struct WhatsNewList: View {
  let releases: [Release], current: String
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      ForEach(releases) { release in
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 8) {
            Text(release.version).font(.heading).monospacedDigit()
              .accessibilityAddTraits(.isHeader)
            if release.version == current { Keycap("This version") }
          }
          Card(padding: 14) {
            VStack(alignment: .leading, spacing: 9) {
              ForEach(Array(release.lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                  Circle().fill(dim).frame(width: 4, height: 4).offset(y: -3)
                    .accessibilityHidden(true)
                  words(line)
                }
              }
            }
          }
        }
      }
    }.padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 18)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
  private func words(_ text: String) -> some View {
    Text((try? AttributedString(markdown: text)) ?? AttributedString(text))
      .foregroundStyle(ink.opacity(0.9)).lineSpacing(3).textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct WhatsNewView: View {
  static let width: CGFloat = 480
  /// The title and the button, around the list.
  static let frameHeight: CGFloat = 118
  let releases: [Release], current: String
  /// It came by itself, rather than because somebody asked.
  var news = true
  var scheme: ColorScheme?
  var close: () -> Void = {}
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(news ? WhatsNew.title : "What's new").font(.system(size: 18, weight: .semibold))
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, 20).padding(.top, 34).padding(.bottom, 12)
      ScrollView { WhatsNewList(releases: releases, current: current) }
      Hairline()
      HStack {
        Spacer()
        Button("Done", action: close).buttonStyle(.main).keyboardShortcut(.defaultAction)
      }.padding(.horizontal, 20).padding(.vertical, 11)
    }.frame(maxWidth: .infinity, maxHeight: .infinity).foregroundStyle(ink).font(.words)
      .background(paper).preferredColorScheme(scheme).ignoresSafeArea()
  }
}

/// A small window of its own. It is only ever opened while OpenCapture is in front, or because
/// somebody asked, so it takes the keyboard from no other app by itself.
@MainActor final class WhatsNewWindow: NSWindow {
  private var look: AnyCancellable?
  init(studio: Studio, releases: [Release], news: Bool) {
    let list = NSHostingView(
      rootView: WhatsNewList(releases: releases, current: studio.appVersion).font(.words)
        // A scroll bar that is always there takes this much from the list.
        .frame(
          width: WhatsNewView.width - (NSScroller.preferredScrollerStyle == .legacy ? 17 : 0)))
    // As tall as what it says, up to a height that still fits a small screen.
    let height = min(560, max(240, list.fittingSize.height + WhatsNewView.frameHeight))
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: WhatsNewView.width, height: height),
      styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
    title = "What's new"
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    titlebarSeparatorStyle = .none
    isReleasedWhenClosed = false
    let view = NSHostingView(
      rootView: WhatsNewView(
        releases: releases, current: studio.appVersion, news: news,
        scheme: (studio.library.preferences.appearance ?? .dark).scheme,
        close: { [weak self] in self?.close() }))
    view.sizingOptions = []
    contentView = view
    setContentSize(NSSize(width: WhatsNewView.width, height: height))
    look = studio.$library.map(\.preferences.appearance).removeDuplicates().sink { [weak self] in
      self?.appearance = ($0 ?? .dark).native
    }
  }
  /// Esc.
  override func cancelOperation(_ sender: Any?) { close() }
}
