import DictationCore
import SwiftUI

/// What the camera shelf and the menu bar list, and in what order.
enum SnapList {
  static let shelfLimit = 12, recentLimit = 30, wordLimit = 8
  /// Pinned first, then the newest.
  static func shelf(_ snaps: [Snap]) -> [Snap] {
    Array((snaps.filter(\.pinned) + snaps.filter { !$0.pinned }).prefix(shelfLimit))
  }
  /// Every pin, then the newest under the day they were made.
  static func groups(_ snaps: [Snap], now: Date = Date(), calendar: Calendar = .current)
    -> [(title: String, snaps: [Snap])]
  {
    var groups = [(title: String, snaps: [Snap])]()
    let pinned = snaps.filter(\.pinned)
    if !pinned.isEmpty { groups.append(("Pinned", pinned)) }
    for snap in snaps.filter({ !$0.pinned }).prefix(recentLimit) {
      let title = day(snap.made, now: now, calendar: calendar)
      if groups.last?.title == title {
        groups[groups.count - 1].snaps.append(snap)
      } else {
        groups.append((title, [snap]))
      }
    }
    return groups
  }
  static func words(_ entries: [Entry]) -> [Entry] { Array(entries.prefix(wordLimit)) }
  static func day(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
    if calendar.isDate(date, inSameDayAs: now) { return "Today" }
    if let before = calendar.date(byAdding: .day, value: -1, to: now),
      calendar.isDate(date, inSameDayAs: before)
    {
      return "Yesterday"
    }
    return date.formatted(.dateTime.month(.abbreviated).day())
  }
  /// The time for today's snaps, the day for older ones.
  static func caption(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
    calendar.isDate(date, inSameDayAs: now)
      ? date.formatted(date: .omitted, time: .shortened)
      : day(date, now: now, calendar: calendar)
  }
  static func heading(pinned: Int, snaps: Int) -> String {
    snaps == 0 ? "Snaps" : pinned == 0 ? "Newest first" : "\(pinned) pinned, then newest"
  }
  static func label(_ snap: Snap) -> String {
    (snap.kind == .video ? "Video, " : "Picture, ") + caption(snap.made)
      + (snap.pinned ? ", pinned" : "")
  }
}

enum TrayTab: String, CaseIterable { case snaps = "Snaps", words = "Words", prompts = "Prompts" }

/// What a click on the menu bar icon opens.
struct TrayView: View {
  @ObservedObject var s: Studio
  @ObservedObject var store: SnapStore
  let usage: UsageMonitor
  /// Closes the tray. `true` gives the keyboard back to the app that had it.
  let close: (Bool) -> Void
  /// Off only for pictures of the view, which cannot draw a scroll view.
  var scrolls = true
  /// The segment stays where it was left while the app runs.
  @MainActor static var last = TrayTab.snaps
  @ViewState private var tab: TrayTab
  @ViewState private var picked: String?
  @ViewState private var copied: UUID?
  @ViewState private var listHeight: CGFloat = 120

