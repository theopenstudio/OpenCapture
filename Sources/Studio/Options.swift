import AppKit
import DictationCore
import SwiftUI

/// Settings: its parts at the left, one of them at the right.
struct Options: View {
  @ObservedObject var s: Studio
  @ViewState var section: String
  @ViewState var search: String
  @ViewState private var appID = ""
  @ViewState private var profile = Profile.email
  /// The setting to scroll to after it was picked in the search.
  @ViewState private var wanted: String?
  let sections = SettingsSection.allCases.map(\.rawValue)
  static let column: CGFloat = 226
  init(
    s: Studio, section: String = SettingsSection.general.rawValue, search: String = "", wanted: String? = nil
  ) {
    self.s = s
    _section = ViewState(initialValue: section)
    _search = ViewState(initialValue: search)
    _wanted = ViewState(initialValue: wanted)
  }
  private var part: SettingsSection { SettingsSection(rawValue: section) ?? .general }
  private var preferences: Preferences { s.library.preferences }

  var body: some View {
    GeometryReader { box in
      HStack(spacing: 0) {
        list.frame(width: Self.column)
        Rectangle().fill(rule).frame(width: 1).accessibilityHidden(true)
        content(side: box.size.width < 900 ? 24 : 40)
      }
    }
    .onChange(of: section) { _, _ in s.stopLearning() }
    .onDisappear { s.stopLearning() }
    .onAppear { follow() }
    .onChange(of: s.openSection) { _, _ in follow() }
  }
  /// Search and "Take me there" can ask for a part, also while Settings is open.
  private func follow() {
    guard let asked = s.openSection else { return }
    if sections.contains(asked) { (section, search, wanted) = (asked, "", s.openSetting) }
    s.openSection = nil
    s.openSetting = nil
  }

  // MARK: The list at the left

