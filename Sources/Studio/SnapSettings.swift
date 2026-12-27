import DictationCore

/// The Snap shortcut and what Magic Capture does when it is let go.
extension Studio {
  var snapShortcut: BindingKey? {
    library.preferences.snapOff == true ? nil : library.preferences.snapBinding ?? BindingKey(12, 19)
  }
  func learnSnap() {}
  func setSnap(_ on: Bool) {}
  var magicPastes: Bool { library.preferences.magicPaste ?? true }
}
