import AppKit
import DictationCore
import SwiftUI

/// What History finds, and what it shows.
@MainActor enum HistoryList {
  static func find(_ entries: [Entry], _ search: String, names: CaptureNames? = nil) -> [Entry] {
    guard !search.isEmpty else { return entries }
    return entries.filter { e in
      ([e.raw, e.clean, e.correction ?? "", e.application, e.model] + (names?.searchable(.words(e)) ?? []))
        .contains { $0.localizedCaseInsensitiveContains(search) }
    }
  }
  /// The chosen one, or the newest while nothing in the list is chosen.
  static func shown(_ found: [Entry], _ selected: UUID?) -> Entry? {
    found.first { $0.id == selected } ?? found.first
  }
  /// The one to show when the one on show was deleted: what took its place, or the last.
  static func after(_ gone: UUID, at index: Int, in all: [Entry], _ found: [Entry]) -> UUID? {
    guard !all.contains(where: { $0.id == gone }), !found.isEmpty else { return nil }
    return found[min(index, found.count - 1)].id
  }
  /// A new correction has to be approved again.
  static func correct(_ entry: inout Entry, _ text: String) {
    entry.correction = text
    entry.approved = false
  }
  static func canSave(_ entry: Entry, _ text: String) -> Bool {
    text != entry.text && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  /// Where it went, when, and how long it took to say.
  static func story(_ entry: Entry, now: Date = Date()) -> String {
    let seconds = Int(entry.seconds.rounded())
    let length = seconds == 1 ? "1 second" : seconds < 60 ? "\(seconds) seconds" : DraftWords.length(entry.seconds)
    let when = DriveList.when(entry.date, now: now)
    return [entry.application.isEmpty ? when.prefix(1).uppercased() + when.dropFirst() : "\(entry.application), \(when)",
      length].joined(separator: ", ")
  }
  /// The model that cleaned the words, and how much it was allowed to change.
  static func cleaner(_ entry: Entry) -> String {
    // The parts of an older or a combined name are kept apart by a dot.
    let parts = entry.model.components(separatedBy: " · ")
    if entry.mode == .verbatim, parts.count == 1 { return "No model, Verbatim" }
    return (parts + [entry.mode.rawValue]).filter { !$0.isEmpty }.joined(separator: ", ")
  }
  /// What else had a part in it.
  static func help(_ entry: Entry) -> String {
    let terms = entry.dictionary.count
    return "\(entry.profile.rawValue) style"
      + (terms == 0 ? "" : terms == 1 ? ", 1 dictionary entry" : ", \(terms) dictionary entries")
      + ". Heard by \(entry.speech)."
  }
}

/// Everything that was said. The list is at the left, and the chosen dictation at the right.
struct History: View {
  @ObservedObject var s: Studio
  @ObservedObject var names: CaptureNames
  @Binding var selected: UUID?
  @ViewState var search = ""
  /// Corrections that are being written. They wait here while another dictation is on show.
  @ViewState var writing = [UUID: String]()
  @ViewState private var wide = true
  /// The newest one when the page opened. It stays when a new one arrives, so nobody loses their place.
  @ViewState private var reading: UUID?
  @ViewState private var finds = Memo<Finds, (found: [Entry], days: [DriveList.Day])>()
  private struct Finds: Equatable { let library: Int, names: Int, search: String, day: Date }
  private struct Place: Equatable { let id: UUID?, index: Int }
  init(s: Studio, selected: Binding<UUID?>, search: String = "", writing: [UUID: String] = [:]) {
    (self.s, names, _selected) = (s, s.names, selected)
    _search = ViewState(initialValue: search)
    _writing = ViewState(initialValue: writing)
  }
  var body: some View {
    let key = Finds(
      library: s.libraryVersion, names: names.version, search: search,
      day: Calendar.current.startOfDay(for: Date()))
    let (found, days) = finds(key) {
      let found = HistoryList.find(s.library.entries, search, names: names)
      return (found, DriveList.days(found.map(Capture.words)))
    }
    let shown = HistoryList.shown(found, selected ?? reading)
    let place = Place(id: shown?.id, index: found.firstIndex { $0.id == shown?.id } ?? 0)
    HStack(spacing: 0) {
      list(days, shown?.id).frame(width: wide ? 372 : 286)
      Rectangle().fill(rule).frame(width: 1).accessibilityHidden(true)
      if let shown {
        EntryDetail(
          s: s, names: names, entry: shown, wide: wide,
          writing: Binding(
            get: { writing[shown.id] },
            set: {
              writing[shown.id] = $0
              // A dictation that arrives now must not take its place.
              selected = shown.id
            })
        ).id(shown.id)
      } else {
        Text(
          search.isEmpty ? "What you say is saved here, on this Mac." : "Nothing here fits. Try other words."
        ).foregroundStyle(muted).multilineTextAlignment(.center).padding(24)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }.onGeometryChange(for: Bool.self) { $0.size.width >= 940 } action: { wide = $0 }
      .unsaved("correction", !writing.isEmpty, s)
      .onChange(of: place, initial: true) { old, new in
        if let gone = old.id, let next = HistoryList.after(gone, at: old.index, in: s.library.entries, found) {
          selected = next
        } else if selected == nil, reading == nil {
          reading = new.id
        }
      }
  }
  private func list(_ days: [DriveList.Day], _ shown: UUID?) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 14) {
        PageHead(s: s) { export }
        SearchField(prompt: "Search everything you said", text: $search)
      }.padding(.horizontal, 24).padding(.top, wide ? 26 : 22).padding(.bottom, 10)
      ScrollViewReader { scroll in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(days) { day in
              Text(day.title).font(.system(size: 12, weight: .medium)).foregroundStyle(muted)
                .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
              ForEach(day.items) { item in
                if case .words(let entry) = item {
                  HistoryRow(entry: entry, chosen: entry.id == shown, copy: { s.copy(entry.id) }) {
                    selected = entry.id
                  }.id(entry.id)
                }
              }
            }
          }.padding(.horizontal, 12).padding(.bottom, 20)
        }.onAppear { if let selected { scroll.scrollTo(selected, anchor: .center) } }
      }
    }
  }
  private var export: some View {
    Button(action: save) {
      if wide { Text("Export approved…") } else { Image(systemName: "square.and.arrow.up") }
    }.buttonStyle(.look(.quiet, small: true)).disabled(!s.library.entries.contains(where: \.approved))
      .help(wide ? "Save the good examples as a file for training a model" : "Export approved…")
      .accessibilityLabel("Export approved…")
  }
  private func save() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "OpenCapture-approved.jsonl"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do { try Training.jsonl(s.library.entries).write(to: url, options: .atomic) } catch {
      s.message = error.localizedDescription
    }
  }
}

