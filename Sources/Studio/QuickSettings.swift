import DictationCore
import SwiftUI

/// The few settings worth changing from the widget, in a box right above it.
struct QuickSettings: View {
  static let width: CGFloat = 268, height: CGFloat = 232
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
        }.help("Close settings").accessibilityLabel("Close settings")
      }.frame(height: 20).padding(.bottom, 4)
      shortcut(
        .speech, label: s.keys.bindings[.toggle]?.label, learning: s.learning == .toggle
      ) { s.learn(.toggle) }
      shortcut(.magic, label: s.agentShortcut?.label, learning: s.learningAgent) { s.learnAgent() }
      shortcut(.snap, label: s.snapShortcut?.label, learning: s.learningSnap) { s.learnSnap() }
      divider
      HStack(spacing: 8) {
        Text("Paste Magic Capture when I let go").lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
        pasteSwitch
      }.frame(height: 32)
      HStack {
        Text("Paste a snap")
        Spacer()
        choices
      }.frame(height: 30)
      divider
      Button("All settings…") {
        close()
        s.openFromWidget(.settings)
      }.font(.system(size: 12, weight: .semibold)).foregroundStyle(jade).frame(height: 22)
        .help("Open the settings window")
    }.font(.system(size: 12)).buttonStyle(.plain).padding(.horizontal, 14).padding(.top, 10)
      .frame(width: Self.width, height: Self.height, alignment: .top)
      .background(night, in: RoundedRectangle(cornerRadius: 16))
      .overlay(
        RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.18)).allowsHitTesting(false))
      .onExitCommand { close() }
  }
  /// Drawn here because a system switch looks off in a window that is not in front.
  private var pasteSwitch: some View {
    let on = s.magicPastes
    return Button {
      s.library.preferences.magicPaste = !on
      s.save()
    } label: {
      Capsule().fill(on ? Color(red: 0.31, green: 0.68, blue: 0.47) : .white.opacity(0.22))
        .frame(width: 32, height: 19)
        .overlay(alignment: on ? .trailing : .leading) {
          Circle().fill(.white).frame(width: 15, height: 15).padding(2)
        }.contentShape(Capsule())
    }.help("Paste the prompt as soon as you let go")
      .accessibilityLabel("Paste Magic Capture when I let go")
      .accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isToggle)
  }
  private func close() {
    s.stopLearning()
    s.showsQuickSettings = false
  }
  private var divider: some View {
    Rectangle().fill(.white.opacity(0.16)).frame(height: 1).padding(.vertical, 4)
  }
  private func shortcut(
    _ mode: CaptureMode, label: String?, learning: Bool, _ learn: @escaping () -> Void
  ) -> some View {
    HStack(spacing: 9) {
      ModeIcon(mode: mode, size: 17).foregroundStyle(jade)
      Text(mode.rawValue)
      Spacer()
      Button(action: learn) {
        Text(learning ? "Press keys…" : label ?? "Off").font(.system(size: 12, weight: .semibold))
          .lineLimit(1).padding(.horizontal, 9).frame(minWidth: 68, minHeight: 22)
          .background(.white.opacity(learning ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: 7))
          .contentShape(Rectangle())
      }.help("Change the \(mode.rawValue) shortcut")
        .accessibilityLabel("\(mode.rawValue) shortcut, \(label ?? "off"). Change")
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
            .foregroundStyle(choice == chosen ? night : .white.opacity(0.75))
            .padding(.horizontal, 9).frame(height: 20)
            .background(choice == chosen ? jade : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }.help(
          choice == .off
            ? "Only copy it" : choice == .snap ? "Paste the snap itself" : "Paste where the file is"
        ).accessibilityLabel("Paste a snap: \(name)")
          .accessibilityAddTraits(choice == chosen ? .isSelected : [])
      }
    }.padding(2).background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
  }
}
