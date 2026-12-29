import AVKit
import AppKit
import DictationCore
import SwiftUI

/// How the Drive names, finds and groups what was captured.
enum DriveList {
  static let filters: [CaptureFilter] = [.words, .prompts, .pictures, .videos, .pinned]
  static func name(_ filter: CaptureFilter?) -> String {
    guard let filter else { return "Everything" }
    return filter == .prompts ? "Magic Captures" : filter.rawValue
  }
  static func kind(_ item: Capture) -> String {
    switch item {
    case .words: return "Words"
    case .prompt: return "Magic Capture"
    case .snap(let snap): return snap.kind == .video ? "Video" : "Picture"
    }
  }
  static func icon(_ item: Capture) -> String {
    switch item {
    case .words: return "waveform"
    case .prompt: return "wand.and.stars"
    case .snap(let snap): return snap.kind == .video ? "film" : "photo"
    }
  }
  private static let day: DateFormatter = {
    let format = DateFormatter()
    format.dateStyle = .full
    return format
  }()
  /// Every word has to be somewhere: in the name, what was said, the app, the file name, the kind or
  /// the day.
  static func fits(_ item: Capture, _ search: String, names: [String] = []) -> Bool {
    let wanted = search.split(whereSeparator: \.isWhitespace)
    guard !wanted.isEmpty else { return true }
    var places = [kind(item)] + names
    switch item {
    case .words(let entry): places += [entry.text, entry.application]
    case .prompt(let shelf, _): places.append(shelf.words)
    case .snap(let snap): places.append(snap.name)
    }
    let left = wanted.filter { word in !places.contains { $0.localizedCaseInsensitiveContains(word) } }
    guard !left.isEmpty else { return true }
    let date = day.string(from: item.made)
    return left.allSatisfy { date.localizedCaseInsensitiveContains($0) }
  }
  /// Under the name of a card: what it is and where it went.
  static func caption(_ item: Capture) -> String {
    let time = item.made.formatted(date: .omitted, time: .shortened)
    if case .words(let entry) = item, !entry.application.isEmpty { return "Words in \(entry.application), \(time)" }
    // Under the picture, where the count covers nothing.
    if case .prompt(let shelf, _) = item, shelf.shots.count > 1 {
      let name = shelf.shots.contains(where: \.isVideo) ? "captures" : "pictures"
      return "\(kind(item)), \(shelf.shots.count) \(name), \(time)"
    }
    return "\(kind(item)), \(time)"
  }
  /// The day and the time in a sentence, such as "today at 13:38".
  static func when(_ date: Date, now: Date = Date()) -> String {
    let short = SnapList.day(date, now: now), calendar = Calendar.current
    let day = short == "Today" || short == "Yesterday" ? short.lowercased() : short
    let same = calendar.component(.year, from: date) == calendar.component(.year, from: now)
    return day + (same || day != short ? "" : ", \(calendar.component(.year, from: date))")
      + " at " + date.formatted(date: .omitted, time: .shortened)
  }
  struct Day: Identifiable {
    let id: Date, items: [Capture]
    var title: String {
      let short = SnapList.day(id)
      let year = Calendar.current.component(.year, from: id)
      return year == Calendar.current.component(.year, from: Date()) ? short : "\(short), \(String(year))"
    }
  }
  /// `items` are newest first, and so are the days.
  static func days(_ items: [Capture]) -> [Day] {
    var days = [(Date, [Capture])]()
    for item in items {
      let start = Calendar.current.startOfDay(for: item.made)
      if days.last?.0 == start { days[days.count - 1].1.append(item) } else { days.append((start, [item])) }
    }
    return days.map { Day(id: $0.0, items: $0.1) }
  }
}

