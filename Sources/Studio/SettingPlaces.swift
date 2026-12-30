import Foundation

/// The parts of Settings, in the order they are listed.
enum SettingsSection: String, CaseIterable, Identifiable {
  case general = "General", shortcuts = "Shortcuts"
  case words = "Words", magic = "Highlight", snap = "Screen Snap"
  case models = "Models", profiles = "Profiles", storage = "Storage"
  var id: String { rawValue }
  static let groups: [(name: String, sections: [SettingsSection])] = [
    ("App", [.general, .shortcuts]), ("Captures", [.words, .magic, .snap]),
    ("On this Mac", [.models, .profiles, .storage]),
  ]
  var icon: String {
    switch self {
    case .general: return "gearshape"
    case .shortcuts: return "keyboard"
    case .words: return "mic"
    case .magic: return "lasso"
    case .snap: return "viewfinder"
    case .models: return "cpu"
    case .profiles: return "macwindow"
    case .storage: return "internaldrive"
    }
  }
  /// What is said and what is seen have their own drawings, used in place of the symbol.
  var mode: CaptureMode? { self == .words ? .speech : self == .snap ? .snap : nil }
  var detail: String {
    switch self {
    case .general: return "How OpenCapture looks, and what it may use on your Mac."
    case .shortcuts: return "Click the keys next to an action, then press the new ones."
    case .words: return "How your dictation is cleaned up and what is kept."
    case .magic: return "Circle things while you record, for an AI agent or in a video."
    case .snap: return "Pictures and videos of the screen, and where they go."
    case .models: return "Everything runs on this Mac. Only a download uses the internet."
    case .profiles: return "A different writing style for each app."
    case .storage: return "How much space everything takes, how long captures stay, and what you can delete."
    }
  }
}

/// One setting, so search can find it. The titles are the ones people read on the page.
struct SettingPlace: Identifiable {
  let title: String, section: SettingsSection
  /// What else people would type.
  var words = ""
  var id: String { section.rawValue + "/" + title }
  static let all: [SettingPlace] = [
    .init(title: "Microphone to use", section: .general, words: "sound input device mic headset choose change"),
    .init(title: "Microphone", section: .general, words: "permission allow enable"),
    .init(title: "Accessibility", section: .general, words: "permission allow enable paste insert"),
    .init(title: "Keyboard", section: .general, words: "permission shortcuts do not work"),
    .init(title: "Screen Recording", section: .general, words: "permission pictures snaps"),
    .init(title: "Appearance", section: .general, words: "dark light mode theme look color"),
    .init(title: "Show menu bar icon", section: .general, words: "tray hide"),
    .init(title: "Time to undo", section: .general, words: "undo window seconds take back"),
    .init(title: "Show me how it works", section: .general, words: "tour tutorial setup practice"),
    .init(title: "What's new", section: .general, words: "changelog release notes version update changes"),
    .init(title: "Activation", section: .shortcuts, words: "hold to talk tap to toggle"),
    .init(title: "Record / finish", section: .shortcuts, words: "keys dictate speak hotkey"),
    .init(title: "Lock hands-free", section: .shortcuts, words: "keys hotkey"),
    .init(title: "Pause / resume", section: .shortcuts, words: "keys hotkey"),
    .init(title: "Cancel", section: .shortcuts, words: "keys escape hotkey"),
    .init(title: "Paste Back", section: .shortcuts, words: "keys hotkey last transcript prompt"),
    .init(title: "Talk and send", section: .shortcuts, words: "keys hotkey mouse button logitech"),
    .init(title: "Talk and send button", section: .shortcuts, words: "mouse button logitech click hold"),
    .init(title: "Press Return after pasting", section: .shortcuts, words: "enter submit send"),
    .init(title: "Highlight", section: .shortcuts, words: "keys hotkey circle shift control"),
    .init(title: "Take a picture", section: .shortcuts, words: "keys hotkey screenshot snap area window"),
    .init(title: "Record the screen", section: .shortcuts, words: "keys hotkey video screen recording"),
    .init(title: "Record with your face", section: .shortcuts, words: "keys hotkey video camera"),
    .init(title: "Recording preview", section: .shortcuts, words: "keys hotkey video live picture hide show"),
    .init(
      title: Studio.agentTitle, section: .shortcuts, words: "keys hotkey agent magic capture"),
    .init(title: "Restore default shortcuts", section: .shortcuts, words: "reset keys"),
    .init(title: "Cleanup", section: .words, words: "verbatim light polished grammar filler"),
    .init(title: "Keep the sound of dictations", section: .words, words: "retain audio recording wav"),
    .init(title: "Hold to highlight", section: .magic, words: "keys shortcut hotkey circle magic capture"),
    .init(title: "Pictures arrive as", section: .magic, words: "paste images photos links paths files attach"),
    .init(title: "Show the key under the pointer", section: .magic, words: "note hint hide mouse"),
    .init(title: "Show the sound wave under the pointer", section: .magic, words: "recording mark red dot microphone heard mouse"),
    .init(title: "Paste when I let go", section: .magic, words: "prompt automatic"),
    .init(title: "Keep Magic Captures in the Drive", section: .magic, words: "delete 24 hours forget"),
    .init(title: "Screen Snap", section: .snap, words: "screenshot picture video on off"),
    .init(title: "Take a picture", section: .snap, words: "keys shortcut hotkey screenshot snap area window"),
    .init(title: "Record the screen", section: .snap, words: "keys shortcut hotkey video"),
    .init(title: "Record with your face", section: .snap, words: "keys shortcut hotkey camera video"),
    .init(title: "Recording preview", section: .snap, words: "keys shortcut hotkey live picture video hide show"),
    .init(title: "Paste a snap by itself", section: .snap, words: "path automatic"),
    .init(
      title: "Glow around what is recorded", section: .snap,
      words: "red border frame line edge light video recording hide show"),
    .init(title: "Record my voice in videos", section: .snap, words: "sound microphone"),
    .init(
      title: "Keep what you pointed at and said", section: .snap,
      words: "video pointer mouse clicks words transcript text privacy"),
    .init(title: "Show my face in videos", section: .snap, words: "camera webcam bubble"),
    .init(title: "Camera to use", section: .snap, words: "webcam device face choose change"),
    .init(title: "Show snaps under the camera", section: .snap, words: "notch shelf"),
    .init(title: "Drop the shelf after a recording", section: .snap, words: "notch saved pictures"),
    .init(title: "Pictures are saved in", section: .snap, words: "folder location change"),
    .init(title: "Videos are saved in", section: .snap, words: "folder location change"),
    .init(title: "Cleanup model", section: .models, words: "download gemma qwen utter transform"),
    .init(title: "Speech recognition", section: .models, words: "parakeet languages"),
    .init(title: "Apply formatting by destination app", section: .profiles, words: "style email code notes"),
    .init(title: "Local storage", section: .storage, words: "disk space size delete"),
    .init(title: "Keep local diagnostic logs", section: .storage, words: "privacy errors"),
    .init(title: "Keep the newest", section: .storage, words: "clearing trash old captures limit pinned"),
    .init(title: "For at most", section: .storage, words: "clearing trash old captures days expire"),
  ]
  static func find(_ words: [String]) -> [SettingPlace] {
    guard !words.isEmpty else { return [] }
    return all.filter { place in
      let text = [place.title, place.section.rawValue, place.words].joined(separator: " ")
      return words.allSatisfy { text.localizedCaseInsensitiveContains($0) }
    }
  }
}
