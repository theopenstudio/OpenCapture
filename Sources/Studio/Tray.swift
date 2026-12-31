import DictationCore
import SwiftUI

/// What the camera shelf and the menu bar list, and in what order.
enum SnapList {
  /// Pinned first, then the newest.
  static func shelf(_ snaps: [Snap]) -> [Snap] {
    snaps.filter(\.pinned) + snaps.filter { !$0.pinned }
  }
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

/// What a click on the menu bar icon opens: everything captured, the last one first.
struct TrayView: View {
  @ObservedObject var s: Studio
  @ObservedObject var store: SnapStore
  @ObservedObject var drafts: DraftStore
  @ObservedObject var prompts: PromptStore
  @ObservedObject var names: CaptureNames
  let usage: UsageMonitor
  /// Closes the tray. `true` gives the keyboard back to the app that had it.
  let close: (Bool) -> Void
  /// Off only for pictures of the view, which cannot draw a scroll view.
  var scrolls = true
  var addOns: AddOns?
  /// Always starts off, so the tray opens on the last capture.
  @ViewState private var filter: CaptureFilter?
  @ViewState private var selected: String?
  @ObservedObject private var filmWords: FilmWords
  @ViewState private var showsDrafts = false
  @ViewState private var copied: String?
  @ViewState private var listHeight: CGFloat = 160

  init(
    s: Studio, usage: UsageMonitor, filter: CaptureFilter? = nil, picked: String? = nil,
    showsDrafts: Bool = false, scrolls: Bool = true, addOns: AddOns? = nil,
    close: @escaping (Bool) -> Void
  ) {
    (self.s, store, self.usage, self.scrolls, self.close) = (s, s.snaps, usage, scrolls, close)
    self.addOns = addOns
    filmWords = s.filmWords
    drafts = s.drafts
    prompts = s.prompts
    names = s.names
    _showsDrafts = ViewState(initialValue: showsDrafts)
    _filter = ViewState(initialValue: filter)
    _selected = ViewState(initialValue: picked)
  }
  static let width: CGFloat = 340, inner: CGFloat = 318
  private static let tile = CGSize(width: 64, height: 42)

  var body: some View {
    let list = RecordingHistory.make(
      entries: s.library.entries, snaps: store.snaps, held: s.shelf, last: s.pastedShelf,
      kept: prompts.prompts, filter: filter)
    VStack(alignment: .leading, spacing: 8) {
      UpdateRow(s: s)
      if !drafts.drafts.isEmpty || showsDrafts { draftsRow }
      if !showsDrafts {
        filters
        order
        if filter == nil, let last = RecordingHistory.lastPrompt(list) {
          link("Copy last prompt", "Copy the newest prompt or dictation with any file links") {
            copy(last)
          }
        }
      }
      if scrolls {
        ScrollViewReader { proxy in
          ScrollView {
            content(list)
              .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
          }.frame(height: min(listHeight, 350))
            .onChange(of: selected) { _, id in
              if let id { proxy.scrollTo(id, anchor: .top) }
            }
        }
          // Another filter starts at its own newest capture.
          .id(showsDrafts ? "drafts" : filter?.rawValue ?? "")
      } else {
        content(list)
      }
      tossed
      if let addOns { AddOnRows(addOns: addOns, leave: leave) }
      Divider()
      footer
      UsageMeterView(monitor: usage).frame(maxWidth: .infinity)
        .tip("What OpenCapture and its model for clean words use now")
    }
    .padding(11).frame(width: Self.width)
    .background(nightCard).foregroundStyle(.white).environment(\.colorScheme, .dark)
    .task(id: list.map(\.id)) { names.read(list) }
  }

  // MARK: Drafts

  @ViewBuilder private func content(_ list: [Capture]) -> some View {
    if showsDrafts {
      DraftList(s: s, accent: paleFill, onAccent: paleInk, leave: leave).frame(width: Self.inner)
    } else {
      captures(list)
    }
  }
  /// Only there when something was cancelled or lost.
  private var draftsRow: some View {
    let count = drafts.drafts.count
    return Button {
      showsDrafts.toggle()
    } label: {
      HStack(spacing: 7) {
        Image(systemName: "tray.and.arrow.down").font(.system(size: 12, weight: .semibold))
          .foregroundStyle(waitAmber)
        Text(count == 1 ? "1 draft" : "\(count) drafts").fontWeight(.semibold)
        Text("cancelled or lost").foregroundStyle(.white.opacity(0.62))
        Spacer(minLength: 0)
        Text(showsDrafts ? "Back" : "See drafts").fontWeight(.semibold).foregroundStyle(paleFill)
      }.font(.system(size: 12)).padding(.horizontal, 9).frame(height: 30)
        .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }.buttonStyle(.plain)
      .tip(showsDrafts ? "Show what you captured" : "Play, save or delete them")
  }

