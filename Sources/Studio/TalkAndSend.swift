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
      guard !self.pressShortcuts.values.contains(chord), chord != self.chosenJobKeys,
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
  /// The next press of a mouse button that is not left or right becomes Talk and send's.
  func learnSendButton() {
    guard keysReady, phase == .idle else {
      message = "Enable Accessibility and keyboard access before recording a shortcut."
      return
    }
    stopLearning()
    buttonLearning = true
    keys.learnButton = { [weak self] button in
      guard let self else { return }
      self.buttonLearning = false
      self.setSendButton(button)
    }
  }
  func setSendButton(_ button: MouseButton?) {
    stopLearning()
    library.preferences.sendButton = button
    updateAgentKey()
    save()
  }
  /// Starts a hands-free take, or finishes the one that runs, however it was started.
  func talkAndSend() {
    if cancelling { return draftAndBegin(locked: true) }
    if asking { return submitTransform() }
    switch phase {
    case .idle, .transcribing, .cleaning:
      recordingLocked = true
      begin()
    case .recording, .paused:
      finishAndSend()
    }
  }
  private func finishAndSend(press: Bool = true) {
    // A prompt with pictures is pasted, and never sent for you.
    let wanted = press && !hasCaptures && (library.preferences.sendReturn ?? true)
    if wanted { _ = releaseNoteKeyboard() }
    finish(returnTo: wanted ? destinationProvider() : nil)
  }
  /// Letting go sooner than this is a tap.
  static let sendTap = 0.4
  /// The keys came up. After a hold that ends the take the press began. A tap leaves it
  /// hands-free. `held` is nil when the release was missed: the words are kept, not sent.
  func sendKeysUp(after held: Double?, started: Bool) {
    // Times only, to see whether a mouse button holds its keys or just taps them.
    log(.sendKey, seconds: held, outcome: held.map { $0 >= Self.sendTap ? "hold" : "tap" } ?? "lost")
    guard started, held.map({ $0 >= Self.sendTap }) ?? true else { return }
    // Let go while an earlier take or paste was in the way: nothing should start afterwards.
    if phase != .recording, phase != .paused { afterPaste = nil }
    guard phase == .recording || phase == .paused, !cancelling else { return }
    finishAndSend(press: held != nil)
  }
  /// Called once the words are in. Waits for the shortcut's keys to be up first.
  func pressReturn(after result: DeliveryResult, into box: Destination, finishedAt: Destination) async {
    guard case .inserted = result else { return }
    await keysReleased()
    _ = releaseNoteKeyboard()
    // Web editors take in a paste a moment after they show it.
    try? await Task.sleep(nanoseconds: 60_000_000)
    let sent = await DeliveryQueue.run(on: deliveries) {
      box.pressReturn(after: result, finishedAt: finishedAt)
    }
    guard sent else { return }
    // What was sent cannot be taken back.
    forgetUndo()
    if phase == .idle {
      toast("Sent", "paperplane")
      receiptUntil = uptime + 0.95
    }
  }
}
