import AppKit
import DictationCore
import SwiftUI

/// One saved dictation. Resting the pointer on it expands the text and a click copies it.
/// The list keeps rows open until the pointer leaves it: closing one above the pointer
/// would slide a different dictation under the click.
struct DictationRow: View {
  let entry: Entry
  let detail: String
  var open = false
  var full = false
  var copy: () -> Bool
  var onRest: () -> Void
  let more: String
  var onMore: () -> Void
  @ViewState private var hovering = false
  @ViewState private var copied = 0
  @ViewState private var showsCopied = false
  var body: some View {
    HStack(alignment: .top, spacing: 14) {
      Button {
        if copy() { copied += 1 }
      } label: {
        HStack(alignment: .top, spacing: 14) {
          VStack(alignment: .leading, spacing: 6) {
            Text(entry.text).lineLimit(full ? nil : open ? 12 : 2).multilineTextAlignment(.leading)
            Text(detail).font(.caption).foregroundStyle(muted)
          }
          Spacer(minLength: 0)
          Label(
            showsCopied ? "Copied" : "Copy", systemImage: showsCopied ? "checkmark" : "doc.on.doc"
          ).font(.caption.weight(.medium)).foregroundStyle(hovering || showsCopied ? ink : muted)
            .frame(width: 66, alignment: .leading)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityHint("Copies this dictation")
      Button(more, action: onMore).buttonStyle(.plain).font(.caption.weight(.medium))
        .foregroundStyle(muted)
    }.onHover { hovering = $0 }
      .task(id: hovering) {
        // A short rest keeps rows shut while scrolling or passing over them.
        guard hovering, (try? await Task.sleep(nanoseconds: 150_000_000)) != nil else { return }
        onRest()
      }
      .task(id: copied) {
        guard copied > 0 else { return }
        showsCopied = true
        guard (try? await Task.sleep(nanoseconds: 1_400_000_000)) != nil else { return }
        showsCopied = false
      }
  }
}
struct History: View {
  @ObservedObject var s: Studio
  @Binding var selected: UUID?
  @ViewState var search = ""
  @ViewState private var open = Set<UUID>()
  var filtered: [Entry] {
    s.library.entries.filter { e in
      search.isEmpty
        || [e.raw, e.clean, e.correction ?? "", e.application, e.model].contains {
          $0.localizedCaseInsensitiveContains(search)
        }
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      TextField("Search transcriptions", text: $search).textFieldStyle(.roundedBorder)
      if filtered.isEmpty {
        Text(
          search.isEmpty
            ? "Finished dictations are saved here on this Mac." : "No matching transcriptions."
        ).foregroundStyle(muted)
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          ForEach(filtered) { e in
            Card {
              DictationRow(
                entry: e,
                detail: e.date.formatted() + "   ·   "
                  + (e.application.isEmpty ? "Dictation" : e.application),
                open: open.contains(e.id), full: selected == e.id,
                copy: { s.copy(e.id) }, onRest: { open.insert(e.id) },
                more: selected == e.id ? "See less" : "See more",
                onMore: { selected = selected == e.id ? nil : e.id })
              if selected == e.id { EntryDetail(s: s, entry: e).id(e.id) }
            }
          }
        }
      }.onHover { if !$0 { open = [] } }
    }.padding(24)
  }
}
private struct EntryDetail: View {
  @ObservedObject var s: Studio
  let entry: Entry
  @ViewState var draft: String
  @ViewState private var removal: DataRemoval?
  init(s: Studio, entry: Entry) {
    self.s = s
    self.entry = entry
    _draft = ViewState(initialValue: entry.correction ?? entry.clean)
  }
  func edit(_ f: (inout Entry) -> Void) {
    if let i = s.library.entries.firstIndex(where: { $0.id == entry.id }) {
      f(&s.library.entries[i])
      s.save()
    }
  }
  var body: some View {
    Divider()
    Text("Raw transcript")
    Text(entry.raw).textSelection(.enabled)
    Text("Original cleanup")
    Text(entry.clean).textSelection(.enabled)
    Text("Correction")
    TextEditor(text: $draft).font(.body).frame(minHeight: 62).padding(5).overlay(
      RoundedRectangle(cornerRadius: 5).stroke(rule))
    HStack {
      Button("Save correction") {
        edit {
          $0.correction = draft
          $0.approved = false
        }
      }.disabled(
        draft.trimmingCharacters(in: .whitespaces).isEmpty
          || draft == (entry.correction ?? entry.clean))
      ForEach([1, -1], id: \.self) { rating in
        Button {
          edit { $0.rating = $0.rating == rating ? 0 : rating }
        } label: {
          Image(
            systemName: (rating == 1 ? "hand.thumbsup" : "hand.thumbsdown")
              + (entry.rating == rating ? ".fill" : ""))
        }.help(rating == 1 ? "Thumbs up" : "Thumbs down")
      }
      Spacer()
      Toggle(
        "Approve for export",
        isOn: Binding(get: { entry.approved }, set: { value in edit { $0.approved = value } })
      ).toggleStyle(.checkbox).disabled(draft != (entry.correction ?? entry.clean))
    }
    Text(
      "\(entry.speech) · \(entry.model)\n\(entry.mode.rawValue) · \(entry.profile.rawValue) · \(entry.dictionary.count) dictionary entries\nAudio \(timeText(entry.seconds))   Recognition \(entry.asrSeconds, specifier:"%.2f")s   Cleanup \(entry.cleanSeconds,specifier:"%.2f")s"
    ).font(.caption).foregroundStyle(muted)
    HStack {
      if let audio = entry.audioFile, let url = s.recordingURL(audio) {
        Button("Reveal audio") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        Button("Delete audio…") { removal = .audio(entry.id) }
      }
      Spacer()
      Button("Delete dictation…", role: .destructive) { removal = .entry(entry.id) }
    }.disabled(!s.canChangeData).dataRemovalAlert($removal, studio: s)
  }
}