/// How much room each kind takes.
struct DriveUsage: Sendable {
  var words = 0, prompts = 0, pictures = 0, videos = 0
  static func measure(root: URL, prompts: URL, snaps: [Snap]) -> Self {
    let all = StorageUsage.measure(root: root, resources: root, prompts: prompts)
    func size(_ kind: Snap.Kind) -> Int {
      snaps.filter { $0.kind == kind }.reduce(0) {
        $0 + ((try? $1.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
      }
    }
    return Self(
      words: all.recordings + all.library, prompts: all.prompts, pictures: size(.picture),
      videos: size(.video))
  }
  var total: Int { words + prompts + pictures + videos }
  static func size(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
  }
  /// For the top of the page.
  var line: String { total == 0 ? "All on this Mac" : Self.size(total) + ", all on this Mac" }
  /// Only the kinds that take room, one on each line.
  var kinds: String {
    [("Words and their sound", words), ("Magic Captures", prompts), ("Pictures", pictures), ("Videos", videos)]
      .filter { $0.1 > 0 }.map { "\($0.0): \(Self.size($0.1))" }.joined(separator: "\n")
  }
}

/// Everything that was said, circled, snapped and filmed, in one place.
struct DrivePage: View {
  @ObservedObject var s: Studio
  @ObservedObject var snaps: SnapStore
  @ObservedObject var prompts: PromptStore
  @ObservedObject var names: CaptureNames
  @ObservedObject var filmWords: FilmWords
  /// Opens a dictation in History, where it can be corrected.
  let edit: (UUID) -> Void
  @ViewState private var search = ""
  @ViewState private var filter: CaptureFilter?
  @ViewState private var usage: DriveUsage?
  @ViewState private var removal: DataRemoval?
  @ViewState private var renaming: Capture?
  @ViewState private var newName = ""
  @ViewState private var wide = true
  init(s: Studio, edit: @escaping (UUID) -> Void) {
    (self.s, snaps, prompts, self.edit) = (s, s.snaps, s.prompts, edit)
    names = s.names
    filmWords = s.filmWords
  }
  var body: some View {
    let all = CaptureList.make(
      entries: s.library.entries, snaps: snaps.snaps, held: s.shelf, last: s.pastedShelf,
      kept: prompts.prompts, limit: .max)
    let list = all.filter { item in
      (filter.map(item.fits) ?? true)
        && (search.isEmpty || DriveList.fits(item, search, names: names.searchable(item) + filmWords.searchable(item)))
    }
    let hold = s.holding()
    Group {
      if let index = list.firstIndex(where: { $0.id == s.driveItem }) {
        DriveDetail(
          s: s, item: list[index], wide: wide, newer: index > 0 ? list[index - 1].id : nil,
          older: index + 1 < list.count ? list[index + 1].id : nil, edit: edit, remove: remove,
          rename: rename, names: names, held: hold.labels[list[index].id]
        ).id(list[index].id)
          .onGeometryChange(for: Bool.self) { $0.size.width >= 940 } action: { wide = $0 }
      } else {
        overview(all, list, hold)
      }
    }
    .dataRemovalAlert($removal, studio: s)
    .renameAlert($renaming, text: $newName, studio: s)
    .onAppear {
      snaps.reload()
      prompts.reload()
    }
    // Pictures are read for their names, newest first, while the list is already on show.
    .task(id: [snaps.snaps.map(\.id), prompts.prompts.map(\.id.uuidString)]) {
      names.read(
        CaptureList.make(
          entries: [], snaps: snaps.snaps, held: s.shelf, last: s.pastedShelf, kept: prompts.prompts,
          limit: .max))
    }
    .task(id: [s.dataRevision, s.library.entries.count, snaps.snaps.count, prompts.prompts.count]) {
      let root = s.root, place = s.shelfFolder.root, files = snaps.snaps
      let result = await Task.detached(priority: .utility) {
        DriveUsage.measure(root: root, prompts: place, snaps: files)
      }.value
      if !Task.isCancelled { usage = result }
    }
  }
  private func overview(_ all: [Capture], _ list: [Capture], _ hold: Holding) -> some View {
    let side: CGFloat = wide ? 34 : 24
    return ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        PageHead(s: s) {
          Text(usage?.line ?? "").foregroundStyle(muted).lineLimit(1).help(usage?.kinds ?? "")
          finder
        }
        if !hold.limits.isOff { HoldLine(hold: hold).padding(.top, -8) }
        if wide {
          HStack(spacing: 16) {
            chips(all).fixedSize().layoutPriority(1)
            Spacer(minLength: 0)
            field.frame(minWidth: 150, maxWidth: 260)
          }
        } else {
          field
          ScrollView(.horizontal) { chips(all) }.scrollIndicators(.never)
        }
        if list.isEmpty {
          Text(
            all.isEmpty
              ? "What you say, circle, snap and film is kept here, on this Mac."
              : "Nothing here fits. Try other words, or choose Everything."
          ).foregroundStyle(muted).frame(maxWidth: .infinity, minHeight: 220)
        }
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 205), spacing: 16)], alignment: .leading, spacing: 18
        ) {
          ForEach(DriveList.days(list)) { day in
            Section {
              ForEach(day.items) { item in
                DriveCard(
                  s: s, names: names, item: item, edit: edit, remove: remove, rename: rename,
                  held: hold.labels[item.id]
                ).id(item.id)
              }
            } header: {
              Text(day.title).font(.heading).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6).padding(.bottom, -6).accessibilityAddTraits(.isHeader)
            }
          }
        }
      }.padding(.horizontal, side).padding(.vertical, wide ? 30 : 24)
    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .onGeometryChange(for: Bool.self) { $0.size.width >= 940 } action: { wide = $0 }
  }
  private var field: some View { SearchField(prompt: "Search words, apps and days", text: $search) }
  /// Where each kind is, and how much room it takes.
  private var finder: some View {
    func title(_ name: String, _ bytes: Int?) -> String {
      guard let bytes, bytes > 0 else { return name }
      return "\(name), \(DriveUsage.size(bytes))"
    }
    return Menu {
      Button(title("Pictures and videos", usage.map { $0.pictures + $0.videos })) { s.revealSnap(nil) }
      Button(title("Magic Captures", usage?.prompts)) { NSWorkspace.shared.open(prompts.folder.root) }
        .disabled(prompts.prompts.isEmpty)
      Button(title("Words and their sound", usage?.words)) {
        NSWorkspace.shared.open(s.root.appendingPathComponent("Recordings"))
      }
    } label: {
      Label("Show in Finder", systemImage: "folder")
    }.menuStyle(.button).buttonStyle(.quiet).menuIndicator(.hidden).fixedSize()
  }
  private func chips(_ all: [Capture]) -> some View {
    HStack(spacing: 7) {
      chip(nil, all.count)
      ForEach(DriveList.filters, id: \.self) { kind in
        chip(kind, all.lazy.filter { $0.fits(kind) }.count)
      }
    }
  }
  private func chip(_ kind: CaptureFilter?, _ count: Int) -> some View {
    let on = filter == kind
    return Button {
      filter = kind
    } label: {
      HStack(spacing: 7) {
        Text(DriveList.name(kind)).fontWeight(on ? .semibold : .regular)
        Text("\(count)").monospacedDigit().foregroundStyle(on ? onPale.opacity(0.65) : dim)
      }.lineLimit(1).fixedSize().foregroundStyle(on ? onPale : muted)
        .padding(.horizontal, 13).frame(height: 29).background(on ? pale : .clear, in: Capsule(style: .circular))
        .overlay(Capsule(style: .circular).strokeBorder(on ? .clear : rule)).contentShape(Capsule())
    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
  }
  private func rename(_ item: Capture) {
    newName = names.givenName(item) ?? names.automaticName(item) ?? ""
    renaming = item
  }
  /// A snap goes to the Trash and can come back, so only what is deleted for good asks first.
  private func remove(_ item: Capture) {
    switch item {
    case .words(let entry): removal = .entry(entry.id)
    case .prompt(let shelf, _): removal = .prompt(shelf.id)
    case .snap(let snap): s.tossSnap(snap)
    }
  }
}