  // MARK: Filter

  private var filters: some View {
    HStack(spacing: 4) {
      ForEach(CaptureFilter.allCases, id: \.self) { item in
        let on = filter == item
        Button {
          selected = nil
          filter = on ? nil : item
        } label: {
          Text(item.rawValue).font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white.opacity(on ? 1 : 0.75))
            .frame(maxWidth: .infinity).frame(height: 22)
            .background(.white.opacity(on ? 0.26 : 0.08), in: Capsule())
            .contentShape(Capsule())
        }
        .tip(on ? "Show everything again" : "Show only \(Self.name(item))")
        .accessibilityLabel("Only \(Self.name(item))")
        .accessibilityAddTraits(on ? .isSelected : [])
      }
    }.buttonStyle(.plain)
  }
  private static func name(_ filter: CaptureFilter) -> String {
    filter == .pinned ? "pinned captures" : filter.rawValue.lowercased()
  }
  private var order: some View {
    HStack {
      Text(filter.map { "Only \(Self.name($0)), newest first" } ?? "Newest first")
        .foregroundStyle(.white.opacity(0.62))
      Spacer()
      if let copied { Text(copied).foregroundStyle(paleFill) }
      if filter != nil {
        Button("Clear filter") { selected = nil; filter = nil }.buttonStyle(.plain).fontWeight(.semibold)
          .foregroundStyle(paleFill).tip("Show everything again")
      }
    }.font(.system(size: 11.5)).frame(height: 14)
  }

  // MARK: List

