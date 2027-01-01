import AVFoundation
import AppKit
import ApplicationServices
import Carbon
import DictationCore

private func attribute(_ item: AXUIElement, _ name: String) -> CFTypeRef? {
  var value: CFTypeRef?
  guard AXUIElementCopyAttributeValue(item, name as CFString, &value) == .success else {
    return nil
  }
  return value
}
private func element(_ object: CFTypeRef?) -> AXUIElement? {
  guard let object, CFGetTypeID(object) == AXUIElementGetTypeID() else { return nil }
  return (object as! AXUIElement)
}
enum Dock {
  /// The Dock's frame on screen, or nil without Accessibility access.
  @MainActor static func frame() -> NSRect? {
    guard AXIsProcessTrusted(), let main = NSScreen.screens.first,
      let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
        .first
    else { return nil }
    let app = AXUIElementCreateApplication(dock.processIdentifier)
    AXUIElementSetMessagingTimeout(app, 0.1)
    guard let children = attribute(app, kAXChildrenAttribute) as? [AXUIElement],
      let list = children.first(where: {
        attribute($0, kAXRoleAttribute) as? String == kAXListRole
      }),
      let position = attribute(list, kAXPositionAttribute),
      let extent = attribute(list, kAXSizeAttribute),
      CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID()
    else { return nil }
    var origin = CGPoint.zero, size = CGSize.zero
    guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
      AXValueGetValue(extent as! AXValue, .cgSize, &size), size.width > 0, size.height > 0
    else { return nil }
    return WidgetPlace.flip(CGRect(origin: origin, size: size), mainHeight: main.frame.maxY)
  }
}
private func isWebField(_ field: AXUIElement) -> Bool {
  var node: AXUIElement? = field
  for _ in 0..<32 {
    guard let current = node else { return false }
    if attribute(current, kAXRoleAttribute) as? String == "AXWebArea" { return true }
    node = element(attribute(current, kAXParentAttribute))
  }
  return false
}
final class AXField: NativePasteAccess, ReturnAccess {
  let pid: pid_t, app: AXUIElement, field: AXUIElement
  let window: AXUIElement?
  private(set) var direct: Bool
  private let terminal: Bool
  var usesNativePaste: Bool { !direct }
  static func prepareAccessibility(for application: NSRunningApplication?) {
    guard AXIsProcessTrusted(), let application, application.processIdentifier != getpid() else {
      return
    }
    let app = AXUIElementCreateApplication(application.processIdentifier)
    AXUIElementSetMessagingTimeout(app, 0.15)
    _ = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    _ = attribute(app, kAXFocusedUIElementAttribute)
  }
  private static func editor(in app: AXUIElement, pid: pid_t) -> AXUIElement? {
    // Some web views publish focus on the system-wide AX element before the
    // application's focused-element attribute catches up.
    let system = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(system, 0.15)
    let focus = element(attribute(app, kAXFocusedUIElementAttribute))
      ?? element(attribute(system, kAXFocusedUIElementAttribute))
    guard let focus else { return nil }
    var owner: pid_t = 0
    guard AXUIElementGetPid(focus, &owner) == .success, owner == pid else { return nil }
    var current: AXUIElement? = focus
    for _ in 0..<8 {
      guard let node = current else { break }
      if attribute(node, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole { return nil }
      let role = attribute(node, kAXRoleAttribute) as? String ?? ""
      let editable = attribute(node, "AXEditable") as? Bool ?? false
      var writable: DarwinBoolean = false
      let selectedTextWritable =
        AXUIElementIsAttributeSettable(node, kAXSelectedTextAttribute as CFString, &writable)
        == .success && writable.boolValue
      if [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) || editable || selectedTextWritable {
        return node
      }
      current = element(attribute(node, kAXParentAttribute))
    }
    return nil
  }
  init?() {
    guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication else {
      return nil
    }
    pid = front.processIdentifier
    guard pid != getpid() else { return nil }
    terminal = front.bundleIdentifier == "com.apple.Terminal"
    app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    var focused = Self.editor(in: app, pid: pid)
    if focused == nil {
      _ = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
      _ = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
      focused = Self.editor(in: app, pid: pid)
    }
    guard let focused,
      attribute(focused, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole
    else { return nil }
    var writable: DarwinBoolean = false
    direct =
      !terminal && AXUIElementIsAttributeSettable(focused, kAXSelectedTextAttribute as CFString, &writable)
      == .success && writable.boolValue && !isWebField(focused)
    field = focused
    window = element(attribute(app, kAXFocusedWindowAttribute))
    AXUIElementSetMessagingTimeout(field, 0.25)
    // An editor can report SelectedText as writable but fail to provide a
    // usable value or caret. Its native Paste handler can still insert text.
    if direct, read()?.valid != true { direct = false }
  }
  func isPasteTargetCurrent() -> Bool {
    guard AXIsProcessTrusted(), NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let current = Self.editor(in: app, pid: pid), CFEqual(current, field)
    else { return false }
    if let window {
      guard let win = element(attribute(app, kAXFocusedWindowAttribute)), CFEqual(win, window)
      else { return false }
    }
    return NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
  }
  func read() -> FieldState? {
    // Terminal's AXValue contains the entire changing screen and scrollback,
    // not the input buffer. Its native Paste handler owns caret placement.
    guard !terminal, isPasteTargetCurrent(), let value = attribute(field, kAXValueAttribute) as? String,
      let selection = attribute(field, kAXSelectedTextRangeAttribute),
      CFGetTypeID(selection) == AXValueGetTypeID()
    else { return nil }
    var range = CFRange()
    guard AXValueGetValue(selection as! AXValue, .cfRange, &range), range.location >= 0,
      range.length >= 0
    else { return nil }
    return FieldState(value, NSRange(location: range.location, length: range.length))
  }
  func select(_ range: NSRange) -> Bool {
    var r = CFRange(location: range.location, length: range.length)
    guard isPasteTargetCurrent(), let value = AXValueCreate(.cfRange, &r) else { return false }
    return AXUIElementSetAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, value)
      == .success
  }
  // A receipt may read the original field after a focus transition. All writes
  // and every undo still require the original window, field and selection.
  func showsValue(_ expected: String, before: FieldState, inserted: String) -> Bool {
    guard let value = attribute(field, kAXValueAttribute) as? String else { return false }
    if value == expected { return true }
    func displayedText(_ text: String) -> String {
      text.replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\u{00a0}", with: " ")
    }
    if value == before.value { return false }
    if displayedText(value) == displayedText(expected) { return true }
    // Rich editors may rewrite whitespace or add a trailing paragraph. Match
    // the insertion at its original position, never an unrelated occurrence.
    func compact(_ string: String) -> String {
      string.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
    let prefix = (before.value as NSString).substring(to: before.range.location)
    let needle = compact(prefix + inserted)
    let actual = compact(value)
    guard !compact(inserted).isEmpty, !compact(before.value).hasPrefix(needle) else { return false }
    return actual.hasPrefix(needle)
  }
  func insert(_ text: String, replacing before: FieldState, expected: String) -> Bool {
    guard read() == before else { return false }
    if !direct { return ClipboardPaste.perform(text, in: self, before: before, requireUnchanged: true) == .confirmed }
    _ = replaceSelected(text)
    let deadline = ProcessInfo.processInfo.systemUptime + 0.32
    repeat {
      if showsValue(expected, before: before, inserted: text) { return true }
      Thread.sleep(forTimeInterval: 0.01)
    } while ProcessInfo.processInfo.systemUptime < deadline
    return false
  }
  func replaceSelected(_ text: String) -> Bool {
    guard isPasteTargetCurrent() else { return false }
    if !direct {
      guard let before = read(), before.valid else { return false }
      return ClipboardPaste.perform(text, in: self, before: before, requireUnchanged: true) == .confirmed
    }
    return AXUIElementSetAttributeValue(
      field, kAXSelectedTextAttribute as CFString, text as CFString) == .success
  }
  func pressReturn() -> Bool {
    guard isPasteTargetCurrent(),
      let down = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: 36, keyDown: false)
    else { return false }
    // Keys still held must not turn it into another command.
    down.flags = []
    up.flags = []
    down.postToPid(pid)
    up.postToPid(pid)
    return true
  }
  func paste(_ text: String, before: FieldState?) -> NativePasteResult {
    ClipboardPaste.perform(text, in: self, before: before, requireUnchanged: false)
  }
}
/// The app in front when a prompt is pasted. Editors redraw their fields when
/// pictures arrive, so later steps check the window instead of the exact field.
@MainActor final class FrontApp: PromptTarget {
  let bundle: String?
  private let pid: pid_t, app: AXUIElement, window: AXUIElement?, needsField: Bool
  init?() {
    guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication,
      front.processIdentifier != getpid()
    else { return nil }
    bundle = front.bundleIdentifier
    pid = front.processIdentifier
    app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    // Several terminals draw their own text and expose no field.
    needsField = PasteStyle.of(bundle) != .paths
    window = element(attribute(app, kAXFocusedWindowAttribute))
    if needsField, AXField() == nil { return nil }
  }
  private var matches: Bool {
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
    if let window {
      guard let now = element(attribute(app, kAXFocusedWindowAttribute)), CFEqual(now, window)
      else { return false }
    }
    return !needsField || AXField() != nil
  }
  func isCurrent() -> Bool {
    for attempt in 0..<4 {
      if attempt > 0 { Thread.sleep(forTimeInterval: 0.06) }
      if matches { return true }
    }
    return false
  }
  func paste() {
    for down in [true, false] {
      let event = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: down)
      event?.flags = .maskCommand
      event?.postToPid(pid)
    }
  }
  /// The paste shortcut's own keys must be up before several pastes follow it.
  static func keysReleased() async {
    for _ in 0..<60 {
      if BindingKey.flags(CGEventSource.flagsState(.combinedSessionState)) & 15 == 0 { return }
      try? await Task.sleep(nanoseconds: 25_000_000)
    }
  }
}
struct Clipboard: ClipboardSink {
  let board: NSPasteboard
  init(_ board: NSPasteboard = .general) { self.board = board }
  var revision: Int? { board.changeCount }
  func contains(_ text: String) -> Bool { board.string(forType: .string) == text }
  func put(_ text: String) -> Bool {
    board.clearContents()
    return board.setString(text, forType: .string)
  }
}
extension BindingKey {
  static func flags(_ f: CGEventFlags) -> Int {
    (f.contains(.maskControl) ? 1 : 0) | (f.contains(.maskAlternate) ? 2 : 0)
      | (f.contains(.maskShift) ? 4 : 0) | (f.contains(.maskCommand) ? 8 : 0)
      | (f.contains(.maskSecondaryFn) ? 16 : 0)
  }
  /// The modifiers as words, for VoiceOver.
  var spoken: String {
    [(1, "Control"), (2, "Option"), (4, "Shift"), (8, "Command"), (16, "Function")]
      .filter { mods & $0.0 != 0 }.map(\.1).joined(separator: " ")
  }
  var label: String {
    var s = [(1, "⌃"), (2, "⌥"), (4, "⇧"), (8, "⌘"), (16, "fn")].filter { mods & $0.0 != 0 }.map(
      \.1
    ).joined()
    if let key {
      let names = [
        49: "Space", 53: "Esc", 36: "Return", 48: "Tab", 51: "Delete", 123: "←", 124: "→", 125: "↓",
        126: "↑",
      ]
      s += names[key] ?? Self.keyName(key)
    }
    return s
  }
  private static func keyName(_ code: Int) -> String {
    let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
    guard let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
      return "Key \(code)"
    }
    let data = unsafeBitCast(ptr, to: CFData.self)
    let layout = UnsafeRawPointer(CFDataGetBytePtr(data)!).assumingMemoryBound(
      to: UCKeyboardLayout.self)
    var state: UInt32 = 0
    var count = 0
    var buffer = [UniChar](repeating: 0, count: 8)
    let result = UCKeyTranslate(
      layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
      OptionBits(kUCKeyTranslateNoDeadKeysBit), &state, 8, &count, &buffer)
    return result == noErr && count > 0
      ? String(utf16CodeUnits: buffer, count: count).uppercased() : "Key \(code)"
  }
}
final class Keys {
  private(set) var port: CFMachPort?
  var now: () -> Double = { ProcessInfo.processInfo.systemUptime }
  private var source: CFRunLoopSource?
  private var router = ShortcutRouter()
  var hold = HoldShortcut()
  var usesHold = true
  var locked: () -> Bool = { false }
  var onHold: (HoldEffect) -> Void = { _ in }
  var pending: DispatchWorkItem?
  // Agent mode is a second hold. Each one sees the other's take as busy.
  var agentKey: BindingKey? { didSet { if agentKey != oldValue { resetAgent() } } }
  var agentTake: () -> Bool = { false }
  var onAgentHold: (HoldEffect) -> Void = { _ in }
  /// Highlights while it is held during a recording. It is only watched, never taken.
  var highlightKey: BindingKey? { didSet { if highlightKey != oldValue { resetHighlight() } } }
  var onHighlight: () -> Void = {}
  private var highlightHold = HighlightHold()
  /// Two quick taps of the same key.
  var onPicture: () -> Void = {}
  private var highlightTaps = HighlightTaps()
  /// With Secure Input no key press is seen, so two capital letters would look like two taps.
  var hidesKeys: () -> Bool = { IsSecureEventInputEnabled() }
  var highlighting: Bool { highlightHold.isOn }
  /// Another key followed the agent keys at once, so they belonged to another app.
  var onAgentInterrupted: () -> Void = {}
  /// The dictation keys turned out to be the start of the Snap shortcut.
  var onHoldInterrupted: () -> Void = {}
  private var holdStarted = 0.0
  private var agentHold = HoldShortcut(), agentPending: DispatchWorkItem?, agentStarted = 0.0
  /// Screen Snap is a single press. Its key stays ours until it comes up.
  var snapKey: BindingKey?
  var onSnap: () -> Void = {}
  /// The record keys work the same way. `onRecord` is told whether your face was asked for.
  var recordKey: BindingKey?, recordFaceKey: BindingKey?
  var onRecord: (Bool) -> Void = { _ in }
  /// They can also be held. This follows a press that `onRecord` was told about.
  var onRecordHold: (RecordHold.Effect) -> Void = { _ in }
  private var recordHold = RecordHold()
  /// A record key is down, and letting it go after a moment still ends what it began.
  var holdsRecordKeys: Bool { recordHold.held != nil }
  /// Whether a key is down right now, for when the events about it were missed.
  var isKeyDown: (Int) -> Bool = { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) }
  /// Shows or hides the preview. Other apps keep these keys while no video records.
  var previewKey: BindingKey?
  var filming: () -> Bool = { false }
  var onPreview: () -> Void = {}
  /// What was just saved is on offer to be deleted. Escape keeps it, and does nothing else.
  var offersKeep: () -> Bool = { false }
  var onKeep: () -> Void = {}
  /// A new recording still offers an area or a window. Any key means the whole screen, and does what
  /// it always does. Only Escape does nothing else then.
  var choosing: () -> Bool = { false }
  var onChoosing: () -> Void = {}
  /// A mid-recording switch stays open while ordinary keys and other shortcuts pass through.
  var choiceOnlyEscape: () -> Bool = { false }
  private var choiceKey: Int?
  /// Talk and send, a press like Snap. A mouse button can post it.
  var sendKey: BindingKey?
  var onSend: () -> Void = {}
  /// The Talk and send keys came up. `held` is nil when the release was never seen, and
  /// `started` says whether that press began a take.
  var onSendUp: (_ held: Double?, _ started: Bool) -> Void = { _, _ in }
  /// `chord` is nil while the mouse button is what is held.
  private var sendDown: (chord: BindingKey?, began: Double, started: Bool)?
  var sendButton: MouseButton?
  var learnButton: ((MouseButton) -> Void)?
  /// The button whose press was ours, so its drag and release are too.
  private var takenButton: Int?
  var isButtonDown: (Int) -> Bool = {
    CGMouseButton(rawValue: UInt32($0)).map { CGEventSource.buttonState(.combinedSessionState, button: $0) }
      ?? false
  }
  /// Turns jobs on and off. Nil without an add-on that takes them, so other apps keep the keys.
  var jobKey: BindingKey? { didSet { if jobKey != oldValue { resetJobHold() } } }
  var onJobLock: () -> Void = {}
  var onJobFinish: () -> Void = {}
  var onJobCancel: () -> Void = {}
  private var jobHold = HoldShortcut()
  private var jobPending: DispatchWorkItem?
  private var jobLockKey: Int?
  var onJob: () -> Void = {}
  var recordingCommand: () -> Bool = { false }
  var onJobRelease: () -> Void = {}
  private var jobDown: BindingKey?
  private var snapHeld: Int?
  private var pressKeys: [BindingKey] {
    [snapKey, recordKey, recordFaceKey, sendKey, previewKey, jobKey].compactMap { $0 }
  }
  /// The modifiers last reported on their own. Some mouse software posts a key with its
  /// modifiers and never reports them.
  private var reported = 0
  /// A hands-free Magic Capture is running, with keys of its own for pictures and videos.
  var sessionOn: () -> Bool = { false }
  /// Words on the result card are being changed, so the cancel keys are ours.
  var changing: () -> Bool = { false }
  /// A box of our own has the keyboard while something records, so what is typed there is for
  /// the box and not for the take.
  var typing: () -> Bool = { false }
  var onSession: (SessionShortcut.Pick, Bool) -> Void = { _, _ in }
  /// The modifiers now held down, and other keys going down and up, so the tour can light up
  /// its key caps. Set only while the tour runs.
  var onModifiers: ((Int) -> Void)?
  var onKey: ((Int, Bool) -> Void)?
  var bindings = BindingKey.defaults
  var phase: () -> Phase = { .idle }
  var onAction: (Action) -> Void = { _ in }
  var learn: ((BindingKey) -> Void)?
  private let systemChords = SystemChords()
  private var learnMods = 0
  private var ignoreUp: Int?
  /// The event tap holds an unretained pointer to this object, so it must not outlive it.
  deinit { stop() }
  var active: Bool {
    guard let port, CFMachPortIsValid(port) else { return false }
    return CGEvent.tapIsEnabled(tap: port)
  }
  func start() -> Bool {
    if active { return true }
    stop()
    let kinds: [CGEventType] = [
      .flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown, .otherMouseDown,
      .otherMouseUp, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel,
    ]
    let mask = kinds.reduce(UInt64(0)) { $0 | 1 << $1.rawValue }
    let callback: CGEventTapCallBack = { _, type, event, ref in
      let keys = Unmanaged<Keys>.fromOpaque(ref!).takeUnretainedValue()
      if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        keys.router = ShortcutRouter()
        keys.hold = HoldShortcut()
        keys.pending?.cancel()
        keys.resetAgent()
        keys.resetJobHold()
        keys.resetHighlight()
        keys.snapHeld = nil
        keys.checkSendHold()
        keys.checkRecordHold()
        DispatchQueue.main.async { [weak keys] in keys?.releaseHeldTake() }
        if let p = keys.port { CGEvent.tapEnable(tap: p, enable: true) }
        return Unmanaged.passUnretained(event)
      }
      if [.otherMouseDown, .otherMouseDragged, .otherMouseUp].contains(type) {
        let button = MouseButton(
          Int(event.getIntegerValueField(.mouseEventButtonNumber)),
          software: event.getIntegerValueField(.eventSourceUnixProcessID) != 0)
        let ours =
          type == .otherMouseDown
          ? keys.mouseDown(button, at: keys.now())
          : keys.mouse(button, up: type == .otherMouseUp, at: keys.now())
        if ours { return nil }
        // A release nobody took is not a click for the shortcuts.
        if type == .otherMouseUp { return Unmanaged.passUnretained(event) }
      }
      let mods = BindingKey.flags(event.flags)
      if type == .flagsChanged, let report = keys.onModifiers {
        DispatchQueue.main.async { report(mods) }
      }
      let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
      if type == .keyDown || type == .keyUp, let report = keys.onKey {
        DispatchQueue.main.async { report(code, type == .keyDown) }
      }
      if type == .keyUp, keys.ignoreUp == code {
        keys.ignoreUp = nil
        return nil
      }
      if let learn = keys.learn {
        if type == .flagsChanged {
          keys.learnMods |= mods
          if mods == 0, keys.learnMods != 0 {
            let value = BindingKey(keys.learnMods)
            keys.endLearn()
            learn(value)
          }
        } else if type == .keyDown {
          keys.ignoreUp = code
          keys.endLearn()
          learn(.init(mods, code))
          return nil
        }
        return Unmanaged.passUnretained(event)
      }
      let input: KeyEvent
      switch type {
      case .flagsChanged: input = .flags(mods)
      case .keyDown:
        input = .down(code, mods, event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
      case .keyUp: input = .up(code)
      default: input = .pointer
      }
      // A tap is measured by when the key moved, also when the app was busy just then.
      let moved = type == .flagsChanged ? NSEvent(cgEvent: event)?.timestamp : nil
      let ours = keys.route(
        input, at: keys.time(of: event, code), scroll: type == .scrollWheel, moved: moved)
      return ours ? nil : Unmanaged.passUnretained(event)
    }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask, callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque())
    else { return false }
    port = tap
    source = CFMachPortCreateRunLoopSource(nil, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return active
  }
  /// When the key moved, not when we got to it. Starting a video keeps the main thread busy for a
  /// moment, and a quick tap must not look like a hold because of that.
  private func time(of event: CGEvent, _ code: Int) -> Double {
    let now = now()
    let ours =
      sendDown != nil || recordHold.held != nil
      || [sendKey, recordKey, recordFaceKey].contains { $0?.key == code }
    guard ours, [.keyDown, .keyUp, .flagsChanged].contains(event.type),
      let stamp = NSEvent(cgEvent: event)?.timestamp, stamp <= now, now - stamp < 5
    else { return now }
    return stamp
  }
  /// The release may have been missed. The take is finished then, never left running unseen.
  func checkSendHold() {
    guard let down = sendDown else { return }
    if let key = down.chord?.key {
      if isKeyDown(key) {
        snapHeld = key
        return
      }
    } else if let number = takenButton, isButtonDown(number) {
      return
    }
    takenButton = nil
    releaseSend(at: nil)
  }
  /// True means the press was ours and the app under the pointer must not get it.
  func mouseDown(_ button: MouseButton, at time: Double) -> Bool {
    if let learn = learnButton {
      guard button.number >= 2 else { return false }
      takenButton = button.number
      endLearn()
      DispatchQueue.main.async { learn(button) }
      return true
    }
    guard learn == nil, button == sendButton else { return false }
    takenButton = button.number
    passBy(.pointer)
    pressSend(nil, at: time)
    return true
  }
  /// The rest of a press that was ours: dragging and letting go.
  func mouse(_ button: MouseButton, up: Bool, at time: Double) -> Bool {
    guard takenButton == button.number else { return false }
    if up {
      takenButton = nil
      if let down = sendDown, down.chord == nil { releaseSend(at: time) }
    }
    return true
  }
  /// Keys or a button that began a hold on the way give way to Talk and send. Otherwise it
  /// finishes the take that is running.
  private func pressSend(_ chord: BindingKey?, at time: Double) {
    let agent = agentTake()
    let recording = phase() == .recording || phase() == .paused
    let abandon =
      recording && !locked() && (agent || usesHold)
      && now() - (agent ? agentStarted : holdStarted) < 1
    sendDown = (chord, time, !recording || abandon)
    hold.spend()
    agentHold.spend()
    DispatchQueue.main.async {
      if abandon { if agent { self.onAgentInterrupted() } else { self.onHoldInterrupted() } }
      self.onSend()
    }
  }
  private func releaseSend(at time: Double?) {
    guard let down = sendDown else { return }
    sendDown = nil
    let held = time.map { $0 - down.began }
    DispatchQueue.main.async { self.onSendUp(held, down.started) }
  }
  /// The release may have been missed. The video is finished then, never left running unseen.
  func checkRecordHold() {
    guard let key = recordHold.held?.key else { return }
    if isKeyDown(key) { snapHeld = key } else { passRecordHold(.up(key), at: now()) }
  }
  @discardableResult private func passRecordHold(_ input: KeyEvent, at time: Double) -> Bool {
    let (effect, ours) = recordHold.handle(
      input, at: time, cancel: bindings[.cancel] ?? .escape)
    if let effect { DispatchQueue.main.async { self.onRecordHold(effect) } }
    return ours
  }
  /// The highlight key may join the dictation keys while they are held.
  private var beside: Int { highlightKey?.mods ?? 0 }
  /// Not when Agent mode is held with the highlight key.
  private var joins: Bool { (agentKey?.mods ?? 0) & beside == 0 }
  /// Follows the highlight key next to all shortcuts. Moving over a page while it is held is fine,
  /// so a scroll does not count as a click.
  private func watchHighlight(_ input: KeyEvent, ours: Bool) {
    var keeps = false
    // Space held on after going hands-free repeats, and is still not typing.
    if case .down(let key, _, let repeated) = input, ours || repeated {
      keeps = key == bindings[.lock]?.key
    }
    let now = phase(), start = bindings[.toggle]?.mods ?? 0
    let changed = highlightHold.handle(
      input, key: highlightKey, beside: start,
      recording: now == .recording || now == .paused || filming() || hold.isHeld, keeps: keeps)
    if changed != nil { DispatchQueue.main.async { self.onHighlight() } }
  }
  private func watchTaps(_ input: KeyEvent, at time: Double) {
    let now = phase()
    var recording = now == .recording || now == .paused || filming()
    if case .flags = input, recording { recording = !hidesKeys() }
    guard
      highlightTaps.handle(
        input, at: time, key: highlightKey, beside: bindings[.toggle]?.mods ?? 0,
        recording: recording)
    else { return }
    DispatchQueue.main.async { self.onPicture() }
  }
  private func resetHighlight() {
    highlightTaps.reset()
    if highlightHold.reset() { DispatchQueue.main.async { self.onHighlight() } }
  }
  private func resetAgent() {
    agentPending?.cancel()
    agentPending = nil
    agentHold = HoldShortcut()
  }
  /// The release of a held take can no longer be seen, so it must not keep recording.
  private func releaseHeldTake() {
    guard phase() == .recording, !locked() else { return }
    if agentTake() { onAgentHold(.cancel) } else if usesHold { onHold(.cancel) }
  }
  private func phase(forAgent agent: Bool) -> Phase {
    let now = phase()
    switch now {
    case .idle: return .idle
    // A take that is being worked on is not in the way of the next one, of either kind.
    case .transcribing, .cleaning: return .idle
    case .recording, .paused: return agentTake() == agent ? now : .transcribing
    }
  }
  private func routeAgent(_ input: KeyEvent) -> Bool {
    guard let agentKey else { return false }
    let (effect, consumed) = agentHold.handle(
      input, phase: phase(forAgent: true), locked: agentTake() && locked(), start: agentKey,
      lock: AgentShortcut.lock(for: agentKey, bindings), cancel: bindings[.cancel] ?? .escape)
    if let effect {
      agentPending?.cancel()
      if effect == .arm {
        let work = DispatchWorkItem { [weak self] in
          guard let self, let action = self.agentHold.fire() else { return }
          self.agentStarted = self.now()
          self.onAgentHold(action)
        }
        agentPending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.065, execute: work)
      } else if effect != .disarm {
        DispatchQueue.main.async { self.onAgentHold(effect) }
      }
    } else if !consumed, case .down(_, _, false) = input, agentTake(), !locked(),
      now() - agentStarted < 1
    {
      DispatchQueue.main.async { self.onAgentInterrupted() }
    }
    return consumed
  }
  private func resetJobHold() {
    jobPending?.cancel()
    jobPending = nil
    if jobHold.isHeld || jobDown != nil { DispatchQueue.main.async { [weak self] in self?.onJobCancel() } }
    jobHold = HoldShortcut()
    jobLockKey = nil
    jobDown = nil
  }
  /// Like the dictation hold, wait briefly for the rest of a longer shortcut.
  /// A locked command finishes only on a clean tap, never on a modifier prefix.
  private func routeJobHold(_ input: KeyEvent, chord: BindingKey) -> Bool {
    let held = jobHold.isHeld, active = recordingCommand()
    let lock = held || jobPending != nil ? JobShortcut.lock(for: chord) : BindingKey(0)
    let (effect, consumed) = jobHold.handle(
      input, phase: active ? .recording : phase(), locked: active,
      start: chord, lock: lock, cancel: bindings[.cancel] ?? .escape)
    if let effect {
      jobPending?.cancel()
      jobPending = nil
      switch effect {
      case .arm:
        let work = DispatchWorkItem { [weak self] in
          guard let self, self.jobHold.fire() == .start else { return }
          self.jobPending = nil
          self.onJob()
        }
        jobPending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
      case .lock: DispatchQueue.main.async { self.onJobLock() }
      case .finish: DispatchQueue.main.async { if held { self.onJobRelease() } else { self.onJobFinish() } }
      case .cancel: DispatchQueue.main.async { self.onAction(.cancel) }
      case .disarm, .start: break
      }
    } else if held, case .down(_, _, false) = input {
      // A slow longer shortcut also belongs to the other app. Do not submit its prefix.
      jobHold.spend()
      DispatchQueue.main.async { self.onJobCancel() }
    }
    return consumed
  }
  private func routeSnap(_ input: KeyEvent, at time: Double) -> Bool {
    if let chord = jobKey, chord.key == nil, learn == nil, routeJobHold(input, chord: chord) {
      passBy(input)
      return true
    }
    if let lock = jobLockKey {
      switch input {
      case .up(let key) where key == lock: jobLockKey = nil; return true
      case .down(let key, _, true) where key == lock: return true
      default: break
      }
    }
    if let chord = jobDown {
      if case .down(let key, let mods, false) = input, recordingCommand(),
        BindingKey(mods, key) == JobShortcut.lock(for: chord)
      {
        jobLockKey = key
        jobDown = nil
        DispatchQueue.main.async { self.onJobLock() }
        return true
      }
      if case .down(53, _, _) = input, recordingCommand() {
        jobDown = nil
        snapHeld = 53
        DispatchQueue.main.async { self.onAction(.cancel) }
        return true
      }
      switch input {
      case .up(let key) where key == chord.key:
        jobDown = nil
        DispatchQueue.main.async { self.onJobRelease() }
      case .flags(let mods) where mods & chord.mods != chord.mods:
        jobDown = nil
        DispatchQueue.main.async { self.onJobRelease() }
      default: break
      }
    }
    // Letting go of the key, or of any of its modifiers, lets go of Talk and send.
    if let chord = sendDown?.chord ?? nil {
      switch input {
      case .up(let key) where key == chord.key: releaseSend(at: time)
      case .flags(let mods) where mods & chord.mods != chord.mods: releaseSend(at: time)
      default: break
      }
    }
    // Space and Escape of a held record key are ours before anybody else's.
    if passRecordHold(input, at: time) {
      passBy(input)
      return true
    }
    switch input {
    case .down(let key, let mods, let repeated):
      if repeated {
        return key == snapHeld
      }
      // While highlighting a running screen video, its held modifier is part of the pointer
      // gesture, not the record binding. Other shortcuts and shortcut learning keep exact matches.
      let exact = BindingKey(mods, key)
      let recordWithoutHighlight = BindingKey(mods & ~beside, key)
      let endsScreenVideo = learn == nil && filming() && highlightHold.isOn
        && (recordKey == recordWithoutHighlight || recordFaceKey == recordWithoutHighlight)
      let chord = endsScreenVideo ? recordWithoutHighlight : exact
      let inSession = learn == nil && sessionOn()
      if learn == nil, chord == previewKey, filming() {
        snapHeld = key
        passBy(input)
        DispatchQueue.main.async { self.onPreview() }
        return true
      }
      if inSession,
        let wanted = SessionShortcut.match(chord, taken: Array(bindings.values) + pressKeys)
      {
        snapHeld = key
        passBy(input)
        DispatchQueue.main.async { self.onSession(wanted.pick, wanted.video) }
        return true
      }
      let press: (() -> Void)? =
        learn != nil
        ? nil
        : chord == snapKey
          ? { self.onSnap() }
          : chord == jobKey
            ? { self.onJob() }
            : chord == sendKey
            ? { self.onSend() }
            : chord == recordKey
              ? { self.onRecord(false) } : chord == recordFaceKey ? { self.onRecord(true) } : nil
      let records = chord != snapKey && chord != sendKey && chord != jobKey
      guard let press else {
        if key == snapHeld { snapHeld = nil }  // Its release was never seen.
        return false
      }
      if chord == jobKey { jobDown = chord }
      snapHeld = key
      passBy(input)
      if inSession {
        if records { recordHold.press(chord, at: time) }
        DispatchQueue.main.async { press() }
        return true
      }
      // It starts no take, so it does not wait for one.
      if chord == jobKey {
        DispatchQueue.main.async { press() }
        return true
      }
      if chord == sendKey {
        pressSend(chord, at: time)
        return true
      }
      guard phase() == .idle else {
        // Hold keys that turned out to start this shortcut give way to it.
        let agent = agentTake()
        if !locked(), agent || usesHold, now() - (agent ? agentStarted : holdStarted) < 1 {
          if records { recordHold.press(chord, at: time) }
          DispatchQueue.main.async {
            if agent { self.onAgentInterrupted() } else { self.onHoldInterrupted() }
            press()
          }
        } else if records, phase() == .recording || phase() == .paused {
          // The screen joins the recording that runs, or leaves it.
          recordHold.press(chord, at: time)
          DispatchQueue.main.async { press() }
        } else if phase() != .recording, phase() != .paused {
          // The last words are still being written. The app keeps the press for afterwards.
          DispatchQueue.main.async { press() }
        }
        return true
      }
      if records { recordHold.press(chord, at: time) }
      DispatchQueue.main.async { press() }
      return true
    case .up(let key):
      guard key == snapHeld else { return false }
      snapHeld = nil
      passBy(input)
      // With no report of the modifiers there is none of their release either, and the holds
      // would take them for still down and ignore the next one.
      if reported == 0 {
        if usesHold, let start = bindings[.toggle], let lock = bindings[.lock] {
          _ = hold.handle(
            .flags(0), phase: phase(forAgent: false), locked: false, start: start, lock: lock,
            cancel: bindings[.cancel] ?? .escape, beside: beside, joins: joins)
        }
        if let agentKey {
          _ = agentHold.handle(
            .flags(0), phase: phase(forAgent: true), locked: false, start: agentKey,
            lock: AgentShortcut.lock(for: agentKey, bindings), cancel: bindings[.cancel] ?? .escape)
        }
      }
      return true
    default: return false
    }
  }
  /// The other shortcuts still see that a key was pressed, so a pending hold
  /// disarms and releasing the modifiers is not taken for a tap.
  private func passBy(_ input: KeyEvent) {
    let escape = bindings[.cancel] ?? .escape
    if usesHold, let start = bindings[.toggle], let lock = bindings[.lock],
      hold.handle(
        input, phase: phase(forAgent: false), locked: !agentTake() && locked(), start: start,
        lock: lock, cancel: escape, beside: beside, joins: joins
      ).0 == .disarm
    {
      pending?.cancel()
    }
    if let agentKey,
      agentHold.handle(
        input, phase: phase(forAgent: true), locked: agentTake() && locked(), start: agentKey,
        lock: AgentShortcut.lock(for: agentKey, bindings), cancel: escape
      ).0 == .disarm
    {
      agentPending?.cancel()
    }
    _ = router.handle(input, time: now(), phase: phase(), bindings: [:])
  }
  /// Applies one keyboard event to the shortcuts. True means it was ours to swallow.
  func route(
    _ input: KeyEvent, at time: Double? = nil, scroll: Bool = false, moved: Double? = nil
  ) -> Bool {
    if typing() { return routeTyping(input, at: time) }
    if passChoice(input) { return true }
    let ours = passOn(input, at: time)
    if !scroll { watchHighlight(input, ours: ours) }
    watchTaps(input, at: moved ?? time ?? now())
    return ours
  }
  /// Typed keys, Escape and Return go to the box and do nothing to the take. Chords with ⌃ or ⌘,
  /// and the modifiers on their own, still work, so a held or running take can be ended. ⇧ for a
  /// capital never highlights.
  private func routeTyping(_ input: KeyEvent, at time: Double?) -> Bool {
    highlightTaps.reset()
    if highlightHold.reset() { DispatchQueue.main.async { self.onHighlight() } }
    guard case .down(let key, let mods, _) = input, learn == nil,
      mods & 9 == 0 || [53, 36, 76].contains(key)
    else { return passOn(input, at: time) }
    // Letting go of the modifiers afterwards is not a tap, and no hold is about to begin.
    if !hold.isHeld, !agentHold.isHeld {
      hold.spend()
      agentHold.spend()
      pending?.cancel()
      agentPending?.cancel()
    }
    _ = router.handle(input, time: now(), phase: .idle, bindings: [:])
    return false
  }
  private func passChoice(_ input: KeyEvent) -> Bool {
    switch input {
    case .up(let key):
      guard key == choiceKey else { return false }
      choiceKey = nil
      return true
    case .down(let key, _, true): return key == choiceKey
    case .down(let key, let mods, false):
      choiceKey = nil
      if learn == nil, offersKeep() {
        let own = BindingKey(mods, key)
        if own == .escape || own == bindings[.cancel] {
          DispatchQueue.main.async { self.onKeep() }
          choiceKey = key
          return true
        }
      }
      guard learn == nil, choosing() else { return false }
      // With the record keys still down, their modifiers are too.
      let own = BindingKey(mods & ~(recordHold.held?.mods ?? 0), key)
      let cancels = own == .escape || own == bindings[.cancel]
      if cancels || !choiceOnlyEscape() { DispatchQueue.main.async { self.onChoosing() } }
      guard cancels else { return false }
      choiceKey = key
      return true
    case .flags(let mods):
      // Letting go of the keys that began the recording is not a key press.
      if mods & ~reported != 0, learn == nil, choosing(), !choiceOnlyEscape() {
        DispatchQueue.main.async { self.onChoosing() }
      }
      return false
    case .pointer: return false
    }
  }
  private func passOn(_ input: KeyEvent, at time: Double?) -> Bool {
    if case .flags(let mods) = input { reported = mods }
    if routeSnap(input, at: time ?? now()) { return true }
    var regular = bindings
    if usesHold, let start = regular.removeValue(forKey: .toggle), let lock = regular[.lock],
      let cancel = regular[.cancel]
    {
      let (effect, consumed) = hold.handle(
        input, phase: phase(forAgent: false), locked: !agentTake() && locked(), start: start,
        lock: lock, cancel: cancel, beside: beside, joins: joins)
      if let effect {
        pending?.cancel()
        if effect == .arm {
          let work = DispatchWorkItem { [weak self] in
            guard let self, let action = self.hold.fire() else { return }
            self.holdStarted = self.now()
            self.onHold(action)
            if self.highlightHold.began(key: self.highlightKey, beside: start.mods) {
              self.onHighlight()
            }
          }
          pending = work
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.065, execute: work)
        } else if effect != .disarm {
          DispatchQueue.main.async { self.onHold(effect) }
        }
      }
      if lock.key != nil { regular.removeValue(forKey: .lock) }
      if consumed { return true }
    }
    if routeAgent(input) { return true }
    let (action, consume) = router.handle(
      input, time: now(), phase: phase(),
      bindings: regular, changing: changing())
    if let action { DispatchQueue.main.async { self.onAction(action) } }
    return consume
  }
  /// Password prompts in any app, even in the background, hide Space and Escape
  /// from the tap. Registered system chords still arrive, so use those meanwhile.
  func followSecureInput() {
    guard active, learn == nil, IsSecureEventInputEnabled(), !typing() else {
      systemChords.register([])
      return
    }
    systemChords.onPress = { [weak self] chord in
      guard let self, let key = chord.key else { return }
      _ = self.route(.down(key, chord.mods, false))
      // Talk and send and the record keys may be held, so they wait for their release.
      if self.jobDown?.key != key, self.sendDown?.chord?.key != key, self.recordHold.held?.key != key { _ = self.route(.up(key)) }
    }
    systemChords.onRelease = { [weak self] chord in
      guard let self, let key = chord.key, self.snapHeld == key else { return }
      _ = self.route(.up(key))
    }
    systemChords.register(
      SecureInputChords.needed(
        phase: phase(), holding: usesHold, bindings: bindings, agent: agentKey, snap: snapKey,
        record: [recordKey, recordFaceKey, jobKey, filming() ? previewKey : nil].compactMap { $0 },
        send: sendKey, session: sessionOn(), changing: changing()))
  }
  func stop() {
    systemChords.register([])
    guard let port else { return }
    if CFMachPortIsValid(port) {
      CGEvent.tapEnable(tap: port, enable: false)
    }
    if let source {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
      CFRunLoopSourceInvalidate(source)
    }
    CFMachPortInvalidate(port)
    self.port = nil
    source = nil
    ignoreUp = nil
    snapHeld = nil
    takenButton = nil
    releaseSend(at: nil)
    if recordHold.held != nil { onRecordHold(.finish) }
    recordHold = RecordHold()
    pending?.cancel()
    pending = nil
    router = ShortcutRouter()
    hold = HoldShortcut()
    resetAgent()
    resetJobHold()
    resetHighlight()
    releaseHeldTake()
  }
  func endLearn() {
    learn = nil
    learnButton = nil
    learnMods = 0
    pending?.cancel()
    hold = HoldShortcut()
    router = ShortcutRouter()
    resetAgent()
    resetJobHold()
    resetHighlight()
  }
}

