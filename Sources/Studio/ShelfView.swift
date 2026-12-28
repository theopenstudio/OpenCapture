import AppKit
import DictationCore
import SwiftUI

enum ShelfBox {
  static let width: CGFloat = 372
  static let maxLines = 6
  static func lines(_ text: String) -> Int {
    let box = ((text.isEmpty ? " " : text) as NSString).boundingRect(
      with: NSSize(width: width - 46, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: 13)])
    return min(maxLines, max(1, Int((box.height / 16).rounded())))
  }
  static func size(_ shelf: Shelf) -> NSSize {
    NSSize(
      width: width,
      height: 100 + CGFloat(lines(shelf.words)) * 17 + (shelf.shots.isEmpty ? 0 : 66)
        + (shelf.missed ? 34 : 0) + (shelf.lost ? 34 : 0) + (shelf.unheard == nil ? 0 : 34))
  }
}
/// The prompt waiting to be pasted: words that can be edited, and the pictures.
struct ShelfView: View {
  @ObservedObject var s: Studio
  @ViewState private var copied = false
  var body: some View {
    let shelf = s.shelf ?? Shelf()
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Image(systemName: "tray.full.fill").font(.system(size: 11)).foregroundStyle(waitAmber)
        Text("Ready to paste").font(.system(size: 11, weight: .semibold))
          .foregroundStyle(.white.opacity(0.8))
        Spacer()
        if s.pastedShelf?.shared == false {
          Button("Previous") { s.bringBack() }.font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white.opacity(0.7)).tip("Show the prompt you had before this one")
        }
        Button {
          s.foldShelf()
        } label: {
          Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold))
            .frame(width: 22, height: 20).contentShape(Rectangle())
        }.tip("Fold it away. \(s.pasteLabel) still pastes it.").accessibilityLabel("Fold the prompt")
      }.frame(height: 18)
      if !shelf.shots.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) { ForEach(shelf.shots) { picture($0) } }
        }.frame(height: 56)
      }
      TextField(
        "Add words", text: Binding(get: { s.shelf?.words ?? "" }, set: { s.editShelf($0) }),
        axis: .vertical
      ).textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...ShelfBox.maxLines)
        .onExitCommand { s.foldShelf() }.accessibilityLabel("Prompt words")
        .frame(maxWidth: .infinity, alignment: .leading)
      if let microphone = shelf.unheard {
        HStack {
          Text(microphone.isEmpty ? "No words heard." : "No words heard from \(microphone).")
            .foregroundStyle(waitAmber).lineLimit(1).truncationMode(.middle)
          Spacer()
          InputButton(s: s, kind: .microphone) { Text("Change") }.fontWeight(.semibold)
            .foregroundStyle(paleFill).fixedSize().tip("Choose another microphone")
        }.font(.system(size: 11.5)).frame(height: 24)
      }
      if shelf.lost {
        Text("A circle has no picture. macOS did not give one.").foregroundStyle(waitAmber)
          .font(.system(size: 11.5)).frame(height: 24)
      }
      if shelf.missed {
        HStack {
          Text("Circles need Screen Recording.").foregroundStyle(waitAmber)
          Spacer()
          Button("Allow") { s.permissions("Screen Recording") }.fontWeight(.semibold)
            .foregroundStyle(paleFill).tip("Open the Screen Recording permission")
        }.font(.system(size: 11.5)).frame(height: 24)
      }
      HStack(spacing: 12) {
        Text("Click a text box, then").foregroundStyle(.white.opacity(0.6))
          + Text(" " + s.pasteLabel).bold().foregroundStyle(.white)
        Spacer()
        Button("Clear") { s.clearShelf() }.tip("Throw this prompt away")
        if let folder = shelf.folder, !shelf.shots.isEmpty {
          Button("Files") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            .tip("Show the pictures in Finder")
        }
        Button(copied ? "Copied" : "Copy") {
          copied = s.copyShelf()
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
        }.buttonStyle(.pale).tip("Copy the words with a link to each picture")
      }.font(.system(size: 11.5, weight: .medium)).frame(height: 26)
    }.buttonStyle(.plain).padding(.horizontal, 14).padding(.vertical, 12)
      .frame(width: ShelfBox.width - 6, alignment: .leading)
      .onNight()
  }
  private func picture(_ shot: Shot) -> some View {
    Image(nsImage: shot.thumbnail).resizable().aspectRatio(contentMode: .fill)
      .frame(width: 84, height: 54).clipShape(RoundedRectangle(cornerRadius: 7))
      .overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.25)))
      .overlay {
        if shot.isVideo {
          Image(systemName: "play.fill").font(.system(size: 9)).foregroundStyle(.white)
            .frame(width: 22, height: 22).background(.black.opacity(0.55), in: Circle())
        }
      }
      .overlay(alignment: .bottomLeading) {
        Text("\(shot.number)").font(.system(size: 10, weight: .bold)).foregroundStyle(paleInk)
          .frame(minWidth: 16, minHeight: 15).background(paleFill, in: Capsule()).padding(4)
      }
      .overlay(alignment: .topTrailing) {
        Button {
          s.removeShot(shot.number)
        } label: {
          Image(systemName: "xmark.circle.fill").font(.system(size: 14))
            .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.7))
            .frame(width: 22, height: 22).contentShape(Rectangle())
        }.tip(shot.isVideo ? "Remove this video" : "Remove this picture")
          .accessibilityLabel("Remove " + shot.label.lowercased())
      }
      .accessibilityElement(children: .contain).accessibilityLabel(shot.label)
  }
}
extension Studio {
  func openSoundSettings() {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension?input")!)
  }
  func editShelf(_ words: String) {
    guard let shelf, shelf.words != words else { return }
    self.shelf?.text = PromptText.edit(shelf.text, to: words, pictures: shelf.shots.map(\.number))
    onHUD(true)
  }
}