/// One dictation in the list. A click shows it, and Copy takes the place of the time under the pointer.
struct HistoryRow: View {
  let entry: Entry, chosen: Bool
  let copy: () -> Bool
  let choose: () -> Void
  @ViewState var hovering = false
  @ViewState private var copied = false
  var body: some View {
    let copies = hovering || copied
    Button(action: choose) {
      VStack(alignment: .leading, spacing: 5) {
        Text(entry.text).lineLimit(2).lineSpacing(3).multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, alignment: .leading)
        HStack {
          Text(entry.application.isEmpty ? "Dictation" : entry.application)
          Spacer(minLength: 8)
          Text(entry.date.formatted(date: .omitted, time: .shortened)).monospacedDigit()
            .opacity(copies ? 0 : 1)
        }.font(.small).foregroundStyle(muted).lineLimit(1)
      }.padding(.horizontal, 12).padding(.vertical, 11)
        .background(chosen ? raised : hovering ? cardFill : .clear, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }.buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
      .accessibilityAction(named: "Copy") { _ = copy() }
      .overlay(alignment: .bottomTrailing) {
        if copies {
          Button(copied ? "Copied" : "Copy") {
            copied = copy()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
          }.buttonStyle(.look(.main, small: true)).padding(6)
        }
      }.onHover { hovering = $0 }
  }
}