  private var list: some View {
    let words = search.split(whereSeparator: \.isWhitespace).map(String.init)
    let found = SettingPlace.find(words)
    return VStack(alignment: .leading, spacing: 0) {
      SearchField(prompt: "Search settings", text: $search).padding(.horizontal, 12).padding(.top, 18)
        .onSubmit { if let first = found.first { open(first) } }
      ScrollView {
        VStack(alignment: .leading, spacing: 2) {
          if words.isEmpty {
            ForEach(SettingsSection.groups, id: \.name) { group in
              Text(group.name).font(.small).foregroundStyle(dim).padding(.leading, 10)
                .padding(.top, 16).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
              ForEach(group.sections) { item in
                SettingsLink(chosen: item == part) {
                  section = item.rawValue
                } label: {
                  Group {
                    if let mode = item.mode {
                      ModeIcon(mode: mode, size: 17, square: true)
                    } else {
                      Image(systemName: item.icon).font(.system(size: 13))
                    }
                  }.frame(width: 18)
                  Text(item.rawValue).font(.system(size: 13, weight: item == part ? .medium : .regular))
                }
              }
            }
          } else {
            if found.isEmpty {
              Text("Nothing found. Try other words.").font(.small).foregroundStyle(muted).padding(10)
            }
            ForEach(found) { place in
              SettingsLink(chosen: false) {
                open(place)
              } label: {
                VStack(alignment: .leading, spacing: 1) {
                  Text(place.title).font(.words).foregroundStyle(ink).multilineTextAlignment(.leading)
                  Text(place.section.rawValue).font(.system(size: 11.5)).foregroundStyle(dim)
                }.padding(.vertical, 6)
              }
            }
          }
        }.padding(.horizontal, 12).padding(.top, words.isEmpty ? 0 : 10).padding(.bottom, 16)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }
  private func open(_ place: SettingPlace) {
    section = place.section.rawValue
    wanted = place.title
  }

  // MARK: The part that is open

  private func content(side: CGFloat) -> some View {
    ScrollViewReader { scroll in
      ScrollView {
        VStack(alignment: .leading, spacing: 24) {
          VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
              Text(part.rawValue).font(.pageTitle).tracking(-0.3).accessibilityAddTraits(.isHeader)
              PageHelp(s: s)
            }
            Text(part.detail).font(.words).foregroundStyle(muted)
              .fixedSize(horizontal: false, vertical: true)
          }
          switch part {
          case .general: general
          case .shortcuts: shortcuts
          case .words: words
          case .magic: magic
          case .snap: snap
          case .models: models
          case .profiles: profiles
          case .storage: StoragePanel(s: s)
          }
        }.frame(maxWidth: 725, alignment: .leading)
          .padding(.horizontal, side).padding(.top, 26).padding(.bottom, 32)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      // Another part starts at its top.
      .id(part)
      .onChange(of: wanted, initial: true) { _, title in
        guard let title else { return }
        Task {
          // The other part has to be on the page first.
          try? await Task.sleep(nanoseconds: 80_000_000)
          scroll.scrollTo(title, anchor: .center)
          wanted = nil
        }
      }
    }.foregroundStyle(ink)
  }
  /// A setting that is saved as soon as it changes.
  private func saved<Value>(
    _ get: @escaping (Preferences) -> Value, _ set: @escaping (inout Preferences, Value) -> Void
  ) -> Binding<Value> {
    Binding(
      get: { get(s.library.preferences) },
      set: {
        set(&s.library.preferences, $0)
        s.save()
      })
  }

  // MARK: General

  @ViewBuilder private var general: some View {
    SettingGroup("Look") {
      SettingRow("Appearance", "Dark by default") {
        Choices(
          "Appearance", selection: saved({ $0.appearance ?? .dark }, { $0.appearance = $1 }),
          Appearance.allCases.map { ($0, $0.rawValue) })
      }
      SettingSwitch(
        "Show menu bar icon", "Your last captures, one click away",
        isOn: Binding(
          get: { s.showsMenuIcon },
          set: {
            s.library.preferences.showMenuBarIcon = $0
            s.save()
          }))
    }
    SettingGroup("Sound") {
      SettingRow("Microphone to use", "For dictation and videos. Also a right-click on the widget") {
        input(.microphone)
      }
    }
    SettingGroup("Permissions") {
      permission("Microphone", s.mic, "To hear you")
      permission("Accessibility", s.access, "To put words where your cursor is")
      permission("Keyboard", s.keysReady, s.access ? "To notice your shortcuts" : "Turns on with Accessibility")
      permission("Screen Recording", s.screen, "For pictures, videos and circles")
    }
    SettingGroup("After a paste") {
      SettingRow("Time to undo", "How long you can take back a paste") {
        let seconds = preferences.undoSeconds
        HStack(spacing: 10) {
          undoStep("minus", "Less time to undo", seconds - 1)
          Text(seconds == 1 ? "1 second" : "\(seconds) seconds").font(.words).monospacedDigit()
            .frame(minWidth: 72)
          undoStep("plus", "More time to undo", seconds + 1)
        }
      }
    }
    SettingGroup("Help") {
      SettingRow("Show me how it works", "A guided tour, about a minute and a half") {
        Button("Start") { s.replaySetup() }.buttonStyle(.quiet).disabled(!s.mayStartTour)
          .accessibilityLabel("Show me how it works")
      }
      SettingRow("What's new", "What changed in recent versions") {
        Button("Show") { s.showWhatsNew() }.buttonStyle(.quiet).accessibilityLabel("Show what's new")
      }
    }
  }
  private func input(_ kind: InputKind) -> some View {
    let name = s.inputName(kind)
    return InputButton(s: s, kind: kind) {
      HStack(spacing: 6) {
        Text(name.isEmpty ? "None" : name).lineLimit(1).truncationMode(.middle)
        Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
      }
    }.buttonStyle(.quiet).frame(maxWidth: 260, alignment: .trailing).onAppear { s.refreshInputs() }
  }
  private func undoStep(_ icon: String, _ name: String, _ value: Int) -> some View {
    Button {
      s.library.preferences.undoSeconds = value
      s.save()
    } label: {
      Image(systemName: icon).font(.system(size: 10, weight: .semibold)).frame(width: 8)
    }.buttonStyle(.look(.quiet, small: true)).disabled(!(0...30).contains(value))
      .help(name).accessibilityLabel(name)
  }
  private func permission(_ name: String, _ allowed: Bool, _ reason: String) -> some View {
    // A card has one light button: the first thing that is missing.
    let first = !s.mic ? "Microphone" : !s.access ? "Accessibility" : !s.keysReady ? "Keyboard" : "Screen Recording"
    return SettingRow(name, reason) {
      if allowed {
        SettingState("Allowed")
      } else {
        Text("Not allowed yet").font(.words).foregroundStyle(amber).lineLimit(1).fixedSize()
        Button("Allow") { s.permissions(name) }.buttonStyle(.look(name == first ? .main : .quiet))
          .accessibilityLabel("Allow \(name)")
      }
    }
  }

  // MARK: Shortcuts

  private static let actions: [Action: (title: String, detail: String)] = [
    .toggle: ("Record / finish", "Works in every app"),
    .lock: ("Lock hands-free", "During a hold, or to start without one"),
    .pause: ("Pause / resume", "Use the widget, or choose keys with a modifier"),
    .cancel: ("Cancel", "While it records or works. Esc always works"),
    .recall: ("Paste Back", "The waiting prompt or your last capture, including its pictures and videos"),
  ]
  @ViewBuilder private var shortcuts: some View {
    SettingGroup(
      "Recording",
      note: s.keys.usesHold
        ? "Hold to record and let go to insert. Press the lock keys during a hold to go hands-free, then tap the recording keys to finish."
        : "Tap the recording keys to start, and tap them again to finish."
    ) {
      SettingRow("Activation", "How the recording keys work") {
        Choices(
          "Activation",
          selection: Binding(
            get: { s.keys.usesHold },
            set: { v in
              s.keys.endLearn()
              s.keys.usesHold = v
              s.library.preferences.holdToTalk = v
              s.save()
            }), [(true, "Hold to talk"), (false, "Tap to toggle")]
        ).disabled(s.phase != .idle)
      }
    }
    SettingGroup("Keys") {
      ForEach(Action.allCases, id: \.self) { action in
        if let text = Self.actions[action] {
          SettingRow(text.title, text.detail) {
            KeyButton(name: text.title, keys: s.keys.bindings[action]?.label, learning: s.learning == action) {
              if s.learning == action { s.stopLearning() } else { s.learn(action) }
            }
          }
        }
      }
      SettingRow(Studio.sendTitle, "Press to start, press again to paste. Good on a mouse button") {
        KeyButton(name: Studio.sendTitle, keys: s.sendShortcut?.label, learning: s.sendLearning) {
          if s.sendLearning { s.stopLearning() } else { s.learnSend() }
        }
      }
      SettingRow("Talk and send button", "Click here, then press a mouse button. Not left or right") {
        if preferences.sendButton != nil {
          Button("Remove") { s.setSendButton(nil) }.buttonStyle(.quiet)
            .accessibilityLabel("Remove the mouse button")
        }
        KeyButton(
          name: "Talk and send button", keys: preferences.sendButton?.label, learning: s.buttonLearning
        ) {
          if s.buttonLearning { s.stopLearning() } else { s.learnSendButton() }
        }
      }
      if let helper = s.addOns?.helper {
        let lockKey = s.jobShortcut?.key == 49 ? "Return" : "Space"
        let action = helper.commandStream ? "Can act while you speak" : "Hold to speak"
        SettingRow(helper.name, helper.commandMode
          ? "\(action) · tap \(lockKey) while holding to lock · tap shortcut to finish"
          : "Press to turn it on or off", listed: false) {
          KeyButton(name: helper.name, keys: s.jobShortcut?.label, learning: s.jobLearning) {
            if s.jobLearning { s.stopLearning() } else { s.learnJob() }
          }
        }
      }
      SettingSwitch(
        "Press Return after pasting", "Only for Talk and send, and only once the words are in the box",
        isOn: saved({ $0.sendReturn ?? true }, { $0.sendReturn = $1 }))
      SettingRow("Highlight", "Hold it while you record. It types nothing: ⌃, ⌥, ⇧, ⌘ or fn") { highlightKey }
      SettingRow(
        "Take a picture",
        preferences.snapOff != true ? "Of an area, a window or the screen. While a video runs, of the whole display" : "Turned off under Screen Snap"
      ) { if preferences.snapOff != true { snapKeys } }
      if preferences.snapOff != true { recordRows }
      SettingRow(Studio.agentTitle, "A second hold for Speech. Add Space for hands-free") {
        if preferences.agentOff != true {
          Button("Turn off") { s.setAgentMode(false) }.buttonStyle(.quiet)
            .accessibilityLabel("Turn off " + Studio.agentTitle)
        }
        KeyButton(name: Studio.agentTitle, keys: s.agentShortcut?.label, learning: s.learningAgent) {
          if s.learningAgent { s.stopLearning() } else { s.learnAgent() }
        }
      }
    }
    SettingGroup("Start over") {
      SettingRow("Restore default shortcuts", "Also turns Screen Snap on") {
        Button("Restore") {
          s.stopLearning()
          s.keys.bindings = BindingKey.defaults
          s.library.preferences.bindings = BindingKey.defaults
          s.library.preferences.agentBinding = nil
          s.library.preferences.agentOff = nil
          s.library.preferences.highlightBinding = nil
          for press in PressShortcut.allCases { s.library.preferences[keysOf: press] = nil }
          s.library.preferences.snapOff = nil
          s.library.preferences.sendBinding = nil
          s.library.preferences.jobBinding = nil
          s.library.preferences.sendReturn = nil
          s.library.preferences.sendButton = nil
          s.updateAgentKey()
          s.save()
        }.buttonStyle(.quiet).accessibilityLabel("Restore default shortcuts")
      }
    }
  }
  private var highlightKey: some View {
    KeyButton(name: "Highlight", keys: s.highlightShortcut?.label, learning: s.learningHighlight) {
      if s.learningHighlight { s.stopLearning() } else { s.learnHighlight() }
    }
  }
  private var snapKeys: some View { pressKeys(.snap) }
  private func pressKeys(_ press: PressShortcut) -> some View {
    let learning = s.learningPress == press
    return KeyButton(name: press.title, keys: s.pressShortcuts[press]?.label, learning: learning) {
      if learning { s.stopLearning() } else { s.learnPress(press) }
    }
  }
  private var recordRows: some View {
    Group {
      SettingRow(PressShortcut.record.title, "Hold and let go to finish, or tap and press again. Space locks a hold") {
        pressKeys(.record)
      }
      SettingRow(PressShortcut.recordFace.title, "The same, with your face for that video") {
        pressKeys(.recordFace)
      }
      SettingRow(PressShortcut.preview.title, "Show or hide what is being recorded. Only while a video records") {
        pressKeys(.preview)
      }
    }
  }

  // MARK: Words

  @ViewBuilder private var words: some View {
    SettingGroup(
      "Writing",
      note:
        "Verbatim applies spoken commands and your dictionary. Light also removes filler words and stutters. Polished edits grammar and flow too."
    ) {
      SettingRow("Cleanup", "How much is changed in what you say") {
        Choices(
          "Cleanup",
          selection: Binding(
            get: { preferences.mode },
            set: {
              s.library.preferences.mode = $0
              s.save()
              s.warm()
            }), Mode.allCases.map { ($0, $0.rawValue) }
        ).disabled(s.phase != .idle || s.warming)
      }
    }
    SettingGroup("What is kept") {
      SettingSwitch(
        "Keep the sound of dictations", "Off deletes the sound when the words are ready",
        isOn: saved({ $0.keepAudio }, { $0.keepAudio = $1 }))
    }
  }

  // MARK: Highlight

  @ViewBuilder private var magic: some View {
    SettingGroup("While you record") {
      SettingRow("Hold to highlight", "Or click the circle beside the widget while you record") { highlightKey }
      SettingSwitch(
        "Show the key under the pointer", "While highlighting is off and you move the pointer",
        isOn: Binding(
          get: { preferences.highlightHint ?? true }, set: { s.setHighlightHint($0) }))
      SettingSwitch(
        "Show the sound wave under the pointer", "While you record. A red dot too while a video records",
        isOn: Binding(
          get: { preferences.pointerMark ?? true }, set: { s.setPointerMark($0) }))
      SettingSwitch(
        "Paste when I let go", "Your words and pictures. With no text box, they wait above the Dock",
        isOn: Binding(
          get: { s.magicPastes },
          set: {
            s.library.preferences.magicPaste = $0
            s.save()
          }))
      SettingRow("Pictures arrive as", "Terminals always get paths. Code editors always get links") {
        Choices(
          "Pictures arrive as",
          selection: saved({ $0.pictureArrival ?? .pictures }, { $0.pictureArrival = $1 }),
          [(PictureArrival.pictures, "Pictures"), (.links, "Links")])
      }
    }
    SettingGroup("What is kept") {
      SettingSwitch(
        "Keep Magic Captures in the Drive", "Off deletes their pictures after 24 hours",
        isOn: Binding(
          get: { s.keepsPrompts },
          set: {
            s.library.preferences.forgetsPrompts = $0 ? nil : true
            s.save()
          }))
    }
  }

  // MARK: Screen Snap

  @ViewBuilder private var snap: some View {
    let on = preferences.snapOff != true
    SettingGroup("Capture") {
      SettingSwitch(
        "Screen Snap", "Take pictures and videos of the screen",
        isOn: Binding(get: { on }, set: { s.setSnap($0) }))
      if on {
        SettingRow("Take a picture", "Of an area, a window or the screen. While a video runs, of the whole display") { snapKeys }
        recordRows
      }
      SettingRow("Paste a snap by itself", "The snap, or the path to its file") {
        Choices(
          "Paste a snap by itself", selection: saved({ $0.snapPaste ?? .off }, { $0.snapPaste = $1 }),
          [(SnapPaste.off, "Off"), (.snap, "Snap"), (.path, "Path")])
      }
      SettingSwitch(
        "Show snaps under the camera", "Rest the pointer at the top of the screen to see them",
        isOn: saved({ $0.cameraShelf ?? true }, { $0.cameraShelf = $1 }))
      SettingSwitch(
        "Drop the shelf after a recording", "It shows what was saved, then closes by itself",
        isOn: saved({ $0.shelfDrops ?? true }, { $0.shelfDrops = $1 ? nil : false }))
    }
    SettingGroup("Videos") {
      SettingSwitch(
        "Glow around what is recorded", "Red, around the screen, area or window. Never in the video",
        isOn: saved({ $0.filmGlow ?? true }, { $0.filmGlow = $1 ? nil : false }))
      SettingSwitch(
        "Record my voice in videos", "With the microphone chosen in General",
        isOn: saved({ $0.snapSound ?? true }, { $0.snapSound = $1 }))
      SettingSwitch(
        "Show my face in videos", "In a round bubble you can drag. The two record shortcuts decide for themselves",
        isOn: Binding(get: { preferences.snapFace == true }, set: { s.setFace($0) }))
      SettingSwitch(
        "Keep what you pointed at and said",
        "With each video, on this Mac: where the pointer was, your clicks and your words. Never which keys you press",
        isOn: saved({ $0.filmNotes ?? true }, { $0.filmNotes = $1 }))
      SettingRow("Camera to use", "For your face in videos. Also a right-click on the widget") { input(.camera) }
    }
    SettingGroup("Where they go") {
      snapFolder("Pictures are saved in", .picture)
      snapFolder("Videos are saved in", .video)
      SettingRow("Your snaps", "Ordinary files you can open and move", listed: false) {
        Button("Show in Finder") { s.revealSnap(nil) }.buttonStyle(.quiet)
      }
    }
  }
  private func snapFolder(_ title: String, _ kind: Snap.Kind) -> some View {
    let folder = s.snaps.folder(kind)
    let path = (folder.path as NSString).abbreviatingWithTildeInPath
    let there = folder == s.snaps.root || SnapStore.isFolder(folder)
    let chosen = kind == .video ? s.snaps.folders.videos : s.snaps.folders.pictures
    return SettingRow(title, there ? path : "\(path) is not there now. Snaps go to the standard folder.") {
      if chosen != nil {
        Button("Reset") { s.setSnapFolder(nil, for: kind) }.buttonStyle(.plainText)
          .help(kind == .video ? "Save videos with pictures" : "Save in Recordings/Snaps")
      }
      Button("Change…") {
        let p = NSOpenPanel()
        p.canChooseFiles = false
        p.canChooseDirectories = true
        p.canCreateDirectories = true
        p.prompt = "Choose"
        if there { p.directoryURL = folder }
        if p.runModal() == .OK, let url = p.url { s.setSnapFolder(url, for: kind) }
      }.buttonStyle(.quiet)
    }
  }

  // MARK: Models

  @ViewBuilder private var models: some View {
    if !s.ready && !s.warming {
      SettingGroup("Not ready") {
        SettingRow("The models are not ready", "Dictation waits until they are", listed: false) {
          Button("Retry model preparation") { s.warm() }.buttonStyle(.main)
        }
      }
    }
    if s.warming {
      SettingGroup("Loading") {
        SettingRow("Loading the models", "You can dictate when this is gone", listed: false) {
          ProgressView().controlSize(.small)
        }
      }
    }
    SettingGroup("Speech recognition", listed: true) {
      SettingRow("Parakeet TDT 0.6B v3", "25 languages, on the Neural Engine with Core ML", listed: false) {
        SettingState("In use")
      }
    }
    SettingGroup(
      "Cleanup model", note: "Changing your words with the wand needs a Gemma or Qwen model. You do not have to select it.",
      listed: true
    ) {
      ForEach(s.models) { m in
        let name = m.name.replacingOccurrences(of: " · ", with: " ")
        SettingRow(name, "\(m.size), \(Self.note(m))", listed: false) {
          if s.selected == m {
            if s.ready { SettingState("Ready") } else { Text("Selected").foregroundStyle(muted) }
          } else if Files.model(m, resources: s.resources) != nil {
            Button("Select") {
              s.library.preferences.model = m.id
              s.save()
              s.warm()
            }.buttonStyle(.quiet).disabled(s.phase != .idle || s.warming)
              .accessibilityLabel("Select \(name)")
          } else {
            Button(s.installing == m.id ? "Downloading…" : "Download") { s.install(m) }
              .buttonStyle(.quiet).disabled(s.installing != nil)
              .accessibilityLabel(s.installing == m.id ? "Downloading \(name)" : "Download \(name)")
          }
        }
      }
    }
  }
  private static func note(_ m: Model) -> String {
    m.name.hasPrefix("Utter")
      ? "made for dictation (Q6_K)"
      : m.name.hasPrefix("Gemma") ? "best for changing your words (QAT Q4)" : "runs with Metal (Q4_K_M)"
  }

  // MARK: Profiles

  @ViewBuilder private var profiles: some View {
    SettingGroup("Style", note: "Styles need Light or Polished cleanup.") {
      SettingSwitch(
        "Apply formatting by destination app", "Write one way in Mail and another in Xcode",
        isOn: saved({ $0.useProfiles }, { $0.useProfiles = $1 }))
    }
    VStack(alignment: .leading, spacing: 10) {
      Text("Add an app").font(.heading)
      Card {
        HStack(spacing: 8) {
          TextField(
            "Application bundle ID", text: $appID, prompt: Text("Application bundle ID").foregroundStyle(dim)
          ).fieldBox()
          Button("Choose application…") {
            let p = NSOpenPanel()
            p.allowedContentTypes = [.applicationBundle]
            p.directoryURL = URL(fileURLWithPath: "/Applications")
            if p.runModal() == .OK, let url = p.url, let id = Bundle(url: url)?.bundleIdentifier {
              appID = id
            }
          }.buttonStyle(.quiet)
        }
        HStack(spacing: 8) {
          Picker("Style", selection: $profile) {
            ForEach(Profile.allCases, id: \.self) { Text($0.rawValue) }
          }.font(.words).fixedSize()
          Spacer()
          Button("Save") {
            s.library.preferences.profiles[
              appID.trimmingCharacters(in: .whitespacesAndNewlines)] = profile
            s.save()
            appID = ""
          }.buttonStyle(.main).disabled(!appID.contains("."))
        }
      }
    }
    let saved = preferences.profiles.keys.sorted()
    if !saved.isEmpty {
      SettingGroup("Apps with a style") {
        ForEach(saved, id: \.self) { key in
          let name = Self.appName(key)
          SettingRow(name ?? key, name == nil ? "" : key, listed: false) {
            Text(preferences.profiles[key]?.rawValue ?? "").font(.words).foregroundStyle(muted)
            Button {
              s.library.preferences.profiles.removeValue(forKey: key)
              s.save()
            } label: {
              Image(systemName: "trash")
            }.buttonStyle(.plainText).help("Remove this style")
              .accessibilityLabel("Remove the style for \(name ?? key)")
          }
        }
      }
    }
  }
  /// Nil when the app is not on this Mac.
  private static func appName(_ id: String) -> String? {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
    return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
  }
}

// MARK: Parts of Settings

/// The titles on the page, so a test can compare them with the ones search knows.
struct SettingTitles: PreferenceKey {
  static let defaultValue = [String]()
  static func reduce(value: inout [String], nextValue: () -> [String]) { value += nextValue() }
}
/// A name, a card with rows, and a line of explanation when it needs one.
struct SettingGroup<Content: View>: View {
  let title: String, note: String, listed: Bool
  @ViewBuilder var content: Content
  init(_ title: String, note: String = "", listed: Bool = false, @ViewBuilder content: () -> Content) {
    (self.title, self.note, self.listed, self.content) = (title, note, listed, content())
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.heading).accessibilityAddTraits(.isHeader).id(title)
        .background { if listed { Color.clear.preference(key: SettingTitles.self, value: [title]) } }
      RowCard { content }
      if !note.isEmpty {
        Text(note).font(.small).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 2)
      }
    }
  }
}
struct SettingLabel: View {
  let title: String, detail: String, listed: Bool
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(ink)
      if !detail.isEmpty { Text(detail).font(.small).foregroundStyle(muted) }
    }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading).id(title)
      .background { if listed { Color.clear.preference(key: SettingTitles.self, value: [title]) } }
  }
}
/// `listed` is for settings that search can find. Those are in SettingPlace.all.
struct SettingRow<Trailing: View>: View {
  let title: String, detail: String, listed: Bool
  @ViewBuilder var trailing: Trailing
  init(_ title: String, _ detail: String = "", listed: Bool = true, @ViewBuilder trailing: () -> Trailing) {
    (self.title, self.detail, self.listed, self.trailing) = (title, detail, listed, trailing())
  }
  var body: some View {
    HStack(spacing: 10) {
      SettingLabel(title: title, detail: detail, listed: listed)
      trailing
    }
  }
}
struct SettingSwitch: View {
  let title: String, detail: String
  @Binding var isOn: Bool
  init(_ title: String, _ detail: String, isOn: Binding<Bool>) {
    (self.title, self.detail, _isOn) = (title, detail, isOn)
  }
  var body: some View {
    Toggle(isOn: $isOn) { SettingLabel(title: title, detail: detail, listed: true) }
      .toggleStyle(LookSwitch())
  }
}
/// Something that is fine as it is.
struct SettingState: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    HStack(spacing: 7) {
      Image(systemName: "checkmark").font(.system(size: 11, weight: .medium)).accessibilityHidden(true)
      Text(text).font(.words)
    }.foregroundStyle(muted).lineLimit(1).fixedSize()
  }
}
/// The keys of an action. Click them, then press the new ones.
struct KeyButton: View {
  let name: String, keys: String?, learning: Bool
  let action: () -> Void
  @ViewState private var hovering = false
  var body: some View {
    Button(action: action) {
      Text(learning ? "Press shortcut…" : keys ?? "Assign")
        .font(.system(size: 12.5, weight: .medium)).tracking(keys != nil && !learning ? 0.8 : 0)
        .foregroundStyle(learning ? amber : keys == nil ? muted : ink).lineLimit(1).fixedSize()
        .padding(.horizontal, 10).frame(minWidth: 58, minHeight: 26)
        .background(hovering ? strongRule : raised, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(learning ? amber : rule))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { hovering = $0 }
      .help(learning ? "Press the new keys, or click to stop" : "Change the keys")
      .accessibilityLabel("\(name): \(learning ? "press the new keys" : keys ?? "no keys")")
  }
}
/// One line of the list at the left.
private struct SettingsLink<Label: View>: View {
  let chosen: Bool
  let action: () -> Void
  @ViewBuilder var label: Label
  @ViewState private var hovering = false
  var body: some View {
    Button(action: action) {
      HStack(spacing: 9) { label }.foregroundStyle(chosen ? ink : muted)
        .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .background(
          chosen ? raised : hovering ? raised.opacity(0.5) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
    }.buttonStyle(.plain).onHover { hovering = $0 }.accessibilityAddTraits(chosen ? .isSelected : [])
  }
}
