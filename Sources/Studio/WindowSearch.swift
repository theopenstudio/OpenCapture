import AppKit
import DictationCore
import SwiftUI

/// Something the search in the title bar can open.
struct Finding: Identifiable {
  enum Target: Equatable { case page(Page), capture(String), setting(SettingsSection, String), feature(String) }
  let target: Target, icon: String
  /// Drawn in place of the symbol, for what is said and what is seen.
  var mode: CaptureMode?
  let title: String
  var detail = ""
  var id: String { "\(target)\(title)" }
}
struct FindingGroup: Identifiable {
  let name: String, findings: [Finding]
  var id: String { name }
}

@MainActor enum WindowSearch {
  static let most = 5
  /// Pages first when nothing is typed yet, then captures, settings and features that fit.
  static func find(_ query: String, in s: Studio) -> [FindingGroup] {
    let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
    let pages = Page.allCases.filter { $0 != .drafts || !s.drafts.drafts.isEmpty }
      .filter { page in words.allSatisfy { page.rawValue.localizedCaseInsensitiveContains($0) } }
      .map { Finding(target: .page($0), icon: $0.icon, title: $0.rawValue) }
    guard !words.isEmpty else { return [FindingGroup(name: "Go to", findings: pages)] }
    let captures = CaptureList.make(
      entries: s.library.entries, snaps: s.snaps.snaps, held: s.shelf, last: s.pastedShelf,
      kept: s.prompts.prompts, limit: .max
    ).lazy.filter { DriveList.fits($0, query, names: s.names.searchable($0) + s.filmWords.searchable($0)) }.prefix(most).map {
      Finding(
        target: .capture($0.id), icon: DriveList.icon($0), title: s.names.name($0),
        detail: SnapList.caption($0.made))
    }
    let settings = SettingPlace.find(words).prefix(most).map {
      Finding(
        target: .setting($0.section, $0.title), icon: $0.section.icon, mode: $0.section.mode, title: $0.title,
        detail: $0.section.rawValue)
    }
    let features = FeatureCatalog.find(query, keys: s.featureKeys).prefix(most).map {
      Finding(target: .feature($0.slug), icon: Page.features.icon, title: $0.title)
    }
    return [
      FindingGroup(name: "Go to", findings: pages), .init(name: "Captures", findings: Array(captures)),
      .init(name: "Settings", findings: Array(settings)),
      .init(name: "Features", findings: Array(features)),
    ].filter { !$0.findings.isEmpty }
  }
}
extension Studio {
  func open(_ target: Finding.Target) {
    switch target {
    case .page(let page): goTo(page)
    case .capture(let id):
      driveItem = id
      goTo(.drive)
    case .setting(let section, let title): goTo(.settings, section: section.rawValue, setting: title)
    case .feature(let slug): explain(slug)
    }
  }
}

/// The search in the title bar. It is a button until it is used, so it never takes the keyboard
/// by itself when the window opens.
struct SearchBar: View {
  static let width: CGFloat = 380
  @Binding var open: Bool
  var body: some View {
    Button {
      open = true
    } label: {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(dim)
        Text("Search captures, settings and features").font(.words).foregroundStyle(muted)
          .lineLimit(1)
        Spacer(minLength: 4)
        Keycap("⌘K")
      }.padding(.leading, 10).padding(.trailing, 8).frame(maxWidth: Self.width).frame(height: 30)
        .onCard(8).contentShape(Rectangle())
    }.buttonStyle(.plain).keyboardShortcut("k", modifiers: .command)
      .accessibilityLabel("Search captures, settings and features")
  }
}
struct SearchPanel: View {
  @ObservedObject var s: Studio
  @Binding var open: Bool
  @ViewState var query = ""
  @ViewState private var chosen = 0
  /// Looking through everything is only needed for new words, or when something was captured.
  @ViewState private var found = Memo<String, [FindingGroup]>()
  @FocusState private var focused: Bool
  var body: some View {
    let groups = found("\(s.libraryVersion) \(s.names.version) \(s.snaps.snaps.count) \(query)") {
      WindowSearch.find(query, in: s)
    }
    let all = groups.flatMap(\.findings)
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 9) {
        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(dim)
        TextField("Search captures, settings and features", text: $query).textFieldStyle(.plain)
          .font(.system(size: 14)).focused($focused)
          .onSubmit { pick(all) }
          .onKeyPress(.downArrow) { move(1, all.count) }
          .onKeyPress(.upArrow) { move(-1, all.count) }
          .onExitCommand { open = false }
          .accessibilityLabel("Search")
      }.padding(.horizontal, 14).frame(height: 44)
      Hairline()
      ScrollViewReader { reader in
        ScrollView {
          VStack(alignment: .leading, spacing: 2) {
            if all.isEmpty {
              Text("Nothing fits “\(query)”. Try other words.").foregroundStyle(muted)
                .padding(.horizontal, 10).padding(.vertical, 14)
            }
            ForEach(groups) { group in
              Text(group.name).font(.small).foregroundStyle(dim).padding(.horizontal, 10)
                .padding(.top, 9).padding(.bottom, 2)
              ForEach(group.findings) { finding in
                row(finding, on: all.indices.contains(chosen) && all[chosen].id == finding.id)
                  .id(finding.id)
              }
            }
          }.padding(6).padding(.bottom, 4).frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxHeight: 380).fixedSize(horizontal: false, vertical: true)
          .onChange(of: chosen) { if all.indices.contains(chosen) { reader.scrollTo(all[chosen].id) } }
      }
    }.frame(width: 520).background(cardFill, in: RoundedRectangle(cornerRadius: 13))
      .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(strongRule).allowsHitTesting(false))
      .shadow(color: .black.opacity(0.35), radius: 26, y: 12)
      .onChange(of: query) { chosen = 0 }
      .onAppear { DispatchQueue.main.async { focused = true } }
  }
  private func row(_ finding: Finding, on: Bool) -> some View {
    Button {
      go(finding)
    } label: {
      HStack(spacing: 10) {
        Group {
          if let mode = finding.mode {
            ModeIcon(mode: mode, size: 17, square: true)
          } else {
            Image(systemName: finding.icon).font(.system(size: 13))
          }
        }.foregroundStyle(muted).frame(width: 18)
        Text(finding.title).lineLimit(1)
        Spacer(minLength: 8)
        Text(finding.detail).font(.small).foregroundStyle(muted).lineLimit(1)
      }.font(.words).padding(.horizontal, 10).frame(height: 32)
        .background(on ? raised : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
  }
  private func move(_ step: Int, _ count: Int) -> KeyPress.Result {
    guard count > 0 else { return .ignored }
    chosen = (chosen + step + count) % count
    return .handled
  }
  private func pick(_ all: [Finding]) {
    if all.indices.contains(chosen) { go(all[chosen]) }
  }
  private func go(_ finding: Finding) {
    open = false
    s.open(finding.target)
  }
}