private struct EntryDetail: View {
  @ObservedObject var s: Studio
  @ObservedObject var names: CaptureNames
  let entry: Entry, wide: Bool
  /// The correction that is being written, or nil.
  @Binding var writing: String?
  @StateObject private var player = DraftPlayer()
  @ViewState private var removal: DataRemoval?
  @ViewState private var copied = false
  @FocusState private var typing: Bool
  private func edit(_ change: (inout Entry) -> Void) {
    guard let i = s.library.entries.firstIndex(where: { $0.id == entry.id }) else { return }
    change(&s.library.entries[i])
    s.save()
  }
  private var sound: URL? {
    guard let url = entry.audioFile.flatMap(s.recordingURL), Files.fm.fileExists(atPath: url.path) else { return nil }
    return url
  }
  var body: some View {
    let sound = sound
    ScrollView {
      VStack(alignment: .leading, spacing: wide ? 26 : 20) {
        head
        if writing == nil {
          Text(entry.text).font(.system(size: wide ? 17 : 15)).lineSpacing(wide ? 8 : 6)
            .textSelection(.enabled).frame(maxWidth: 620, alignment: .leading)
          buttons(sound)
        } else {
          editor
        }
        facts(sound)
      }.padding(.horizontal, wide ? 40 : 24).padding(.top, wide ? 34 : 26).padding(.bottom, 26)
        .frame(maxWidth: 820, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
    }.dataRemovalAlert($removal, studio: s)
      .onDisappear { player.stop() }
      .onChange(of: s.phase) { player.stop() }
  }
  private var head: some View {
    HStack(alignment: .top, spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text(names.name(.words(entry))).font(.system(size: 17, weight: .semibold)).lineLimit(2)
        Text(HistoryList.story(entry)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      Button {
        copied = s.copy(entry.id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
      } label: {
        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
      }.buttonStyle(LookButton(kind: writing == nil ? .main : .quiet))
    }
  }
  private func buttons(_ sound: URL?) -> some View {
    HStack(spacing: 8) {
      Button("Correct it") {
        writing = entry.text
      }
      if let sound {
        Button {
          NSWorkspace.shared.activateFileViewerSelecting([sound])
        } label: {
          if wide {
            Label("Show audio in Finder", systemImage: "folder")
          } else {
            Image(systemName: "folder")
          }
        }.help("Show audio in Finder").accessibilityLabel("Show audio in Finder")
      }
      ForEach([1, -1], id: \.self) { rating in
        let on = entry.rating == rating, name = rating == 1 ? "Thumbs up" : "Thumbs down"
        Button {
          edit { $0.rating = on ? 0 : rating }
        } label: {
          Image(systemName: (rating == 1 ? "hand.thumbsup" : "hand.thumbsdown") + (on ? ".fill" : ""))
        }.help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
      }
      Spacer(minLength: 0)
      Button {
        removal = .entry(entry.id)
      } label: {
        Label("Delete…", systemImage: "trash")
      }.buttonStyle(.plainText).disabled(!s.canChangeData)
    }.buttonStyle(.quiet)
  }
  private var editor: some View {
    let text = Binding(get: { writing ?? "" }, set: { writing = $0 })
    return VStack(alignment: .leading, spacing: 10) {
      TextEditor(text: text).font(.system(size: 15)).lineSpacing(5).scrollContentBackground(.hidden)
        .focused($typing).padding(.horizontal, 8).padding(.vertical, 10).frame(height: wide ? 170 : 130)
        .background(backdrop, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(strongRule).allowsHitTesting(false))
        .accessibilityLabel("Correction")
        // It can only take the keyboard once it is there.
        .onAppear { DispatchQueue.main.async { typing = true } }
      HStack(spacing: 8) {
        Button("Save correction") {
          guard let writing else { return }
          edit { HistoryList.correct(&$0, writing) }
          self.writing = nil
        }.buttonStyle(.main).disabled(!HistoryList.canSave(entry, writing ?? ""))
        Button("Cancel") { writing = nil }.buttonStyle(.quiet)
      }
    }
  }
  /// How the words came to be.
  private func facts(_ sound: URL?) -> some View {
    RowCard {
      fact("What was heard") {
        Text(entry.raw).textSelection(.enabled).foregroundStyle(ink.opacity(0.86))
      }
      if entry.text != entry.clean || writing != nil {
        fact("Original cleanup") {
          Text(entry.clean).textSelection(.enabled).foregroundStyle(ink.opacity(0.86))
        }
      }
      fact("Cleaned up by") {
        VStack(alignment: .leading, spacing: 4) {
          HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(HistoryList.cleaner(entry))
            Spacer(minLength: 0)
            Text("Ready in \(entry.asrSeconds + entry.cleanSeconds, specifier: "%.1f") s").foregroundStyle(muted)
              .fixedSize()
              .help(
                String(
                  format: "Writing it down took %.2f s, cleaning it up %.2f s", entry.asrSeconds,
                  entry.cleanSeconds))
          }
          Text(HistoryList.help(entry)).font(.small).foregroundStyle(muted)
        }
      }
      if let sound {
        fact("Sound") {
          HStack(spacing: 12) {
            SoundLine(s: s, player: player, entry: entry, url: sound)
            Spacer(minLength: 0)
            Button {
              player.stop()
              removal = .audio(entry.id)
            } label: {
              if wide { Text("Delete audio…") } else { Image(systemName: "trash") }
            }.buttonStyle(.look(.plain, small: true)).disabled(!s.canChangeData)
              .help(wide ? "Deletes the sound and keeps the words" : "Delete audio…")
              .accessibilityLabel("Delete audio…")
          }.padding(.vertical, -4)
        }
      }
      fact("Good example") {
        Toggle(isOn: Binding(get: { entry.approved }, set: { on in edit { $0.approved = on } })) {
          Text("Include it when you export approved ones").foregroundStyle(muted)
        }.toggleStyle(LookSwitch()).disabled(writing.map { $0 != entry.text } ?? false)
      }
    }
  }
  private func fact<T: View>(_ name: String, @ViewBuilder _ value: () -> T) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Text(name).foregroundStyle(muted).frame(width: wide ? 122 : 100, alignment: .leading)
      value().lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }.padding(.vertical, 4)
  }
}
