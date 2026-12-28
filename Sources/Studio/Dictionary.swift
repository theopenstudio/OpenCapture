import AppKit
import DictationCore
import SwiftUI

struct Vocabulary: View {
  @ObservedObject var s: Studio
  @ViewState var spoken = ""
  @ViewState var written = ""
  @ViewState var category = "Name"
  @ViewState var editID: UUID?
  @ViewState private var suggested = Memo<Int, [Term]>()
  let kinds = [
    "Name", "Company", "Technical term", "Abbreviation", "Spelling", "Phrase", "Expansion",
  ]
  private var complete: Bool {
    ![spoken, written].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  }
  var body: some View {
    let terms = s.library.terms
    let suggestions = suggested(s.libraryVersion) { HomeFacts.suggestions(s.library) }
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        PageHead(s: s)
        Card {
          Text(editID == nil ? "Add an entry" : "Edit entry").font(.heading)
          HStack(spacing: 12) {
            field("You say", "Spoken form", $spoken)
            field("It writes", "Written form or expansion", $written)
          }.unsaved("dictionary", !(spoken + written).isEmpty, s)
          HStack(spacing: 8) {
            Picker("Type", selection: $category) { ForEach(kinds, id: \.self) { Text($0) } }
              .font(.words).fixedSize()
            Spacer()
            if editID != nil { Button("Cancel") { reset() }.buttonStyle(.plainText) }
            Button(editID == nil ? "Add entry" : "Save") { save() }.buttonStyle(.main).disabled(!complete)
          }
        }
        if !suggestions.isEmpty {
          SettingGroup("Suggested", note: "You made these corrections more than once in History.") {
            ForEach(suggestions) { t in
              SettingRow(t.written, "When you say “\(t.spoken)”", listed: false) {
                Button("Accept") {
                  s.library.terms.append(t)
                  s.save()
                }.buttonStyle(.quiet).accessibilityLabel("Accept \(t.written)")
              }
            }
          }
        }
        if terms.isEmpty {
          Text("Names and terms you add are listed here.").font(.words).foregroundStyle(muted)
        } else {
          SettingGroup(terms.count == 1 ? "1 entry" : "\(terms.count) entries") {
            ForEach(terms) { t in
              SettingRow(t.written, "When you say “\(t.spoken)”", listed: false) {
                Text(t.category).font(.small).foregroundStyle(dim).lineLimit(1)
                Button("Edit") {
                  spoken = t.spoken
                  written = t.written
                  category = t.category
                  editID = t.id
                }.buttonStyle(.look(.quiet, small: true)).accessibilityLabel("Edit \(t.written)")
                Button {
                  s.library.terms.removeAll { $0.id == t.id }
                  s.save()
                } label: {
                  Image(systemName: "trash")
                }.buttonStyle(.look(.plain, small: true)).help("Remove dictionary entry")
                  .accessibilityLabel("Remove \(t.written)")
              }
            }
          }
        }
      }.frame(maxWidth: 760, alignment: .leading).padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }.foregroundStyle(ink)
  }
  private func field(_ name: String, _ prompt: String, _ text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(name).font(.small).foregroundStyle(muted)
      TextField(prompt, text: text, prompt: Text(prompt).foregroundStyle(dim)).fieldBox().accessibilityLabel(prompt)
        .onSubmit { if complete { save() } }
    }
  }
  func reset() {
    editID = nil
    spoken = ""
    written = ""
  }
  func save() {
    let a = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
    let b = written.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.library.terms.contains(where: {
      $0.id != editID && $0.spoken.caseInsensitiveCompare(a) == .orderedSame
    }) {
      s.message = "That spoken form already has an entry."
      return
    }
    var term = Term(a, b, category)
    if let id = editID, let i = s.library.terms.firstIndex(where: { $0.id == id }) {
      term.id = id
      s.library.terms[i] = term
    } else {
      s.library.terms.append(term)
    }
    reset()
    s.save()
  }
}
