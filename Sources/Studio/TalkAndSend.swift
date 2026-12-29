import DictationCore

/// One shortcut, made for a mouse button: talk hands-free, then paste and press Return.
extension Studio {
  static let sendTitle = "Talk and send"
  var sendShortcut: BindingKey? {
    SendShortcut.resolve(
      chosen: library.preferences.sendBinding, bindings: keys.bindings, agent: agentShortcut,
      taken: Array(pressShortcuts.values))
  }
  /// The keys the person picked, while they are in use. Others may not take them.
  var chosenSendKeys: BindingKey? {
    let own = library.preferences.sendBinding
    return own == sendShortcut ? own : nil
  }
  func lostSendKeys(since before: BindingKey?) -> String? {
    before != nil && sendShortcut == nil
      ? "\(Self.sendTitle) needs its own keys now. Choose them below." : nil
  }
  func learnSend() {
    guard keysReady, phase == .idle else {
      message = "Enable Accessibility and keyboard access before recording a shortcut."
      return
    }
    stopLearning()
    sendLearning = true
    keys.learn = { [weak self] chord in
      guard let self else { return }
      self.sendLearning = false
      guard chord != .escape else { return }
      guard chord.key != nil else {
        self.message = "Add a letter or number to the modifiers."
        return
      }
      guard !self.pressShortcuts.values.contains(chord),
        SnapShortcut.isFree(chord, self.keys.bindings, agent: self.agentShortcut)
      else {
        self.message =
          chord.mods == 0
          ? "Include a modifier so ordinary typing stays available."
          : "\(chord.label) overlaps another shortcut. Choose different keys for \(Self.sendTitle)."
        return
      }
      self.library.preferences.sendBinding = chord
      self.updateAgentKey()
      self.save()
    }
  }
  /// Starts a hands-free take, or finishes the one that runs, however it was started.
  func talkAndSend() {
    if cancelling { return draftAndBegin(locked: true) }
    if asking { return submitTransform() }
    switch phase {
    case .idle:
      recordingLocked = true
      begin()
    case .recording, .paused:
      // A Magic Capture has its own endings, and its prompt is never sent for you.
      guard !agentTake else { return }
      finish(returnTo: (library.preferences.sendReturn ?? true) ? destinationProvider() : nil)
    case .transcribing, .cleaning: break
    }
  }
  /// Called once the words are in. Waits for the shortcut's keys to be up first.
  func pressReturn(after result: DeliveryResult, into box: Destination, finishedAt: Destination) {
    guard case .inserted = result else { return }
    Task {
      await keysReleased()
      // Web editors take in a paste a moment after they show it.
      try? await Task.sleep(nanoseconds: 60_000_000)
      guard box.pressReturn(after: result, finishedAt: finishedAt) else { return }
      // What was sent cannot be taken back.
      forgetUndo()
      if phase == .idle {
        toast("Sent", "paperplane")
        receiptUntil = uptime + 0.95
      }
    }
  }
}