/// How many are held, and whether one goes soon.
private struct HoldLine: View {
  let hold: Holding
  var body: some View {
    HStack(spacing: 10) {
      Text(HoldWords.holding(hold.held, of: hold.limits.count)).monospacedDigit()
      if let limit = hold.limits.count {
        Capsule().fill(raised).frame(width: 96, height: 3).overlay(alignment: .leading) {
          Capsule().fill(dim).frame(width: 96 * min(1, CGFloat(hold.held) / CGFloat(limit)))
        }.accessibilityHidden(true)
      }
      if let next = hold.next { Text(next).foregroundStyle(amber) }
      Spacer(minLength: 0)
    }.font(.small).foregroundStyle(muted).lineLimit(1).help(HoldWords.change)
      .accessibilityElement(children: .combine)
  }
}

/// A picture or the first frame of a video, read off the main thread.
struct DriveImage: View {
  let url: URL, kind: Snap.Kind
  /// The whole picture in its own size, instead of a small one that fills its card.
  var large = false
  @ViewState private var image: NSImage?
  init(_ url: URL, _ kind: Snap.Kind, large: Bool = false) {
    (self.url, self.kind, self.large) = (url, kind, large)
    if !large { _image = ViewState(initialValue: SnapPictures.ready(snap)) }
  }
  private var snap: Snap { Snap(url: url, kind: kind, made: .distantPast) }
  /// Fills the card unless that would cut away more than a quarter. A tall or wide one is shown whole.
  static func fills(_ image: CGSize, _ card: CGSize) -> Bool {
    let across = image.width * card.height, down = image.height * card.width
    return min(across, down) >= max(across, down) * 0.75
  }
  var body: some View {
    if large {
      Group {
        if let image {
          Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(rule))
            .frame(maxWidth: image.size.width, maxHeight: image.size.height)
        } else {
          Color.clear.frame(height: 1)
        }
      }.onAppear { image = NSImage(contentsOf: url) }
    } else {
      raised.overlay {
        if let image {
          GeometryReader { card in
            Image(nsImage: image).resizable()
              .aspectRatio(contentMode: Self.fills(image.size, card.size) ? .fill : .fit)
              .frame(width: card.size.width, height: card.size.height)
          }
        } else {
          Image(systemName: kind == .video ? "film" : "photo").foregroundStyle(muted)
        }
      }.clipped().task(id: url) { image = await SnapPictures.load(snap) }
    }
  }
}

