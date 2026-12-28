import DictationCore
import Foundation

/// The Snap shortcut and what Magic Capture does when it is let go.
extension Studio {
  /// Nil when off, or when another shortcut has both the chosen keys and the usual ones.
  var snapShortcut: BindingKey? {
    let prefs = library.preferences
    if prefs.snapOff == true { return nil }
    return [prefs.snapBinding, SnapShortcut.standard].compactMap { $0 }.first {
      SnapShortcut.isFree($0, keys.bindings, agent: agentShortcut)
    }
  }
  /// The keys the person picked for Snap, while they are in use. Others may not take them.
  var chosenSnap: BindingKey? {
    let own = library.preferences.snapBinding
    return own == snapShortcut ? own : nil
  }
  static let snapNeedsKeys = "Screen Snap needs its own keys now. Choose them below."
  func learnSnap() {
    guard keysReady, phase == .idle else {
      message = "Enable Accessibility and keyboard access before recording a shortcut."
      return
    }
    stopLearning()
    learningSnap = true
    keys.learn = { [weak self] chord in
      guard let self else { return }
      self.learningSnap = false
      guard chord != .escape else { return }
      guard chord.key != nil else {
        self.message = "Add a letter or number to the modifiers."
        return
      }
      guard SnapShortcut.isFree(chord, self.keys.bindings, agent: self.agentShortcut) else {
        self.message =
          chord.mods == 0
          ? "Include a modifier so ordinary typing stays available."
          : "\(chord.label) overlaps another shortcut. Choose different keys for Screen Snap."
        return
      }
      self.library.preferences.snapBinding = chord
      self.library.preferences.snapOff = nil
      self.updateAgentKey()
      self.save()
    }
  }
  func setSnap(_ on: Bool) {
    stopLearning()
    library.preferences.snapOff = on ? nil : true
    updateAgentKey()
    save()
  }
  /// Nil goes back to the usual place.
  func setSnapFolder(_ url: URL?, for kind: Snap.Kind) {
    do {
      try snaps.choose(url, for: kind)
      dataRevision += 1
    } catch { message = "Couldn't keep that folder. " + error.localizedDescription }
  }
  var magicPastes: Bool { library.preferences.magicPaste ?? true }
  /// Letting go of Magic Capture pastes, unless the prompt needs a look first.
  /// With nowhere to paste, it opens and nothing is lost.
  func deliverPrompt() {
    let wanted = keepsPrompt
    keepsPrompt = false
    guard magicPastes, !wanted, setup == nil, let shelf, shelf.unheard == nil, !shelf.missed,
      !shelf.lost
    else { return }
    pasteShelf(orOpen: true)
  }
  /// The wand while recording: finish, and open the prompt for editing instead of pasting.
  func addToMagic() {
    guard agentTake, !cancelling, phase == .recording || phase == .paused else { return }
    keepsPrompt = true
    finish()
  }
}
