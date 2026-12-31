import DictationCore
import Foundation

/// The Snap and record shortcuts, and what Magic Capture does when it is let go.
extension Studio {
  /// Nil when off, or when another shortcut has both the chosen keys and the usual ones.
  var snapShortcut: BindingKey? { pressShortcuts[.snap] }
  var pressShortcuts: [PressShortcut: BindingKey] {
    guard library.preferences.snapOff != true else { return [:] }
    var chosen = [PressShortcut: BindingKey]()
    for press in PressShortcut.allCases { chosen[press] = library.preferences[keysOf: press] }
    return PressShortcut.resolve(chosen: chosen, bindings: keys.bindings, agent: agentShortcut)
  }
  /// The keys the person picked, while they are in use. Others may not take them.
  func chosenKeys(_ press: PressShortcut) -> BindingKey? {
    let own = library.preferences[keysOf: press]
    return own == pressShortcuts[press] ? own : nil
  }
  /// What to say when `chord` would take keys the person picked for one of these.
  func pressClash(_ chord: BindingKey, _ bindings: [Action: BindingKey], agent: BindingKey?)
    -> String?
  {
    for press in PressShortcut.allCases {
      if let own = chosenKeys(press), !SnapShortcut.isFree(own, bindings, agent: agent) {
        return "\(chord.label) overlaps \(press.title)'s \(own.label). Choose different keys."
      }
    }
    if let own = chosenSendKeys, !SnapShortcut.isFree(own, bindings, agent: agent) {
      return "\(chord.label) overlaps \(Self.sendTitle)'s \(own.label). Choose different keys."
    }
    if let own = chosenJobKeys, !JobShortcut.isFree(own, bindings, agent: agent) {
      return "\(chord.label) overlaps \(own.label), which turns jobs on. Choose different keys."
    }
    if let own = chosenHighlightKey, !HighlightShortcut.isFree(own, bindings) {
      return "\(chord.label) overlaps \(own.label), which highlights. Choose different keys."
    }
    return nil
  }
  /// What to say when one of these had keys before and now has none.
  func lostKeys(since before: [PressShortcut: BindingKey]) -> String? {
    let now = pressShortcuts
    return PressShortcut.allCases.first { before[$0] != nil && now[$0] == nil }.map(Self.needsKeys)
  }
  static func needsKeys(_ press: PressShortcut) -> String {
    "\(press.title) needs its own keys now. Choose them below."
  }
  static var snapNeedsKeys: String { needsKeys(.snap) }
  var learningSnap: Bool { learningPress == .snap }
  func takesJobKeys(_ chord: BindingKey) -> Bool {
    guard let own = chosenJobKeys else { return false }
    return own == chord || (own.key == nil && JobShortcut.lock(for: own) == chord)
  }
  func learnSnap() { learnPress(.snap) }
  func learnPress(_ press: PressShortcut) {
    guard keysReady, phase == .idle else {
      message = "Enable Accessibility and keyboard access before recording a shortcut."
      return
    }
    stopLearning()
    learningPress = press
    keys.learn = { [weak self] chord in
      guard let self else { return }
      self.learningPress = nil
      guard chord != .escape else { return }
      guard chord.key != nil else {
        self.message = "Add a letter or number to the modifiers."
        return
      }
      let taken =
        PressShortcut.allCases.contains { $0 != press && self.chosenKeys($0) == chord }
        || self.chosenSendKeys == chord || self.takesJobKeys(chord)
      guard !taken, SnapShortcut.isFree(chord, self.keys.bindings, agent: self.agentShortcut) else {
        self.message =
          chord.mods == 0
          ? "Include a modifier so ordinary typing stays available."
          : "\(chord.label) overlaps another shortcut. Choose different keys for \(press.title)."
        return
      }
      var before = self.pressShortcuts
      let sending = self.sendShortcut
      before[press] = nil
      self.library.preferences[keysOf: press] = chord
      self.library.preferences.snapOff = nil
      self.updateAgentKey()
      if let lost = self.lostKeys(since: before) ?? self.lostSendKeys(since: sending) {
        self.message = lost
      }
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
    guard magicPastes, !wanted, setup == nil, !tourShowing, let shelf, shelf.unheard == nil, !shelf.missed,
      !shelf.lost
    else { return }
    pasteShelf(orOpen: true)
  }
  /// The wand while recording: finish, and open the prompt for editing instead of pasting.
  func addToMagic() {
    guard hasCaptures, !cancelling, phase == .recording || phase == .paused else { return }
    keepsPrompt = true
    finish()
  }
}

extension PressShortcut {
  /// The name people read.
  var title: String {
    switch self {
    case .snap: return "Take a picture"
    case .record: return "Record the screen"
    case .recordFace: return "Record with your face"
    case .preview: return "Recording preview"
    }
  }
}
extension Preferences {
  /// The keys the person picked. Nil uses the standard ones.
  subscript(keysOf press: PressShortcut) -> BindingKey? {
    get {
      switch press {
      case .snap: return snapBinding
      case .record: return recordBinding
      case .recordFace: return recordFaceBinding
      case .preview: return previewBinding
      }
    }
    set {
      switch press {
      case .snap: snapBinding = newValue
      case .record: recordBinding = newValue
      case .recordFace: recordFaceBinding = newValue
      case .preview: previewBinding = newValue
      }
    }
  }
}
