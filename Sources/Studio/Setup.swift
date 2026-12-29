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
    let rest = SetupStep.allCases.dropFirst(i + 1).filter { $0 != .agent || highlightShortcut != nil }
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
  private static let width: CGFloat = 540
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 9) {
        BrandMark(height: 17)
        Text(BrandMark.name).font(.heading)
        Spacer()
        Text("Step \(place + 1) of \(steps.count)").foregroundStyle(muted)
      }.frame(width: Self.width).accessibilityElement(children: .combine)
      Spacer(minLength: 18)
      VStack(alignment: .leading, spacing: 24) {
        switch step {
        case .permissions: permissions
        case .dictate: dictate
        case .agent: agent
        }
      }.frame(width: Self.width, alignment: .leading)
      Spacer(minLength: 18)
      footer
    }.padding(.horizontal, 30).padding(.vertical, 26).frame(maxWidth: .infinity, maxHeight: .infinity)
      .foregroundStyle(ink).font(.words).background(paper)
  }
  private var step: SetupStep { s.setup ?? .agent }
  /// The last one is only there while there is a key to highlight with.
  private var steps: [SetupStep] { SetupStep.allCases.filter { $0 != .agent || s.highlightShortcut != nil || $0 == step } }
  private var place: Int { steps.firstIndex(of: step) ?? 0 }
  private func heading(_ title: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.system(size: 32, weight: .semibold)).tracking(-0.7)
        .accessibilityAddTraits(.isHeader)
      Text(detail).font(.system(size: 15)).lineSpacing(4).foregroundStyle(muted)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
  private func allow(_ icon: String, _ name: String, _ reason: String, _ on: Bool, _ main: Bool) -> some View {
    HStack(spacing: 14) {
      Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(on ? liveGreen : muted)
        .frame(width: 36, height: 36).background(raised, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text(name).fontWeight(.semibold)
        Text(reason).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 8)
      if on {
        Label("Allowed", systemImage: "checkmark").fontWeight(.medium).foregroundStyle(liveGreen)
      } else {
        Button("Allow") { s.permissions(name) }.buttonStyle(LookButton(kind: main ? .main : .quiet))
      }
    }.padding(16)
  }
  /// The keys light up while they are held.
  private func keys(_ chord: BindingKey) -> some View {
    HStack(spacing: 8) {
      ForEach([(1, "⌃", "control"), (2, "⌥", "option"), (4, "⇧", "shift"), (8, "⌘", "command"),
        (16, "fn", "fn")].filter { chord.mods & $0.0 != 0 }, id: \.0) { bit, symbol, name in
        let down = s.heldModifiers & bit != 0
        VStack(spacing: 4) {
          Text(symbol).font(.system(size: 21, weight: .medium))
          Text(name).font(.system(size: 11)).foregroundStyle(down ? onPale : muted)
        }.frame(width: 72, height: 60).foregroundStyle(down ? onPale : ink)
          .background(down ? pale : raised, in: RoundedRectangle(cornerRadius: 11))
          .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(strongRule))
      }
      if let label = Self.plainKey(chord) {
        Text(label).font(.system(size: 21, weight: .medium)).padding(.horizontal, 16)
          .frame(minWidth: 60, minHeight: 60).background(raised, in: RoundedRectangle(cornerRadius: 11))
          .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(strongRule))
      }
    }.accessibilityElement(children: .ignore).accessibilityLabel(chord.label)
  }
  /// The key itself, without the held ones that are already drawn.
  static func plainKey(_ chord: BindingKey) -> String? {
    chord.key.map { BindingKey(0, $0).label }
  }
  private func trial(_ chord: BindingKey?, then second: BindingKey? = nil) -> some View {
    HStack(spacing: 12) {
      if let chord { keys(chord) }
      if let second {
        Text("then").foregroundStyle(muted)
        keys(second)
      }
      Spacer(minLength: 0)
      if !status.isEmpty {
        HStack(spacing: 8) {
          Dot(s.phase == .idle && !(s.ready && !s.warming) ? amber : liveGreen)
          Text(status).fontWeight(.medium)
        }.accessibilityElement(children: .combine)
      }
    }.padding(16)
  }

  private var permissions: some View {
    Group {
      heading(
        "Capture it instead of typing it",
        "OpenCapture turns what you say into text on this Mac, and keeps what you circle, snap and film. No account, and nothing is uploaded.")
      let hears = s.mic, types = s.access && s.keysReady
      VStack(spacing: 0) {
        allow("mic", "Microphone", "To hear you.", hears, true)
        Hairline()
        allow("keyboard", "Accessibility", "To notice your shortcut and paste the words.", types, hears)
      }.onCard()
    }
  }
  private var dictate: some View {
    let chord = s.keys.bindings[.toggle] ?? BindingKey(10)
    return Group {
      heading(
        s.keys.usesHold ? "Hold, talk, let go" : "Tap, talk, tap again",
        "Try it now. Say anything. In other apps, the words land where your cursor is.")
      VStack(spacing: 0) {
        trial(chord)
        Hairline()
        Text(s.practiceText.isEmpty ? "Your words appear here." : s.practiceText).font(.system(size: 15))
          .lineSpacing(4).foregroundStyle(s.practiceText.isEmpty ? dim : ink)
          .frame(maxWidth: .infinity, minHeight: 64, alignment: .topLeading).textSelection(.enabled)
          .padding(16)
      }.onCard()
    }
  }
  private var status: String {
    if s.warming { return "Getting ready…" }
    if !s.ready { return "Models need attention" }
    switch s.phase {
    case .recording, .paused: return "Listening"
    case .transcribing, .cleaning: return "Writing"
    case .idle:
      if s.shelf != nil { return "That’s it" }
      return s.practiceText.isEmpty ? "" : step == .agent ? "Now circle something too" : "That’s it"
    }
  }
  private var agent: some View {
    Group {
      heading(
        "Show an AI what you mean",
        (s.keys.usesHold ? "Hold the first keys and talk. " : "Tap the first keys and talk. ")
          + "Then hold \(s.highlightShortcut?.label ?? "the highlight key") as well, and circle things with your pointer. No clicking. "
          + (s.magicPastes
            ? "When you finish, your words and pictures are pasted where your cursor is. With no text box, they wait above the Dock."
            : "When you finish, your words and pictures wait above the Dock."))
      VStack(alignment: .leading, spacing: 0) {
        trial(s.keys.bindings[.toggle], then: s.highlightShortcut)
        Hairline()
        if s.screen {
          HStack(spacing: 18) {
            Image(systemName: "cup.and.saucer.fill").font(.system(size: 38)).foregroundStyle(onPale)
              .frame(width: 116, height: 74).background(pale, in: RoundedRectangle(cornerRadius: 11))
              .accessibilityLabel("A cup")
            Text("Try it: circle the cup and say “make this bigger”.").font(.system(size: 15)).lineSpacing(4)
              .fixedSize(horizontal: false, vertical: true)
          }.padding(16)
        } else {
          allow(
            "rectangle.dashed", "Screen Recording",
            "For what you circle, and for pictures and videos of the screen.", false, true)
          Text("macOS may reopen OpenCapture. You will come back to this step.").font(.small)
            .foregroundStyle(muted).padding(.leading, 66).padding(.trailing, 16).padding(.top, -6)
            .padding(.bottom, 16)
        }
      }.onCard()
      (Text("It works in Claude, ChatGPT and coding agents. ")
        + Text(s.pasteLabel).fontWeight(.semibold).foregroundStyle(ink)
        + Text(" pastes a prompt that is waiting.")).foregroundStyle(muted).lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
  private var footer: some View {
    HStack(spacing: 10) {
      HStack(spacing: 6) {
        ForEach(Array(steps.enumerated()), id: \.element) { index, _ in
          Capsule().fill(index <= place ? pale : raised).frame(width: 26, height: 4)
        }
      }.accessibilityHidden(true)
      Spacer()
      switch step {
      case .permissions:
        Button("Later") { s.endSetup() }.buttonStyle(.plainText)
        next("Continue", s.mic && s.keysReady) { s.nextSetupStep() }.disabled(!s.mic || !s.keysReady)
      case .dictate: next("Continue", true) { s.nextSetupStep() }
      case .agent: next(s.screen || s.shelf != nil ? "Done" : "Not now", s.screen || s.shelf != nil) { s.endSetup() }
      }
    }.frame(width: Self.width)
  }
  /// Light when it is what comes next, quiet while something on the page comes first.
  private func next(_ title: String, _ ready: Bool, _ action: @escaping () -> Void) -> some View {
    Button(title, action: action).buttonStyle(LookButton(kind: ready ? .main : .quiet))
      .keyboardShortcut(.defaultAction)
  }
}