/// How long a video is. Read once, off the main thread.
@MainActor enum VideoLength {
  private static var known = [URL: Double]()
  static func ready(_ url: URL) -> Double? { known[url] }
  static func load(_ url: URL) async -> Double? {
    if let ready = known[url] { return ready }
    guard let time = try? await AVURLAsset(url: url).load(.duration), time.isNumeric, time.seconds > 0
    else { return nil }
    known[url] = time.seconds
    return time.seconds
  }
}
private struct LengthTag: View {
  let url: URL
  @ViewState private var seconds: Double?
  init(url: URL) {
    self.url = url
    _seconds = ViewState(initialValue: VideoLength.ready(url))
  }
  var body: some View {
    Group {
      if let seconds { DriveTag(text: timeText(seconds.rounded())) } else { DriveTag(icon: "play.fill") }
    }.task(id: url) { seconds = await VideoLength.load(url) }
  }
}
/// A small note on a preview, readable over any picture.
private struct DriveTag: View {
  var text = "", icon: String?
  var body: some View {
    HStack(spacing: 4) {
      if let icon { Image(systemName: icon).font(.system(size: 9)) }
      if !text.isEmpty { Text(text).monospacedDigit() }
    }.font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 8)
      .frame(height: 20).background(Color(white: 0.08).opacity(0.86), in: RoundedRectangle(cornerRadius: 6)).padding(9)
  }
}
private struct DriveTool: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.labelStyle(.iconOnly).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
      .frame(width: 28, height: 28)
      .background(Color(white: configuration.isPressed ? 0.24 : 0.1), in: RoundedRectangle(cornerRadius: 8))
      .contentShape(RoundedRectangle(cornerRadius: 8))
  }
}