/// Global chords delivered by the system itself, independent of the event tap.
final class SystemChords {
  var onPress: (BindingKey) -> Void = { _ in }
  var onRelease: (BindingKey) -> Void = { _ in }
  private var chords = [BindingKey](), references = [EventHotKeyRef]()
  private var handler: EventHandlerRef?
  private let signature: OSType = 0x4F53_504B  // OSPK

  func register(_ wanted: [BindingKey]) {
    guard wanted != chords else { return }
    references.forEach { UnregisterEventHotKey($0) }
    references = []
    chords = wanted
    guard !wanted.isEmpty else { return }
    installHandler()
    for (index, chord) in wanted.enumerated() {
      guard let key = chord.key else { continue }
      let mods =
        (chord.mods & 1 != 0 ? controlKey : 0) | (chord.mods & 2 != 0 ? optionKey : 0)
        | (chord.mods & 4 != 0 ? shiftKey : 0) | (chord.mods & 8 != 0 ? cmdKey : 0)
      var reference: EventHotKeyRef?
      let status = RegisterEventHotKey(
        UInt32(key), UInt32(mods), EventHotKeyID(signature: signature, id: UInt32(index)),
        GetApplicationEventTarget(), 0, &reference)
      if status == noErr, let reference { references.append(reference) }
    }
  }
  private func installHandler() {
    guard handler == nil else { return }
    let kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map {
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
    }
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context in
        let me = Unmanaged<SystemChords>.fromOpaque(context!).takeUnretainedValue()
        var id = EventHotKeyID()
        guard
          GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
            MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
          id.signature == me.signature, me.chords.indices.contains(Int(id.id))
        else { return OSStatus(eventNotHandledErr) }
        let chord = me.chords[Int(id.id)]
        if GetEventKind(event) == UInt32(kEventHotKeyReleased) {
          me.onRelease(chord)
        } else {
          me.onPress(chord)
        }
        return noErr
      }, kinds.count, kinds, Unmanaged.passUnretained(self).toOpaque(), &handler)
  }
  deinit {
    references.forEach { UnregisterEventHotKey($0) }
    if let handler { RemoveEventHandler(handler) }
  }
}
