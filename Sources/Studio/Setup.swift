import AppKit
import DictationCore
import SwiftUI

/// Three short steps. People who already dictate see only the last one, once.
enum SetupStep: String, CaseIterable {
  case permissions, dictate, agent
  static func first(returning: Bool, done: Bool, saved: String?) -> SetupStep? {
    if done { return nil }
    if let saved, let step = SetupStep(rawValue: saved) { return step }
    return returning ? .agent : .permissions
  }
}
extension Studio {
  static let setupDone = "setupDone", setupStep = "setupStep"
  func startSetup(returning: Bool) {
    let step = SetupStep.first(
      returning: returning, done: defaults.bool(forKey: Self.setupDone),
      saved: defaults.string(forKey: Self.setupStep))
    if let step { showSetup(step) }
  }
  func replaySetup() { showSetup(mic && keysReady ? .dictate : .permissions) }
  /// Saved at every step, because macOS can reopen the app after an approval.
  func showSetup(_ step: SetupStep) {
    stopLearning()
    practiceText = ""
    setup = step
    defaults.set(step.rawValue, forKey: Self.setupStep)
    defaults.set(false, forKey: Self.setupDone)
    keys.onModifiers = { [weak self] in self?.heldModifiers = $0 }
  }
  func nextSetupStep() {
    guard let setup, let i = SetupStep.allCases.firstIndex(of: setup) else { return }
    let rest = SetupStep.allCases.dropFirst(i + 1).filter { $0 != .agent || agentShortcut != nil }
    if let next = rest.first { showSetup(next) } else { endSetup() }
  }
  func endSetup() {
    // A practice prompt must not wait there and take over Paste Back.
    if practicedPrompt, phase == .idle, !pasting {
      clearShelf()
      shelf = waitingShelf
      onHUD(true)
    } else if let waitingShelf {
      pastedShelf = waitingShelf
    }
    waitingShelf = nil
    practicedPrompt = false
    setup = nil
    practiceText = ""
    heldModifiers = 0
    keys.onModifiers = nil
    defaults.set(true, forKey: Self.setupDone)
    defaults.removeObject(forKey: Self.setupStep)
  }
}

