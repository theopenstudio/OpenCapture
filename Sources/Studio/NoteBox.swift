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
    return NSSize(width: width, height: 96 + CGFloat(lines) * 17)
  }
}
/// Leave an idea or a problem about OpenCapture without opening its window.
struct NoteView: View {
  @ObservedObject var s: Studio
  /// In its own panel while the pill is busy, where there is nothing to speak into.
  var aside = false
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
              .foregroundStyle(.white.opacity(chosen ? 1 : 0.65))
              .padding(.horizontal, 9).frame(height: 20)
              .background(.white.opacity(chosen ? 0.22 : 0.08), in: Capsule())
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
      TextField("What should change in OpenCapture?", text: $s.noteDraft, axis: .vertical)
        .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...NoteBox.maxLines)
        .focused($focused).onSubmit { s.saveNote() }.onExitCommand { s.closeNote() }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityLabel("Feedback note")
      HStack(spacing: 10) {
        if !aside {
          Button {
            s.speakNote()
          } label: {
            HStack(spacing: 5) {
              ModeIcon(mode: .speech, size: 15)
              Text("Speak")
            }.foregroundStyle(.white.opacity(0.88)).contentShape(Rectangle())
          }.tip("Say it instead of typing")
        }
        Spacer()
        Text("↩ save · esc close").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
        Button("Save") { s.saveNote() }.buttonStyle(.pale).tip("Save it on the Feedback page")
          .disabled(s.noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.font(.system(size: 11.5, weight: .semibold)).frame(height: 26)
    }.buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 11)
      .frame(width: NoteBox.width - 6, alignment: .leading)
      .onNight()
      .onAppear { DispatchQueue.main.async { focused = true } }
  }
}
/// The box in its own panel above the busy pill.
struct NoteAside: View {
  @ObservedObject var s: Studio
  var body: some View {
    NoteView(s: s, aside: true).frame(maxWidth: .infinity, maxHeight: .infinity)
      .foregroundStyle(.white).environment(\.colorScheme, .dark).preferredColorScheme(.dark)
  }
}
extension Studio {
  /// Something is being recorded, worked on, pasted or captured, so the pill has no room for it.
  private var pillBusy: Bool { phase != .idle || pasting || snapState != .off }
  /// Always opens. When the pill is busy the box gets a panel of its own, and nothing that is
  /// going on changes.
  func openNote() {
    noteAside = pillBusy
    noteWantsKeyboard = noteAside
    stopLearning()
    showsQuickSettings = false
    if !noteAside {
      foldShelf()
      dismissReceipt()
    }
    noting = true
    onHUD(true)
  }
  /// The words stay for the next time it is opened.
  func closeNote() {
    guard noting else { return }
    // While it is being spoken, the note still waits for its words. A box of its own goes back
    // to the pill for that.
    if takesNote, phase != .idle {
      guard noteAside else { return }
    } else {
      // Only a box of its own can be closed while something else goes on.
      guard noteAside || phase == .idle else { return }
      noting = false
    }
    noteAside = false
    onHUD(true)
  }
  /// Going elsewhere puts away the box in the pill. One with a panel of its own stays.
  func putNoteAway() {
    if !noteAside { closeNote() }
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
    (noting, noteAside) = (false, false)
    noteDraft = ""
    // A busy pill, or one that shows a result, keeps showing that. The box going away says enough.
    if pillBusy || showsResult {
      onHUD(true)
    } else {
      toast(noteCategory + " saved", "checkmark")
    }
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
