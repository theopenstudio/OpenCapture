import SwiftUI

/// Sizes of the feedback box above the Dock. Long notes scroll.
enum NoteBox {
  static let width: CGFloat = 340, maxLines = 6, limit = 4000
  static func size(_ text: String) -> NSSize {
    let box = ((text.isEmpty ? " " : text) as NSString).boundingRect(
      with: NSSize(width: width - 40, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: 13)])
    let lines = min(maxLines, max(1, Int((box.height / 16).rounded())))
    return NSSize(width: width, height: 88 + CGFloat(lines) * 17)
  }
}
/// Leave an idea or a problem about OpenSpeech without opening its window.
struct NoteView: View {
  @ObservedObject var s: Studio
  @FocusState private var focused: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 6) {
        ForEach(["Idea", "Problem"], id: \.self) { name in
          let chosen = s.noteCategory == name
          Button {
            s.noteCategory = name
          } label: {
            Text(name).font(.system(size: 11, weight: .semibold))
              .foregroundStyle(chosen ? night : .white.opacity(0.75))
              .padding(.horizontal, 9).frame(height: 20)
              .background(chosen ? jade : .white.opacity(0.1), in: Capsule())
              .contentShape(Capsule())
          }.tip(name == "Idea" ? "Something you would like" : "Something that is wrong")
            .accessibilityAddTraits(chosen ? .isSelected : [])
        }
        Spacer()
        Button {
          s.closeNote()
        } label: {
          Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
            .frame(width: 22, height: 20).contentShape(Rectangle())
        }.tip("Close. What you wrote is kept.").accessibilityLabel("Close feedback")
      }.frame(height: 20)
      TextField("What should change in OpenSpeech?", text: $s.noteDraft, axis: .vertical)
        .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...NoteBox.maxLines)
        .focused($focused).onSubmit { s.saveNote() }.onExitCommand { s.closeNote() }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityLabel("Feedback note")
      HStack(spacing: 10) {
        Button {
          s.speakNote()
        } label: {
          HStack(spacing: 5) {
            ModeIcon(mode: .speech, size: 15)
            Text("Speak")
          }.foregroundStyle(jade).contentShape(Rectangle())
        }.tip("Say it instead of typing")
        Spacer()
        Text("↩ save · esc close").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
        Button("Save") { s.saveNote() }.foregroundStyle(jade).tip("Save it on the Feedback page")
          .disabled(s.noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.font(.system(size: 11.5, weight: .semibold)).frame(height: 18)
    }.buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 11)
      .frame(width: NoteBox.width - 6, alignment: .leading)
      .background(night, in: RoundedRectangle(cornerRadius: 16))
      .overlay(
        RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.18)).allowsHitTesting(false))
      .onAppear { DispatchQueue.main.async { focused = true } }
  }
}
extension Studio {
  func openNote() {
    guard phase == .idle, !pasting, snapState == .off else { return }
    stopLearning()
    showsQuickSettings = false
    foldShelf()
    dismissReceipt()
    noting = true
    onHUD(true)
  }
  /// The words stay for the next time it is opened.
  func closeNote() {
    // While it is being spoken, the note still waits for its words.
    guard noting, phase == .idle else { return }
    noting = false
    onHUD(true)
  }
  func saveNote() {
    guard noting else { return }
    guard !noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return closeNote()
    }
    guard note(noteDraft, category: noteCategory) else {
      // The box comes back with the words still in it.
      return toast("Couldn't save the note", "exclamationmark.triangle")
    }
    noting = false
    noteDraft = ""
    toast(noteCategory + " saved", "checkmark")
    noteCategory = "Idea"
  }
  /// Dictates into the note instead of the app in front.
  func speakNote() {
    guard noting else { return }
    noteListens = true
    act(.lock)
    noteListens = false
  }
  func addToNote(_ words: String) {
    let space = noteDraft.isEmpty || noteDraft.last?.isWhitespace == true ? "" : " "
    noteDraft += space + words
  }
}
