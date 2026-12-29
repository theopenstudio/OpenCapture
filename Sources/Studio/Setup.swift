import AppKit
import DictationCore
import SwiftUI

/// The page before the tour, for someone new: the two permissions everything needs.
enum SetupStep: String, CaseIterable {
  case permissions
}
extension Studio {
  static let setupDone = "setupDone", setupStep = "setupStep"
  /// At launch: the permissions page, the question about the tour, the tour where it was left,
  /// or nothing.
  func startSetup(returning: Bool) {
    switch TourLaunch.decide(
      returning: returning, setupDone: defaults.bool(forKey: Self.setupDone),
      savedSetup: defaults.string(forKey: Self.setupStep),
      tourDone: defaults.bool(forKey: Self.tourDone),
      savedStep: defaults.string(forKey: Self.tourStepKey))
    {
    case .nothing: break
    case .permissions: showSetup(.permissions)
    case .ask: askForTour()
    case .resume(let step): startTour(from: step)
    }
  }
  /// "Show me how it works", in Settings.
  func replaySetup() {
    if mic && access && keysReady { startTour() } else { showSetup(.permissions) }
  }
  /// Saved, because macOS can reopen the app after an approval.
  func showSetup(_ step: SetupStep) {
    stopLearning()
    setup = step
    defaults.set(step.rawValue, forKey: Self.setupStep)
    defaults.set(false, forKey: Self.setupDone)
  }
  /// On from the permissions to the tour.
  func nextSetupStep() {
    guard setup != nil else { return }
    endSetup()
    startTour()
  }
  func endSetup() {
    setup = nil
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
        Text(BrandMark.line).foregroundStyle(muted)
        Spacer()
      }.frame(width: Self.width).accessibilityElement(children: .combine)
      Spacer(minLength: 18)
      VStack(alignment: .leading, spacing: 24) { permissions }.frame(width: Self.width, alignment: .leading)
      Spacer(minLength: 18)
      footer
    }.padding(.horizontal, 30).padding(.vertical, 26).frame(maxWidth: .infinity, maxHeight: .infinity)
      .foregroundStyle(ink).font(.words).background(paper)
  }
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
  private var footer: some View {
    HStack(spacing: 10) {
      Spacer()
      Button("Later") { s.endSetup() }.buttonStyle(.plainText)
      let ready = s.mic && s.keysReady
      Button("Continue") { s.nextSetupStep() }.buttonStyle(LookButton(kind: ready ? .main : .quiet))
        .keyboardShortcut(.defaultAction).disabled(!ready)
    }.frame(width: Self.width)
  }
}
