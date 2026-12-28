import AppKit
import DictationCore
import SwiftUI

struct Vocabulary: View {
  @ObservedObject var s: Studio
  @ViewState var spoken = ""
  @ViewState var written = ""
  @ViewState var category = "Name"
  @ViewState var editID: UUID?
  let kinds = [
    "Name", "Company", "Technical term", "Abbreviation", "Spelling", "Phrase", "Expansion",
  ]
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Card {
          Text(editID == nil ? "Add an entry" : "Edit entry").font(.heading)
          HStack {
            TextField("Spoken form", text: $spoken)
            Image(systemName: "arrow.right")
            TextField("Written form or expansion", text: $written)
          }.textFieldStyle(.roundedBorder)
          HStack {
            Picker("Type", selection: $category) { ForEach(kinds, id: \.self) { Text($0) } }
              .fixedSize()
            Spacer()
            if editID != nil { Button("Cancel") { reset() } }
            Button(editID == nil ? "Add entry" : "Save") { save() }.buttonStyle(.borderedProminent)
              .disabled(
                spoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  || written.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
        let suggestions = Training.suggestions(s.library.entries).filter { t in
          !s.library.terms.contains { $0.spoken.caseInsensitiveCompare(t.spoken) == .orderedSame }
        }
        if !suggestions.isEmpty {
          Text("From recurring corrections")
          ForEach(suggestions) { t in
            HStack {
              Text(t.spoken + " → " + t.written)
              Spacer()
              Button("Accept") {
                s.library.terms.append(t)
                s.save()
              }
            }
          }
        }
        Text("Personal dictionary · \(s.library.terms.count)")
        ForEach(s.library.terms) { t in
          HStack {
            VStack(alignment: .leading) {
              Text(t.written).fontWeight(.medium)
              Text(t.spoken + "   ·   " + t.category).font(.caption).foregroundStyle(muted)
            }
            Spacer()
            Button("Edit") {
              spoken = t.spoken
              written = t.written
              category = t.category
              editID = t.id
            }
            Button {
              s.library.terms.removeAll { $0.id == t.id }
              s.save()
            } label: {
              Image(systemName: "trash")
            }.help("Remove dictionary entry")
          }
          Divider()
        }
      }.padding(24)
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