  @ViewBuilder private func captures(_ list: [Capture]) -> some View {
    LazyVStack(alignment: .leading, spacing: 4) {
      if let first = list.first {
        let current = list.first { $0.id == selected } ?? first
        ForEach(list) { item in
          VStack(alignment: .leading, spacing: 3) {
            row(item, expanded: item.id == current.id).id(item.id)
            if item.id == current.id { detail(item) }
          }
        }
        more
      } else {
        Text(filter.map { "No \(Self.name($0)) yet." } ?? "What you say and snap appears here.")
          .font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
          .frame(maxWidth: .infinity, minHeight: 70)
      }
    }.frame(width: Self.inner, alignment: .leading)
  }
  /// Where to find what is older or longer than this list.
  @ViewBuilder private var more: some View {
    HStack(spacing: 16) {
      link("Open the Drive…", "Everything you captured, large and with a search") {
        close(false)
        s.driveItem = nil
        s.onOpenStudio(.drive)
      }
      if filter != .words && filter != .prompts {
        link("Show Snaps in Finder", "Open the folder your snaps are in") {
          close(false)
          s.revealSnap(nil)
        }
      }
    }.padding(.vertical, 5).padding(.horizontal, 6)
  }
  private func detail(_ item: Capture) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      commands(item)
      switch item {
      case .snap(let snap):
        SnapThumb(snap: snap, size: CGSize(width: Self.inner - 16, height: 150), fit: true)
          .id(snap.id).dragsSnap(snap)
        if snap.kind == .video, let words = filmWords.text(snap.url), !words.isEmpty { passage(words) }
      case .words(let entry):
        passage(entry.text)
      case .prompt(let shelf, _):
        let parts = PromptText.parts(shelf.text, pictures: shelf.shots.map(\.number))
        ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
          switch part {
          case .text(let words):
            if !words.allSatisfy(\.isWhitespace) { passage(words) }
          case .picture(let number):
            if let shot = shelf.shots.first(where: { $0.number == number }) {
              attachment(shot, in: shelf)
            }
          }
        }
      }
    }
    .padding(8).frame(width: Self.inner, alignment: .leading)
    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
  }
  private func passage(_ words: String) -> some View {
    HistoryActions {
      Text(words).font(.system(size: 13)).lineSpacing(2).textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    } actions: {
      Button { copied = s.clipboard.put(words) ? "Copied" : "Could not copy" }
        label: { Image(systemName: "doc.on.doc") }
        .accessibilityLabel("Copy these words").tip("Copy these words")
    }
  }
  private func attachment(_ shot: Shot, in shelf: Shelf) -> some View {
    let snap = Snap(url: shot.url, kind: shot.isVideo ? .video : .picture, made: shelf.made)
    return HistoryActions {
      HStack {
        SnapThumb(snap: snap, size: CGSize(width: 112, height: 74), fit: true)
          .id(shot.url).dragsSnap(snap)
        Text(shot.label).font(.caption)
      }
    } actions: {
      SnapActions(s: s, snap: snap, compact: true, keeps: false) { result in
        if s.shelf?.id == shelf.id { s.shelf?.shared = true }
        copied = result
      }
    }
  }
  private func row(_ item: Capture, expanded: Bool) -> some View {
    HistoryActions {
      Button {
        copied = nil
        selected = item.id
      } label: {
        HStack(spacing: 8) {
          tile(item)
          VStack(alignment: .leading, spacing: 2) {
            Text(caption(item)).font(.system(size: 11)).monospacedDigit()
              .foregroundStyle(.white.opacity(0.78))
            Text(names.addedName(item) ?? text(item)).font(.system(size: 12)).lineLimit(2)
          }.frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
          Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.caption)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel(spoken(item))
        .accessibilityAddTraits(expanded ? .isSelected : [])
    } actions: {
      Button { copy(item) } label: { Image(systemName: "doc.on.doc") }
        .accessibilityLabel("Copy recording").tip("Copy recording")
    }
    .padding(.horizontal, 5).padding(.vertical, 4).frame(width: Self.inner)
    .background(.white.opacity(expanded ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 9))
  }
  @ViewBuilder private func tile(_ item: Capture) -> some View {
    switch item {
    case .snap(let snap): SnapThumb(snap: snap, size: Self.tile).id(snap.id)
    case .prompt(let shelf, _):
      if let shot = shelf.shots.first {
        Image(nsImage: shot.thumbnail).resizable().aspectRatio(contentMode: .fill)
          .frame(width: Self.tile.width, height: Self.tile.height)
          .clipShape(RoundedRectangle(cornerRadius: 7))
      } else {
        blank(.magic)
      }
    case .words: blank(.speech)
    }
  }
  private func blank(_ mode: CaptureMode) -> some View {
    ModeIcon(mode: mode, size: 18).foregroundStyle(.white.opacity(0.8))
      .frame(width: Self.tile.width, height: Self.tile.height)
      .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
  }

  // MARK: One capture

  private func text(_ item: Capture) -> String {
    switch item {
    case .words(let entry):
      return entry.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    case .prompt(let shelf, _): return shelf.words.isEmpty ? "No words" : shelf.words
    case .snap(let snap): return snap.kind == .video ? "Video" : "Picture"
    }
  }
  private func caption(_ item: Capture) -> String {
    item.made.formatted(date: .abbreviated, time: .standard)
  }
  private func spoken(_ item: Capture) -> String {
    let name = names.addedName(item).map { $0 + ", " } ?? ""
    if case .snap(let snap) = item { return name + SnapList.label(snap) + ", " + caption(item) }
    return "\(name)\(text(item)), \(caption(item))"
  }
  private func copy(_ item: Capture) {
    let done: Bool
    switch item {
    case .words(let entry): done = s.copy(entry.id)
    case .snap(let snap): done = s.copySnap(snap)
    case .prompt(let shelf, let held):
      done = held ? s.copyShelf() : s.copyPrompt(shelf)
    }
    copied = done ? "Copied" : "Could not copy"
  }
  @ViewBuilder private func commands(_ item: Capture) -> some View {
    switch item {
    case .snap(let snap):
      SnapActions(s: s, snap: snap, compact: true) { copied = $0 }
    case .words: link("Copy entire prompt", "Copy these words") { copy(item) }
    case .prompt(let shelf, let held):
      link(shelf.shots.isEmpty ? "Copy entire prompt" : "Copy entire prompt with photos",
           "Copy all words, numbered references and file links") { copy(item) }
      HStack(spacing: 12) {
        link("Paste", "Paste with pictures where supported") {
          leave {
            if held && s.shelf?.id != shelf.id { return }
            s.pasteShelf(history: held ? nil : shelf)
          }
        }.disabled(s.phase != .idle || s.pasting || s.tourShowing)
        if !held {
          link("Bring back", "Hold it again, to edit or paste it") {
            // Coming back to the other app would fold it again.
            leave { s.bringBack(shelf) }
          }
        }
        if prompts.prompts.contains(where: { $0.id == shelf.id }) {
          link(shelf.pinned ? "Unpin" : "Pin", shelf.pinned ? "Unpin" : "Pin it, so it stays") {
            s.pinPrompt(shelf.id, !shelf.pinned)
          }
        }
      }.fixedSize()
    }
  }
  /// Undo after a toss. It stays below the list, so it never scrolls away.
  @ViewBuilder private var tossed: some View {
    if store.tossed != nil {
      HStack {
        Text(Studio.tossed).foregroundStyle(.white.opacity(0.75))
        Spacer()
        Button("Undo") { s.undoToss() }.buttonStyle(.plain).fontWeight(.bold)
          .foregroundStyle(paleFill).tip("Bring the snap back")
          .accessibilityLabel("Undo moving the snap to the Trash")
      }.font(.system(size: 12))
    }
  }
  private func link(_ title: String, _ help: String, _ action: @escaping () -> Void) -> some View {
    Button(title, action: action).buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
      .foregroundStyle(paleFill).tip(help)
  }

  // MARK: Commands

  /// Closes first, and gives the app in front a moment to have the keyboard again.
  private func leave(_ then: @escaping @MainActor () -> Void) {
    close(true)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { then() }
  }
  private func start(_ mode: CaptureMode, _ keys: String?, _ action: @escaping @MainActor () -> Void)
    -> some View
  {
    Button {
      leave(action)
    } label: {
      HStack(spacing: 5) {
        ModeIcon(mode: mode, size: 13)
        Text(mode.rawValue).fixedSize()
      }.foregroundStyle(paleInk).padding(.horizontal, 8).frame(height: 26)
        .background(paleFill, in: RoundedRectangle(cornerRadius: 7))
    }.tip(Tip(mode.rawValue, keys: keys)).accessibilityLabel(mode.rawValue)
  }
  private var footer: some View {
    // Close enough together that both names fit beside the icons.
    HStack(spacing: 6) {
      HStack(spacing: 6) {
        start(.speech, s.keys.bindings[.toggle]?.label) { s.act(.toggle) }
        start(.snap, s.pressShortcuts[.record]?.label) { s.record() }
      }
      Spacer(minLength: 0)
      Button {
        leave { s.openNote() }
      } label: {
        Image(systemName: "lightbulb")
      }.tip("Leave an idea or a problem").accessibilityLabel("Feedback")
      Button("Open") {
        close(false)
        s.onOpenStudio(s.page)
      }.tip("Open the OpenCapture window").accessibilityLabel("Open OpenCapture")
      Button("Settings") {
        close(false)
        s.onOpenStudio(.settings)
      }.tip("Settings")
      Menu {
        Button("Take a Picture…") { leave { s.snap() } }
        Divider()
        Button("Paste Back") { leave { s.act(.recall) } }
          .disabled(s.shelf == nil && s.library.entries.isEmpty)
        if s.remaining > 0 { Button("Undo Last Paste") { leave { s.undo() } } }
        Button("Show Snaps in Finder") {
          close(false)
          s.revealSnap(nil)
        }
        Divider()
        Button("Quit OpenCapture") { NSApp.terminate(nil) }
      } label: {
        Image(systemName: "ellipsis.circle")
      }.menuStyle(.button).menuIndicator(.hidden).fixedSize()
        .tip("More commands").accessibilityLabel("More commands")
    }.buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
      .foregroundStyle(.white.opacity(0.85))
  }
}

/// Keep buttons in the focus chain with a quiet keyboard affordance at rest.
private struct HistoryActions<Content: View, Actions: View>: View {
  @ViewBuilder let content: () -> Content
  @ViewBuilder let actions: () -> Actions
  @ViewState private var hovering = false
  @FocusState private var focused: Bool

  var body: some View {
    HStack(spacing: 6) {
      content()
      Spacer(minLength: 0)
      actions().buttonStyle(.plain).foregroundStyle(paleFill)
        .opacity(hovering || focused ? 1 : 0.45)
    }
    .contentShape(Rectangle()).onHover { hovering = $0 }.focused($focused)
  }
}
