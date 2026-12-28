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
  /// Only the kinds that take room.
  var line: String {
    let parts = [
      ("Words and their sound", words), ("Magic Captures", prompts), ("Pictures", pictures), ("Videos", videos),
    ].filter { $0.1 > 0 }.map {
      "\($0.0) \(ByteCountFormatter.string(fromByteCount: Int64($0.1), countStyle: .file))"
    }
    return parts.isEmpty ? "Kept on this Mac" : "On this Mac: " + parts.joined(separator: " · ")
  }
}

/// Everything that was said, circled, snapped and filmed, in one place.
struct DrivePage: View {
  @ObservedObject var s: Studio
  @ObservedObject var snaps: SnapStore
  @ObservedObject var prompts: PromptStore
  @ObservedObject var names: CaptureNames
  /// Opens a dictation in History, where it can be corrected.
  let edit: (UUID) -> Void
  @ViewState private var search = ""
  @ViewState private var filter: CaptureFilter?
  @ViewState private var usage: DriveUsage?
  @ViewState private var removal: DataRemoval?
  @ViewState private var renaming: Capture?
  @ViewState private var newName = ""
  init(s: Studio, edit: @escaping (UUID) -> Void) {
    (self.s, snaps, prompts, self.edit) = (s, s.snaps, s.prompts, edit)
    names = s.names
  }
  var body: some View {
    let all = CaptureList.make(
      entries: s.library.entries, snaps: snaps.snaps, held: s.shelf, last: s.pastedShelf,
      kept: prompts.prompts, limit: .max)
    let list = all.filter { item in
      (filter.map(item.fits) ?? true)
        && (search.isEmpty || DriveList.fits(item, search, names: names.searchable(item)))
    }
    Group {
      if let index = list.firstIndex(where: { $0.id == s.driveItem }) {
        DriveDetail(
          s: s, item: list[index], newer: index > 0 ? list[index - 1].id : nil,
          older: index + 1 < list.count ? list[index + 1].id : nil, edit: edit, remove: remove,
          rename: rename, names: names
        ).id(list[index].id)
      } else {
        overview(all, list)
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
  private func overview(_ all: [Capture], _ list: [Capture]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      TextField("Search names, words, apps, kinds and days", text: $search).textFieldStyle(.roundedBorder)
      HStack(spacing: 6) {
        chip(nil, all.count)
        ForEach(DriveList.filters, id: \.self) { kind in
          chip(kind, all.lazy.filter { $0.fits(kind) }.count)
        }
      }
      ScrollView {
        if list.isEmpty {
          Text(
            all.isEmpty
              ? "What you say, circle, snap and film is kept here, on this Mac."
              : "Nothing here fits. Try other words, or choose Everything."
          ).foregroundStyle(muted).frame(maxWidth: .infinity, minHeight: 160)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 12)], alignment: .leading, spacing: 12) {
          ForEach(DriveList.days(list)) { day in
            Section {
              ForEach(day.items) { item in
                DriveCard(s: s, names: names, item: item, remove: remove, rename: rename).id(item.id)
              }
            } header: {
              Text(day.title).font(.system(size: 15, design: .serif))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            }
          }
        }.padding(.bottom, 8)
      }
      HStack {
        Text(usage?.line ?? "Measuring…").font(.caption).foregroundStyle(muted).lineLimit(2)
        Spacer()
        Menu("Show in Finder") {
          Button("Pictures and videos") { s.revealSnap(nil) }
          Button("Magic Captures") { NSWorkspace.shared.open(prompts.folder.root) }
            .disabled(prompts.prompts.isEmpty)
          Button("Sound of your words") {
            NSWorkspace.shared.open(s.root.appendingPathComponent("Recordings"))
          }
        }.fixedSize()
      }
    }.padding(24)
  }
  private func chip(_ kind: CaptureFilter?, _ count: Int) -> some View {
    let on = filter == kind
    return Button {
      filter = kind
    } label: {
      HStack(spacing: 5) {
        Text(DriveList.name(kind)).fontWeight(.medium)
        Text("\(count)").monospacedDigit().opacity(0.7)
      }.font(.system(size: 12)).lineLimit(1).fixedSize()
        .foregroundStyle(on ? .white : ink).padding(.horizontal, 9).frame(height: 25)
        .background(on ? fern : .white.opacity(0.6), in: Capsule())
        .overlay(Capsule().stroke(rule)).contentShape(Capsule())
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

/// A picture or the first frame of a video, read off the main thread.
private struct DriveImage: View {
  let url: URL, kind: Snap.Kind
  /// The whole picture in its own size, instead of a small one that fills its card.
  var large = false
  @ViewState private var image: NSImage?
  init(_ url: URL, _ kind: Snap.Kind, large: Bool = false) {
    (self.url, self.kind, self.large) = (url, kind, large)
    if !large { _image = ViewState(initialValue: SnapPictures.ready(snap)) }
  }
  private var snap: Snap { Snap(url: url, kind: kind, made: .distantPast) }
  var body: some View {
    if large {
      Group {
        if let image {
          Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            .frame(maxWidth: image.size.width, maxHeight: image.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(rule))
        } else {
          Color.clear.frame(height: 1)
        }
      }.onAppear { image = NSImage(contentsOf: url) }
    } else {
      ink.opacity(0.07).overlay {
        if let image {
          Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
          Image(systemName: kind == .video ? "film" : "photo").foregroundStyle(muted)
        }
      }.clipped().task(id: url) { image = await SnapPictures.load(snap) }
    }
  }
}

private struct DriveCard: View {
  @ObservedObject var s: Studio
  @ObservedObject var names: CaptureNames
  let item: Capture
  let remove: (Capture) -> Void
  let rename: (Capture) -> Void
  @ViewState private var hovering = false
  var body: some View {
    let card = Button {
      s.driveItem = item.id
    } label: {
      VStack(alignment: .leading, spacing: 0) {
        front.frame(maxWidth: .infinity, minHeight: 104, maxHeight: 104, alignment: .topLeading)
          .clipped()
        Text(names.name(item)).font(.system(size: 12, weight: .semibold)).lineLimit(2, reservesSpace: true)
          .multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 9)
          .padding(.top, 7).background(.white.opacity(0.7))
        HStack(spacing: 5) {
          Image(systemName: DriveList.icon(item)).foregroundStyle(fern).frame(width: 15)
          // The full name does not fit next to the time.
          Text(item.fits(.prompts) ? "Magic" : DriveList.kind(item)).fontWeight(.medium)
          Spacer(minLength: 2)
          if item.fits(.pinned) { Image(systemName: "pin.fill").foregroundStyle(fern) }
          Text(item.made.formatted(date: .omitted, time: .shortened)).foregroundStyle(muted)
        }.font(.system(size: 11)).lineLimit(1).padding(.horizontal, 9).frame(height: 24)
          .background(.white.opacity(0.7))
      }.background(.white.opacity(0.5)).clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
          RoundedRectangle(cornerRadius: 10)
            .stroke(hovering ? fern : rule, lineWidth: hovering ? 1.5 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }.buttonStyle(.plain).onHover { hovering = $0 }
      .contextMenu {
        Button("Copy") { DriveActions.copy(item, s) }
        Button("Rename…") { rename(item) }
        Button(item.fits(.pictures) || item.fits(.videos) ? "Move to Trash" : "Delete…") { remove(item) }
      }
      .accessibilityLabel(
        "\(names.name(item)), \(DriveList.kind(item)), \(DriveActions.words(item)), \(SnapList.caption(item.made))")
    if case .snap(let snap) = item { card.dragsSnap(snap) } else { card }
  }
  @ViewBuilder private var front: some View {
    switch item {
    case .snap(let snap):
      DriveImage(snap.url, snap.kind).overlay {
        if snap.kind == .video {
          Image(systemName: "play.fill").foregroundStyle(.white).padding(10)
            .background(.black.opacity(0.5), in: Circle())
        }
      }
    case .words: text(6)
    case .prompt(let shelf, _):
      if let shot = shelf.shots.first {
        VStack(spacing: 0) {
          DriveImage(shot.url, Snap.Kind(rawValue: shot.url.pathExtension.lowercased()) ?? .picture)
            .overlay(alignment: .topTrailing) {
              if shelf.shots.count > 1 {
                Text("\(shelf.shots.count)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                  .frame(minWidth: 18, minHeight: 17).background(fern, in: Capsule()).padding(5)
              }
            }
          if !shelf.words.isEmpty {
            text(1).fixedSize(horizontal: false, vertical: true)
          }
        }
      } else {
        text(6)
      }
    }
  }
  private func text(_ lines: Int) -> some View {
    Text(DriveActions.words(item)).font(.system(size: 11.5)).lineSpacing(1.5).lineLimit(lines)
      .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .topLeading)
      .padding(.horizontal, 9).padding(.vertical, lines == 1 ? 6 : 9)
  }
}

@MainActor private enum DriveActions {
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
  let item: Capture
  let newer: String?, older: String?
  let edit: (UUID) -> Void
  let remove: (Capture) -> Void
  let rename: (Capture) -> Void
  @ObservedObject var names: CaptureNames
  @StateObject private var player = DraftPlayer()
  @ViewState private var copied = false
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 8) {
        Button {
          s.driveItem = nil
        } label: {
          Label("Back", systemImage: "chevron.left")
        }.keyboardShortcut(.escape, modifiers: []).help("Back to everything (Esc)")
        Image(systemName: DriveList.icon(item)).foregroundStyle(fern).padding(.leading, 6)
        Text(DriveList.kind(item)).fontWeight(.medium)
        Text(when).foregroundStyle(muted).lineLimit(1)
        Spacer(minLength: 0)
        step("chevron.left", "Newer", newer, .leftArrow)
        step("chevron.right", "Older", older, .rightArrow)
      }
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text(names.name(item)).font(.system(size: 19, design: .serif)).lineLimit(2)
        Button {
          rename(item)
        } label: {
          Image(systemName: "pencil")
        }.buttonStyle(.plain).foregroundStyle(fern).help("Rename…").accessibilityLabel("Rename…")
      }.contentShape(Rectangle()).contextMenu { Button("Rename…") { rename(item) } }
      content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      actions
    }.padding(24)
      .onDisappear { player.stop() }
      .onChange(of: s.phase) { player.stop() }
  }
  private var when: String {
    var parts = [item.made.formatted(date: .abbreviated, time: .shortened)]
    if case .words(let entry) = item, !entry.application.isEmpty { parts.append(entry.application) }
    if case .snap(let snap) = item { parts.append(snap.name) }
    return parts.joined(separator: " · ")
  }
  private func step(_ icon: String, _ name: String, _ id: String?, _ key: KeyEquivalent) -> some View {
    Button {
      s.driveItem = id
    } label: {
      Image(systemName: icon)
    }.disabled(id == nil).keyboardShortcut(key, modifiers: []).help(name).accessibilityLabel(name)
  }
  @ViewBuilder private var content: some View {
    switch item {
    case .snap(let snap):
      Group {
        if snap.kind == .video {
          DriveVideo(url: snap.url, stopped: s.phase != .idle)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
          DriveImage(snap.url, .picture, large: true)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity).dragsSnap(snap)
    case .words(let entry): spoken(entry.text, entry)
    case .prompt(let shelf, _):
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          words(shelf.words.isEmpty ? "No words" : shelf.words)
          sound(shelf.take.flatMap { id in s.library.entries.first { $0.id == id } })
          ForEach(shelf.shots) { shot in
            let kind = Snap.Kind(rawValue: shot.url.pathExtension.lowercased()) ?? .picture
            VStack(alignment: .leading, spacing: 5) {
              Text("Picture \(shot.number)").font(.caption.weight(.medium)).foregroundStyle(muted)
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
    Text(text).font(.system(size: 15)).lineSpacing(4).textSelection(.enabled)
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
      let on = player.playing == entry.id
      HStack(spacing: 10) {
        Button {
          player.toggle(entry.id, entry.seconds, url)
        } label: {
          Label(on ? "Stop" : "Play what you said", systemImage: on ? "stop.fill" : "play.fill")
        }.disabled(s.phase != .idle)
        ProgressView(value: on ? player.fraction : 0).frame(maxWidth: 220).accessibilityHidden(true)
        Text(String(format: "%d:%02d", Int(entry.seconds) / 60, Int(entry.seconds) % 60))
          .monospacedDigit().foregroundStyle(muted)
      }.font(.callout)
    }
  }
  private var actions: some View {
    HStack(spacing: 8) {
      Button(copied ? "Copied" : "Copy") {
        copied = DriveActions.copy(item, s)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
      }.buttonStyle(.borderedProminent).tint(fern)
        .help(item.fits(.prompts) ? "Copy the words with a link to each picture" : "Copy it")
      switch item {
      case .words(let entry):
        Button("Correct in History") { edit(entry.id) }
      case .prompt(let shelf, _):
        Button("Bring back") { s.bringBack(shelf) }.disabled(s.phase != .idle || s.pasting)
          .help("Hold it above the Dock again, to edit it or paste it into an agent")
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
      Button(role: .destructive) {
        remove(item)
      } label: {
        Text(item.fits(.pictures) || item.fits(.videos) ? "Move to Trash" : "Delete…")
      }.disabled(!s.canChangeData)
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