  init(
    s: Studio, usage: UsageMonitor, tab: TrayTab? = nil, picked: String? = nil,
    scrolls: Bool = true, close: @escaping (Bool) -> Void
  ) {
    (self.s, store, self.usage, self.scrolls, self.close) = (s, s.snaps, usage, scrolls, close)
    _tab = ViewState(initialValue: tab ?? Self.last)
    _picked = ViewState(initialValue: picked)
  }
  static let width: CGFloat = 340

  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      segments
      if scrolls {
        ScrollView {
          content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
        }.frame(height: min(listHeight, 270))
      } else {
        content
      }
      if tab == .snaps { snapExtras }
      Divider()
      footer
      UsageMeterView(monitor: usage).frame(maxWidth: .infinity)
    }
    .padding(11).frame(width: Self.width)
    .background(night).foregroundStyle(.white).environment(\.colorScheme, .dark)
  }
  private var segments: some View {
    HStack(spacing: 3) {
      ForEach(TrayTab.allCases, id: \.self) { item in
        Button(item.rawValue) {
          tab = item
          Self.last = item
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.white.opacity(tab == item ? 1 : 0.7))
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(.white.opacity(tab == item ? 0.16 : 0), in: RoundedRectangle(cornerRadius: 7))
        .help("Show your \(item.rawValue.lowercased())")
        .accessibilityAddTraits(tab == item ? .isSelected : [])
      }
    }.buttonStyle(.plain)
  }
  @ViewBuilder private var content: some View {
    VStack(alignment: .leading, spacing: 6) {
      switch tab {
      case .snaps: snaps
      case .words: words
      case .prompts: prompts
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  private func empty(_ text: String) -> some View {
    Text(text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
      .frame(maxWidth: .infinity, minHeight: 70)
  }

  // MARK: Snaps

  @ViewBuilder private var snaps: some View {
    if store.snaps.isEmpty {
      empty("Snaps you take appear here.")
    } else {
      ForEach(SnapList.groups(store.snaps), id: \.title) { group in
        Text(group.title).font(.system(size: 11.5)).foregroundStyle(.white.opacity(0.62))
          .accessibilityAddTraits(.isHeader)
        LazyVGrid(
          columns: Array(repeating: GridItem(.fixed(Self.cell.width), spacing: 9), count: 2),
          alignment: .leading, spacing: 9
        ) {
          ForEach(group.snaps) { cell($0) }
        }
      }
    }
  }
  private static let cell = CGSize(width: 154, height: 90)
  private func cell(_ snap: Snap) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      SnapThumb(snap: snap, size: Self.cell)
        .dragsSnap(snap)
        .help("Drag it into another app")
        .accessibilityElement()
        .accessibilityLabel(SnapList.label(snap))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { picked = snap.id }
        .overlay(alignment: .top) {
          // On the picture itself, so reaching for a button never lands on another snap.
          if picked == snap.id {
            SnapActions(s: s, snap: snap, compact: true).padding(3)
              .background(night.opacity(0.92), in: RoundedRectangle(cornerRadius: 10))
              .padding(.top, 4)
          }
        }
      Text(SnapList.caption(snap.made)).font(.system(size: 11)).lineLimit(1)
    }
    .frame(width: Self.cell.width)
    .contentShape(Rectangle())
    .onHover { inside in
      if inside { picked = snap.id } else if picked == snap.id { picked = nil }
    }
    .onTapGesture { picked = snap.id }
  }
  /// Undo after a toss. It stays below the list, so it never scrolls away.
  @ViewBuilder private var snapExtras: some View {
    if store.tossed != nil {
      HStack {
        Text(Studio.tossed).foregroundStyle(.white.opacity(0.75))
        Spacer()
        Button("Undo") { s.undoToss() }.buttonStyle(.plain).fontWeight(.bold)
          .foregroundStyle(jade).help("Bring the snap back")
          .accessibilityLabel("Undo moving the snap to the Trash")
      }.font(.system(size: 12))
    }
  }

  // MARK: Words

  @ViewBuilder private var words: some View {
    let entries = SnapList.words(s.library.entries)
    if entries.isEmpty {
      empty("What you say appears here.")
    } else {
      ForEach(entries) { entry in
        Button {
          if s.copy(entry.id) { copied = entry.id }
        } label: {
          HStack(spacing: 8) {
            Text(entry.text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
              .lineLimit(2).multilineTextAlignment(.leading)
              .frame(maxWidth: .infinity, alignment: .leading)
            if copied == entry.id { Text("Copied").fontWeight(.semibold).foregroundStyle(jade) }
          }.font(.system(size: 12)).padding(.vertical, 3).contentShape(Rectangle())
        }.buttonStyle(.plain).help("Copy these words")
          .accessibilityHint("Copies these words")
        Divider()
      }
      link("See History…", "Open every dictation") {
        close(false)
        s.onOpenStudio(.history)
      }
    }
  }

  // MARK: Prompts

  @ViewBuilder private var prompts: some View {
    let held = s.shelf.flatMap { $0.isEmpty ? nil : $0 }
    if held == nil && s.pastedShelf == nil {
      empty("Prompts you make appear here.")
    }
    if let held {
      prompt("Held", held) {
        link("Paste", "Paste it where you were typing") { leave { s.pasteShelf() } }
        link("Copy", "Copy it") { s.copyShelf() }
      }
      if s.pastedShelf != nil { Divider() }
    }
    if let last = s.pastedShelf {
      prompt(last.pasted ? "Last pasted" : "Before that", last) {
        link("Bring back", "Hold it again") {
          // Coming back to the other app would fold it again.
          leave { s.bringBack() }
        }
        link("Copy", "Copy it") {
          _ = s.clipboard.put(PromptText.withLinks(last.text, files: last.files))
        }
      }
    }
  }
  private func prompt<Actions: View>(
    _ title: String, _ shelf: Shelf, @ViewBuilder actions: () -> Actions
  ) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      HStack {
        Text(title).foregroundStyle(.white.opacity(0.62)).accessibilityAddTraits(.isHeader)
        Spacer()
        if !shelf.shots.isEmpty {
          Text(shelf.shots.count == 1 ? "1 picture" : "\(shelf.shots.count) pictures")
            .foregroundStyle(.white.opacity(0.62))
        }
      }.font(.system(size: 11.5))
      Text(shelf.words.isEmpty ? "No words" : shelf.words).font(.system(size: 12)).lineLimit(4)
      HStack(spacing: 14) { actions() }
    }
  }
  private func link(_ title: String, _ help: String, _ action: @escaping () -> Void) -> some View {
    Button(title, action: action).buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
      .foregroundStyle(jade).help(help)
  }

  // MARK: Commands

  /// Closes first, and gives the app in front a moment to have the keyboard again.
  private func leave(_ then: @escaping @MainActor () -> Void) {
    close(true)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { then() }
  }
  private var footer: some View {
    HStack(spacing: 14) {
      Button {
        leave { s.snap() }
      } label: {
        HStack(spacing: 5) {
          ModeIcon(mode: .snap, size: 13)
          Text("Snap")
        }.foregroundStyle(night).padding(.horizontal, 9).frame(height: 24)
          .background(jade, in: RoundedRectangle(cornerRadius: 7))
      }.help("Take a picture or video of the screen").accessibilityLabel("Snap")
      Spacer(minLength: 0)
      Button("Open OpenSpeech") {
        close(false)
        s.onOpenStudio(s.page)
      }.help("Open the OpenSpeech window")
      Button("Settings") {
        close(false)
        s.onOpenStudio(.settings)
      }.help("Open Settings")
      Menu {
        Button("Paste Back") { leave { s.act(.recall) } }
          .disabled(s.shelf == nil && s.library.entries.isEmpty)
        if s.remaining > 0 { Button("Undo Last Paste") { leave { s.undo() } } }
        Button("Show Snaps in Finder") {
          close(false)
          s.revealSnap(nil)
        }
        Divider()
        Button("Quit OpenSpeech") { NSApp.terminate(nil) }
      } label: {
        Image(systemName: "ellipsis.circle")
      }.menuStyle(.button).menuIndicator(.hidden).fixedSize()
        .help("More commands").accessibilityLabel("More commands")
    }.buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
      .foregroundStyle(.white.opacity(0.85))
  }
}