/// One capture: its picture or its words, and its name beneath. A click opens it.
struct DriveCard: View {
  @ObservedObject var s: Studio
  @ObservedObject var names: CaptureNames
  let item: Capture
  let edit: (UUID) -> Void
  let remove: (Capture) -> Void
  let rename: (Capture) -> Void
  /// How long it still has. Nil says nothing.
  var held: String?
  @ViewState var hovering = false
  @ViewState private var copied = false
  var body: some View {
    let card = Button {
      s.driveItem = item.id
    } label: {
      VStack(alignment: .leading, spacing: 0) {
        front.frame(maxWidth: .infinity, minHeight: 140, maxHeight: 140, alignment: .topLeading)
          .background(cardFill).clipShape(RoundedRectangle(cornerRadius: 11))
          .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(hovering ? strongRule : rule))
        Text(names.name(item)).fontWeight(.medium).lineLimit(1).padding(.top, 9)
        HStack(spacing: 5) {
          Text(DriveList.caption(item)).lineLimit(1)
          if item.fits(.pinned) { Image(systemName: "pin.fill").font(.system(size: 9)) }
          if let held {
            Text("· " + held).foregroundStyle(held == "Goes today" ? amber : dim).lineLimit(1).fixedSize()
              .help(HoldWords.change)
          }
        }.font(.small).foregroundStyle(muted).padding(.top, 2)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain)
      .accessibilityLabel(
        "\(names.name(item)), \(DriveList.kind(item)), \(DriveActions.words(item)), \(SnapList.caption(item.made))"
          + (held.map { ", " + $0 } ?? ""))
      .overlay(alignment: .topTrailing) { if hovering || copied { tools } }
      .onHover { hovering = $0 }.contextMenu { more(copy: true) }
    if case .snap(let snap) = item { card.dragsSnap(snap) } else { card }
  }
  private var tools: some View {
    HStack(spacing: 5) {
      Button {
        copied = DriveActions.copy(item, s)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
      } label: {
        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
      }.help(copied ? "Copied" : "Copy")
      if let pinned = DriveActions.pinned(item, s) {
        Button {
          DriveActions.pin(item, !pinned, s)
        } label: {
          Label(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin")
        }.help(pinned ? "Unpin" : "Pin")
      }
      Menu {
        more(copy: false)
      } label: {
        Label("More", systemImage: "ellipsis")
      }.menuStyle(.button).menuIndicator(.hidden).fixedSize().help("More")
    }.buttonStyle(DriveTool()).padding(8)
  }
  /// The same for the right click and for the three dots.
  @ViewBuilder private func more(copy: Bool) -> some View {
    if copy { Button("Copy") { DriveActions.copy(item, s) } }
    Button("Rename…") { rename(item) }
    switch item {
    case .words(let entry):
      Button("Correct in History") { edit(entry.id) }
    case .prompt(let shelf, _):
      Button("Bring back") { s.bringBack(shelf) }.disabled(s.phase != .idle || s.pasting)
      if let folder = shelf.folder, !shelf.shots.isEmpty {
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
      }
      if copy, let pinned = DriveActions.pinned(item, s) {
        Button(pinned ? "Unpin" : "Pin") { DriveActions.pin(item, !pinned, s) }
      }
    case .snap(let snap):
      if copy { Button(snap.pinned ? "Unpin" : "Pin") { s.pinSnap(snap, !snap.pinned) } }
      if s.filmWords.text(snap.url) != nil { CopyFilmWords(s: s, snap: snap) }
      Button("Copy path") { s.copyPath(snap) }
      Button("Show in Finder") { s.revealSnap(snap) }
    }
    Divider()
    Button(item.isSnap ? "Move to Trash" : "Delete…", role: .destructive) { remove(item) }
      .disabled(!s.canChangeData)
  }
  @ViewBuilder private var front: some View {
    switch item {
    case .snap(let snap):
      DriveImage(snap.url, snap.kind).overlay(alignment: .bottomTrailing) {
        if snap.kind == .video { LengthTag(url: snap.url) }
      }
    case .words: text
    case .prompt(let shelf, _):
      if let shot = shelf.shots.first {
        DriveImage(shot.url, CaptureThumb.file(shot).kind)
      } else {
        text
      }
    }
  }
  /// Long words fade out at the bottom.
  private var text: some View {
    Text(DriveActions.words(item)).font(.system(size: 13.5)).lineSpacing(4).lineLimit(6)
      .multilineTextAlignment(.leading).foregroundStyle(ink.opacity(0.86))
      .padding(.horizontal, 15).padding(.top, 15)
      .frame(maxWidth: .infinity, minHeight: 140, maxHeight: 140, alignment: .topLeading).clipped()
      .mask(
        LinearGradient(
          stops: [.init(color: .black, location: 0.62), .init(color: .clear, location: 0.94)],
          startPoint: .top, endPoint: .bottom))
  }
}

@MainActor enum DriveActions {
  /// Nil when it cannot be pinned: words, and a prompt that is not saved in the Drive.
  static func pinned(_ item: Capture, _ s: Studio) -> Bool? {
    switch item {
    case .words: return nil
    case .snap(let snap): return snap.pinned
    case .prompt(let shelf, _): return s.prompts.prompts.first { $0.id == shelf.id }?.pinned
    }
  }
  static func pin(_ item: Capture, _ on: Bool, _ s: Studio) {
    switch item {
    case .words: break
    case .snap(let snap): s.pinSnap(snap, on)
    case .prompt(let shelf, _): s.pinPrompt(shelf.id, on)
    }
  }
  static func words(_ item: Capture) -> String {
    switch item {
    case .words(let entry): return entry.text
    case .prompt(let shelf, _): return shelf.words.isEmpty ? "No words" : shelf.words
    case .snap(let snap): return snap.name
    }
  }
  @discardableResult static func copy(_ item: Capture, _ s: Studio) -> Bool {
    switch item {
    case .words(let entry): return s.copy(entry.id)
    case .snap(let snap): return s.copySnap(snap)
    case .prompt(let shelf, let held): return held ? s.copyShelf() : s.copyPrompt(shelf)
    }
  }
}

/// One capture, large, with everything that can be done with it.
private struct DriveDetail: View {
  @ObservedObject var s: Studio
  let item: Capture, wide: Bool
  let newer: String?, older: String?
  let edit: (UUID) -> Void
  let remove: (Capture) -> Void
  let rename: (Capture) -> Void
  @ObservedObject var names: CaptureNames
  /// How long it still has. Nil says nothing.
  var held: String?
  @Environment(\.searching) private var searching
  @StateObject private var player = DraftPlayer()
  @ViewState private var copied = false
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 6) {
        Button {
          s.driveItem = nil
        } label: {
          Label("Drive", systemImage: "chevron.left")
        }.buttonStyle(.plainText).keyboardShortcut(searching ? nil : KeyboardShortcut(.escape, modifiers: [])).help("Back to everything (Esc)")
          .padding(.leading, -6)
        Spacer(minLength: 0)
        step("chevron.left", "Newer", newer, .leftArrow)
        step("chevron.right", "Older", older, .rightArrow)
      }
      HStack(alignment: .top, spacing: 16) {
        VStack(alignment: .leading, spacing: 4) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(names.name(item)).font(.system(size: 17, weight: .semibold)).lineLimit(2)
              .textSelection(.enabled)
            Button {
              rename(item)
            } label: {
              Image(systemName: "pencil").font(.system(size: 12)).frame(width: 22, height: 22)
                .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(muted).help("Rename…").accessibilityLabel("Rename…")
          }
          Text(when).foregroundStyle(muted).lineLimit(1).truncationMode(.middle)
            .help(held == nil ? "" : HoldWords.change)
        }.contentShape(Rectangle()).contextMenu { Button("Rename…") { rename(item) } }
        Spacer(minLength: 0)
        Button {
          copied = DriveActions.copy(item, s)
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
        } label: {
          Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
        }.buttonStyle(.main)
          .help(item.fits(.prompts) ? "Copy the words with a link to each picture" : "Copy it")
      }
      content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      actions
    }.padding(.horizontal, wide ? 34 : 24).padding(.top, wide ? 22 : 16).padding(.bottom, wide ? 26 : 20)
      .onDisappear { player.stop() }
      .onChange(of: s.phase) { player.stop() }
  }
  private var when: String {
    var what = DriveList.kind(item)
    if case .words(let entry) = item, !entry.application.isEmpty { what += " in " + entry.application }
    let line = what + ", " + DriveList.when(item.made) + (held.map { ", " + $0 } ?? "")
    if case .snap(let snap) = item { return line + ", " + snap.name }
    return line
  }
  private func step(_ icon: String, _ name: String, _ id: String?, _ key: KeyEquivalent) -> some View {
    Button {
      s.driveItem = id
    } label: {
      Image(systemName: icon)
    }.buttonStyle(.look(.quiet, small: true)).disabled(id == nil)
      .keyboardShortcut(searching ? nil : KeyboardShortcut(key, modifiers: []))
      .help(name).accessibilityLabel(name)
  }
  @ViewBuilder private var content: some View {
    switch item {
    case .snap(let snap):
      Group {
        if snap.kind == .video {
          VStack(alignment: .leading, spacing: 12) {
            DriveVideo(url: snap.url, stopped: s.phase != .idle)
              .clipShape(RoundedRectangle(cornerRadius: 11)).dragsSnap(snap)
            // Outside the drag, so its words can be selected.
            FilmSpoken(s: s, words: s.filmWords, snap: snap)
          }
        } else {
          DriveImage(snap.url, .picture, large: true).frame(maxWidth: .infinity, maxHeight: .infinity)
            .dragsSnap(snap)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
    case .words(let entry): spoken(entry.text, entry)
    case .prompt(let shelf, _):
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          words(shelf.words.isEmpty ? "No words" : shelf.words)
          sound(shelf.take.flatMap { id in s.library.entries.first { $0.id == id } })
          ForEach(shelf.shots) { shot in
            let kind = CaptureThumb.file(shot).kind
            VStack(alignment: .leading, spacing: 5) {
              Text(shot.label).font(.small).foregroundStyle(muted)
              if kind == .video {
                DriveVideo(url: shot.url, stopped: s.phase != .idle).frame(height: 300)
              } else {
                DriveImage(shot.url, .picture, large: true)
              }
            }.onDrag { NSItemProvider(contentsOf: shot.url) ?? NSItemProvider() }
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }
  private func words(_ text: String) -> some View {
    Text(text).font(.system(size: 17)).lineSpacing(7).textSelection(.enabled)
      .frame(maxWidth: 620, alignment: .leading)
  }
  private func spoken(_ text: String, _ entry: Entry) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        words(text)
        sound(entry)
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
  }
  /// What it sounded like, when the sound was kept.
  @ViewBuilder private func sound(_ entry: Entry?) -> some View {
    if let entry, let url = entry.audioFile.flatMap(s.recordingURL), Files.fm.fileExists(atPath: url.path) {
      SoundLine(s: s, player: player, entry: entry, url: url)
    }
  }
  private var actions: some View {
    HStack(spacing: 8) {
      switch item {
      case .words(let entry):
        Button("Correct in History") { edit(entry.id) }
      case .prompt(let shelf, _):
        Button("Bring back") { s.bringBack(shelf) }.disabled(s.phase != .idle || s.pasting)
          .help("Hold it above the Dock again, to edit it or paste it into an agent")
        if let pinned = DriveActions.pinned(item, s) {
          Button(pinned ? "Unpin" : "Pin") { DriveActions.pin(item, !pinned, s) }
        }
        if let folder = shelf.folder, !shelf.shots.isEmpty {
          Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
        }
      case .snap(let snap):
        Button("Copy path") { s.copyPath(snap) }.help("Copy where the file is, for a terminal or an agent")
        Button(snap.pinned ? "Unpin" : "Pin") { s.pinSnap(snap, !snap.pinned) }
        Button("Open") { NSWorkspace.shared.open(snap.url) }.help("Open it in its own app")
        Button("Show in Finder") { s.revealSnap(snap) }
      }
      Spacer()
      Button {
        remove(item)
      } label: {
        Label(item.isSnap ? "Move to Trash" : "Delete…", systemImage: "trash")
      }.buttonStyle(.plainText).disabled(!s.canChangeData)
    }.buttonStyle(.quiet)
  }
}

/// Plays the kept sound of a dictation, in the Drive and in History.
struct SoundLine: View {
  @ObservedObject var s: Studio
  @ObservedObject var player: DraftPlayer
  let entry: Entry, url: URL
  var body: some View {
    let on = player.playing == entry.id
    HStack(spacing: 10) {
      Button {
        player.toggle(entry.id, entry.seconds, url)
      } label: {
        Label(on ? "Stop" : "Play", systemImage: on ? "stop.fill" : "play.fill")
      }.buttonStyle(.look(.quiet, small: true)).disabled(s.phase != .idle).help("Hear what you said")
      GeometryReader { box in
        Capsule().fill(raised).overlay(alignment: .leading) {
          Capsule().fill(liveGreen).frame(width: box.size.width * (on ? player.fraction : 0))
        }
      }.frame(minWidth: 30, maxWidth: 220).frame(height: 3).accessibilityHidden(true)
      Text(timeText(entry.seconds)).monospacedDigit().foregroundStyle(muted)
    }
  }
}

/// A video with the usual controls. It stops when a recording starts, so it is not recorded too.
struct DriveVideo: NSViewRepresentable {
  let url: URL, stopped: Bool
  func makeNSView(context: Context) -> AVPlayerView {
    let view = AVPlayerView()
    view.controlsStyle = .inline
    view.player = AVPlayer(url: url)
    return view
  }
  func updateNSView(_ view: AVPlayerView, context: Context) { if stopped { view.player?.pause() } }
  static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
    view.player?.pause()
    view.player = nil
  }
}
