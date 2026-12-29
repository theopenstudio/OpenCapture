import DictationCore
import SwiftUI

/// The few settings worth changing from the widget, in a box right above it.
struct QuickSettings: View {
  static let width: CGFloat = 268, height: CGFloat = 331
  private static let paste = "Paste what I circled when I let go"
  @ObservedObject var s: Studio
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("Settings").font(.system(size: 12, weight: .semibold))
        Spacer()
        Button {
          close()
        } label: {
          Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
            .frame(width: 20, height: 20).contentShape(Rectangle())
        }.tip("Close settings").accessibilityLabel("Close settings")
      }.frame(height: 20).padding(.bottom, 4)
      shortcut(
        .speech, label: s.keys.bindings[.toggle]?.label, learning: s.learning == .toggle
      ) { s.learn(.toggle) }
      shortcut(.magic, label: s.highlightShortcut?.label, learning: s.learningHighlight) {
        s.learnHighlight()
      }
      shortcut(
        .snap, label: s.pressShortcuts[.record]?.label, learning: s.learningPress == .record
      ) { s.learnPress(.record) }
      divider
      HStack(spacing: 8) {
        Text(Self.paste).lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
        pasteSwitch
      }.frame(height: 32)
      HStack {
        Text("Paste a snap")
        Spacer()
        choices
      }.frame(height: 30)
      divider
      input(.microphone, s.inputName(.microphone), "Choose the microphone")
      input(.camera, s.library.preferences.snapFace == true ? s.inputName(.camera) : "Off", "Your face in videos, and the camera for it")
      divider
      Button {
        s.openNote()
      } label: {
        HStack(spacing: 9) {
          Image(systemName: "lightbulb").font(.system(size: 13, weight: .medium)).frame(width: 26)
            .foregroundStyle(.white.opacity(0.85))
          Text("Feedback")
          Spacer()
        }.frame(height: 30).contentShape(Rectangle())
      }.tip("Leave an idea or a problem").accessibilityLabel("Feedback")
      Button("All settings…") {
        close()
        s.openFromWidget(.settings)
      }.font(.system(size: 12, weight: .semibold)).foregroundStyle(paleFill).frame(height: 22)
        .tip("Open the settings window")
    }.font(.system(size: 12)).buttonStyle(.plain).padding(.horizontal, 14).padding(.top, 10)
      .frame(width: Self.width, height: Self.height, alignment: .top)
      .onNight()
      .onExitCommand { close() }
  }
  /// Drawn here because a system switch looks off in a window that is not in front.
  private var pasteSwitch: some View {
    let on = s.magicPastes
    return Button {
      s.library.preferences.magicPaste = !on
      s.save()
    } label: {
      Capsule().fill(on ? paleFill : .white.opacity(0.18))
        .frame(width: 32, height: 19)
        .overlay(alignment: on ? .trailing : .leading) {
          Circle().fill(on ? paleInk : .white.opacity(0.8)).frame(width: 15, height: 15).padding(2)
        }.contentShape(Capsule())
    }.tip("Paste the prompt as soon as you let go")
      .accessibilityLabel(Self.paste)
      .accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isToggle)
  }
  private func close() {
    s.stopLearning()
    s.showsQuickSettings = false
  }
  private var divider: some View {
    Rectangle().fill(.white.opacity(0.16)).frame(height: 1).padding(.vertical, 4)
  }
  private func input(_ kind: InputKind, _ name: String, _ tip: String) -> some View {
    HStack(spacing: 9) {
      Image(systemName: kind.icon).font(.system(size: 13, weight: .medium)).frame(width: 26)
        .foregroundStyle(.white.opacity(0.85))
      Text(kind.rawValue)
      Spacer()
      InputButton(s: s, kind: kind) {
        HStack(spacing: 5) {
          Text(name.isEmpty ? "None" : name).lineLimit(1).truncationMode(.middle)
          Image(systemName: "chevron.up.chevron.down").font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(.white.opacity(0.65))
        }.font(.system(size: 12, weight: .semibold)).padding(.horizontal, 9).frame(minHeight: 22)
          .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 7))
          .contentShape(Rectangle())
      }.tip(tip)
    }.frame(height: 30)
  }
  private func shortcut(
    _ mode: CaptureMode, label: String?, learning: Bool,
    _ learn: @escaping () -> Void
  ) -> some View {
    let title = mode.rawValue
    // It is nothing to start with. It joins what is being recorded.
    let adds = mode == .magic && label != nil
    return HStack(spacing: 9) {
      ModeIcon(mode: mode, size: 17).frame(width: 26).foregroundStyle(.white.opacity(0.85))
      Text(title)
      Spacer()
      Button(action: learn) {
        Text(learning ? "Press keys…" : label.map { adds ? "+ " + $0 : $0 } ?? "Off").font(.system(size: 12, weight: .semibold))
          .lineLimit(1).padding(.horizontal, 9).frame(minWidth: 68, minHeight: 22)
          .background(.white.opacity(learning ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: 7))
          .contentShape(Rectangle())
      }.tip("Change the \(title) shortcut")
        .accessibilityLabel(
          adds
            ? "\(title) shortcut, add \(s.highlightShortcut?.spoken ?? "it") while recording. Change"
            : "\(title) shortcut, \(label ?? "off"). Change")
    }.frame(height: 30)
  }
  private var choices: some View {
    let chosen = s.library.preferences.snapPaste ?? .off
    return HStack(spacing: 0) {
      ForEach(SnapPaste.allCases, id: \.self) { choice in
        let name = choice == .off ? "Off" : choice == .snap ? "Snap" : "Path"
        Button {
          s.library.preferences.snapPaste = choice
          s.save()
        } label: {
          Text(name).font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white.opacity(choice == chosen ? 1 : 0.65))
            .padding(.horizontal, 9).frame(height: 20)
            .background(choice == chosen ? .white.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }.tip(
          choice == .off
            ? "Only copy it" : choice == .snap ? "Paste the snap itself" : "Paste where the file is"
        ).accessibilityLabel("Paste a snap: \(name)")
          .accessibilityAddTraits(choice == chosen ? .isSelected : [])
      }
    }.padding(2).background(night, in: RoundedRectangle(cornerRadius: 8))
  }
}