struct SetupView: View {
  @ObservedObject var s: Studio
  var body: some View {
    VStack(spacing: 0) {
      Spacer(minLength: 20)
      VStack(alignment: .leading, spacing: 22) {
        BrandMark()
        switch s.setup ?? .agent {
        case .permissions: permissions
        case .dictate: dictate
        case .agent: agent
        }
      }.frame(width: 520, alignment: .leading)
      Spacer(minLength: 20)
      footer
    }.padding(30).frame(maxWidth: .infinity, maxHeight: .infinity).background(paper)
  }
  private func heading(_ title: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.system(size: 34, design: .serif))
      Text(detail).font(.system(size: 15)).foregroundStyle(muted)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
  private func card<T: View>(@ViewBuilder _ content: () -> T) -> some View {
    VStack(alignment: .leading, spacing: 14) { content() }.padding(18)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.white.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(rule))
  }
  private func allow(_ name: String, _ reason: String, _ on: Bool) -> some View {
    HStack {
      VStack(alignment: .leading, spacing: 3) {
        Text(name).fontWeight(.medium)
        Text(reason).font(.callout).foregroundStyle(muted)
      }
      Spacer()
      if on {
        Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(ink)
      } else {
        Button("Allow") { s.permissions(name) }
      }
    }
  }
  /// The keys light up while they are held.
  private func keys(_ chord: BindingKey) -> some View {
    HStack(spacing: 8) {
      ForEach([(1, "⌃", "control"), (2, "⌥", "option"), (4, "⇧", "shift"), (8, "⌘", "command"),
        (16, "fn", "fn")].filter { chord.mods & $0.0 != 0 }, id: \.0) { bit, symbol, name in
        let down = s.heldModifiers & bit != 0
        VStack(spacing: 4) {
          Text(symbol).font(.system(size: 22, weight: .medium))
          Text(name).font(.system(size: 10))
        }.frame(width: 70, height: 58)
          .foregroundStyle(down ? .white : ink)
          .background(down ? ink : .white, in: RoundedRectangle(cornerRadius: 9))
          .overlay(RoundedRectangle(cornerRadius: 9).stroke(rule))
      }
      if chord.key != nil { Text(chord.label).font(.system(size: 22, weight: .medium)) }
    }.accessibilityElement(children: .ignore).accessibilityLabel(chord.label)
  }

  private var permissions: some View {
    Group {
      heading(
        "Talk instead of typing",
        "OpenSpeech turns your voice into text on this Mac. No account, and nothing you say is uploaded.")
      card {
        allow("Microphone", "To hear you.", s.mic)
        Divider()
        allow("Accessibility", "To notice your shortcut and paste the words.", s.access && s.keysReady)
      }
    }
  }
  private var dictate: some View {
    let chord = s.keys.bindings[.toggle] ?? BindingKey(10)
    return Group {
      heading(
        s.keys.usesHold ? "Hold, talk, let go" : "Tap, talk, tap again",
        "Try it now. Say anything. In other apps, the words land where your cursor is.")
      card {
        HStack(alignment: .center) {
          keys(chord)
          Spacer()
          Text(status).font(.callout).foregroundStyle(muted)
        }
        Divider()
        Text(s.practiceText.isEmpty ? "Your words appear here." : s.practiceText)
          .foregroundStyle(s.practiceText.isEmpty ? muted : ink)
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading).textSelection(.enabled)
      }
    }
  }
  private var status: String {
    if s.warming { return "Getting ready…" }
    if !s.ready { return "Models need attention" }
    switch s.phase {
    case .recording, .paused: return "Listening"
    case .transcribing, .cleaning: return "Writing"
    case .idle: return s.practiceText.isEmpty && s.shelf == nil ? "" : "That's it"
    }
  }
  private var agent: some View {
    Group {
      heading(
        "Show an AI what you mean",
        "Hold these keys, talk, and circle things with your pointer. No clicking. "
          + (s.magicPastes
            ? "Let go, and your words and pictures are pasted where your cursor is. With no text box, they wait above the Dock."
            : "Let go, and your words and pictures wait above the Dock."))
      card {
        HStack(alignment: .center) {
          if let chord = s.agentShortcut { keys(chord) }
          Spacer()
          Text(status).font(.callout).foregroundStyle(muted)
        }
        Divider()
        if s.screen {
          HStack(spacing: 18) {
            Image(systemName: "cup.and.saucer.fill").font(.system(size: 40)).foregroundStyle(ink)
              .frame(width: 110, height: 70)
              .background(liveGreen.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            Text("Try it: circle the cup and say “make this bigger”.")
          }
        } else {
          allow(
            "Screen Recording", "For what you circle in Magic Capture and the snaps you take.", false)
          Text("macOS may reopen OpenSpeech. You will come back to this step.")
            .font(.caption).foregroundStyle(muted)
        }
      }
      (Text("It works in Claude, ChatGPT and coding agents. ")
        + Text(s.pasteLabel).bold() + Text(" pastes a prompt that is waiting.")).foregroundStyle(muted)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
  private var footer: some View {
    HStack {
      let step = s.setup ?? .agent
      HStack(spacing: 6) {
        ForEach(SetupStep.allCases, id: \.self) {
          Circle().fill($0 == step ? ink : rule).frame(width: 7, height: 7)
        }
      }.accessibilityHidden(true)
      Spacer()
      switch step {
      case .permissions:
        Button("Later") { s.endSetup() }.buttonStyle(.link)
        Button("Continue") { s.nextSetupStep() }.keyboardShortcut(.defaultAction)
          .disabled(!s.mic || !s.keysReady)
      case .dictate:
        Button("Continue") { s.nextSetupStep() }.keyboardShortcut(.defaultAction)
      case .agent:
        Button(s.screen || s.shelf != nil ? "Done" : "Not now") { s.endSetup() }
          .keyboardShortcut(.defaultAction)
      }
    }.controlSize(.large).frame(width: 520)
  }
}
