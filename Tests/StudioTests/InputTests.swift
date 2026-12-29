import AVFoundation
import AppKit
import SwiftUI
import Testing

@testable import Studio

/// The microphone and camera are chosen on the widget.
@MainActor struct InputTests {
  private let desk = InputDevice(id: "desk", name: "Desk Microphone")
  private let head = InputDevice(id: "head", name: "Headset")
  private let web = InputDevice(id: "web", name: "Web Camera")
  private func bench() -> SnapBench {
    let b = SnapBench()
    b.s.microphoneName = { "Mac Microphone" }
    b.s.inputs = InputDevices(
      microphones: [desk, head], cameras: [web], macMicrophone: "Mac Microphone", macCamera: "Mac Camera")
    return b
  }
  private func press(_ menu: NSMenu, _ title: String) throws {
    let index = menu.indexOfItem(withTitle: title)
    try #require(index >= 0, "\(title) in \(menu.items.map(\.title))")
    menu.performActionForItem(at: index)
  }
  private func ticked(_ menu: NSMenu) -> [String] { menu.items.filter { $0.state == .on }.map(\.title) }

  @Test func aRightClickChoosesTheMicrophoneAndTheCamera() throws {
    let b = bench(), s = b.s
    defer { b.end() }
    let menu = s.widgetMenu()
    #expect(menu.items.prefix(2).map(\.title) == ["Microphone", "Camera"])
    let microphones = try #require(menu.items[0].submenu), cameras = try #require(menu.items[1].submenu)
    #expect(ticked(microphones) == ["Same as Mac (Mac Microphone)"])
    #expect(ticked(cameras) == ["Same as Mac (Mac Camera)"])
    try press(microphones, "Headset")
    try press(cameras, "Web Camera")
    #expect(s.library.preferences.microphone == head && s.library.preferences.camera == web)
    #expect(s.recorder.chosen == "head")
    #expect(s.inputName(.microphone) == "Headset" && s.inputName(.camera) == "Web Camera")
    #expect(ticked(s.inputMenu(.microphone)) == ["Headset"] && ticked(s.inputMenu(.camera)) == ["Web Camera"])
    try press(s.inputMenu(.microphone), "Same as Mac (Mac Microphone)")
    #expect(s.library.preferences.microphone == nil && s.recorder.chosen == nil)
  }
  @Test func theChoiceIsSavedAndOldLibrariesStillOpen() throws {
    let b = bench()
    defer { b.end() }
    try Files.dir(b.folder)
    b.s.choose(.microphone, head)
    b.s.writer.flush()
    let saved = try JSONDecoder().decode(
      Library.self, from: Data(contentsOf: b.folder.appendingPathComponent("Library.json")))
    #expect(saved.preferences.microphone == head && saved.preferences.camera == nil)
    var old = try #require(
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(Preferences())) as? [String: Any])
    old["microphone"] = nil
    let opened = try JSONDecoder().decode(
      Preferences.self, from: JSONSerialization.data(withJSONObject: old))
    #expect(opened.microphone == nil && opened.camera == nil)
  }
  @Test func aMissingDeviceIsNamedAndTheMacsIsUsed() {
    let b = bench(), s = b.s
    defer { b.end() }
    s.choose(.microphone, head)
    s.inputs.microphones = [desk]
    #expect(s.inputName(.microphone) == "Mac Microphone")
    #expect(ticked(s.inputMenu(.microphone)) == ["Headset (not connected)"])
    s.inputs.microphones = [desk, head]
    #expect(s.inputName(.microphone) == "Headset")
  }
  @Test func theFaceSwitchIsWithTheCameras() throws {
    let b = bench(), s = b.s
    defer { b.end() }
    s.cameraAccess = { .authorized }
    try press(s.inputMenu(.camera), "Show my face in videos")
    #expect(s.library.preferences.snapFace == true)
    #expect(ticked(s.inputMenu(.camera)).first == "Show my face in videos")
    // A video keeps the microphone it began with, and the menu says so. The camera can change.
    s.snapState = .filming
    let menu = s.inputMenu(.camera)
    #expect(menu.items.first?.isEnabled == false)
    #expect(menu.indexOfItem(withTitle: "Starts with the next video") < 0)
    #expect(s.inputMenu(.microphone).indexOfItem(withTitle: "Starts with the next video") == 0)
    s.snapState = .off
  }
  @Test func theOtherCommandsAreStillThere() {
    let b = bench(), s = b.s
    defer { b.end() }
    #expect(s.widgetMenu().items.suffix(3).map(\.title) == ["Give Feedback…", "Settings…", "Quit OpenCapture"])
    s.remaining = 4
    s.pastedShelf = Shelf(text: "Why?")
    let titles = s.widgetMenu().items.map(\.title)
    #expect(titles.contains("Undo Last Paste") && titles.contains("Bring Back Last Prompt"))
  }
  @Test func connectedDevicesAreReadWhenThePointerComes() async throws {
    let b = bench(), found = InputDevices(microphones: [desk], cameras: [web])
    defer { b.end() }
    b.s.findInputs = { found }
    b.s.hoverWidget(true)
    try await b.until { b.s.inputs == found }
  }

  /// A real right-click and a real click, on a panel nobody can see.
  @Test func clicksOpenTheMenus() async throws {
    let b = bench(), s = b.s
    defer { b.end() }
    s.findInputs = { [inputs = s.inputs] in inputs }
    s.showsQuickSettings = true
    let size = WidgetSize.of(s)
    let panel = DockPanel(
      contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.alphaValue = 0
    panel.contentView = WidgetHost(rootView: Indicator(s: s))
    panel.menuForRightClick = { s.widgetMenu() }
    panel.orderFrontRegardless()
    defer { panel.close() }
    panel.contentView?.layoutSubtreeIfNeeded()
    try await Task.sleep(nanoseconds: 80_000_000)
    // Which menu a click asks for. An open one runs an event loop of its own, and that ends the
    // whole test run early, with no failure to see.
    var opened = [String]()
    panel.openMenu = { menu, _, _ in opened.append(menu.title) }
    s.openInputMenu = { menu, _ in opened.append(menu.title) }
    func send(_ types: [NSEvent.EventType], _ x: CGFloat, _ y: CGFloat, _ flags: NSEvent.ModifierFlags = [])
      async throws
    {
      for type in types {
        panel.sendEvent(
          try #require(
            NSEvent.mouseEvent(
              with: type, location: NSPoint(x: x, y: y), modifierFlags: flags, timestamp: s.uptime,
              windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
      }
      try await Task.sleep(nanoseconds: 80_000_000)
    }
    try await send([.rightMouseDown], size.width / 2, 21)
    try await send([.leftMouseDown], size.width / 2, 21, .control)
    #expect(opened == ["OpenCapture", "OpenCapture"])
    // Up from the foot of the box: 6 of space, All settings, Feedback, the line, Camera and
    // Microphone.
    let right = (size.width + QuickSettings.width) / 2 - 40, foot = size.height - QuickSettings.height
    opened = []
    for up in stride(from: foot + 65, to: size.height - 10, by: 10) {
      try await send([.leftMouseDown, .leftMouseUp], right, up)
      if opened.count > 1, Set(opened).count == 2 { break }
      guard s.showsQuickSettings else { break }
    }
    #expect(Set(opened) == ["Camera", "Microphone"])
    #expect(!s.noting)
    try await send([.leftMouseDown, .leftMouseUp], right, foot + 43)
    #expect(s.noting && !s.showsQuickSettings && WidgetSize.shows(s) == .note)
  }

  /// The same take goes on, whatever happens to the microphone.
  @Test func aTakeGoesOnWithAnotherMicrophone() async throws {
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("OpenCapture-input-" + UUID().uuidString)
    try Files.dir(folder)
    defer { try? Files.fm.removeItem(at: folder) }
    let recorder = Recorder(), take = folder.appendingPathComponent("take.wav")
    recorder.fixtureInput = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("Verification/Audio/dictation-2.wav")
    let connected = Connected(["head": 7])
    recorder.find = { connected[$0] }
    var failures = 0
    recorder.onFailure = { _ in failures += 1 }
    recorder.start(take) { #expect($0 == nil) }
    func engine(after old: AVAudioEngine?) async throws -> AVAudioEngine {
      for _ in 0..<200 where recorder.engine == nil || recorder.engine === old {
        try await Task.sleep(nanoseconds: 10_000_000)
      }
      let next = try #require(recorder.engine)
      #expect(next !== old)
      return next
    }
    let first = try await engine(after: nil)
    try await Task.sleep(nanoseconds: 400_000_000)
    let before = recorder.elapsed
    recorder.choose("head")
    let second = try await engine(after: first)
    // The same choice again, and one that is not connected, change nothing that is heard.
    recorder.choose("head")
    recorder.reconnectIfStopped()
    try await Task.sleep(nanoseconds: 300_000_000)
    #expect(recorder.engine === second)
    // Unplugged, and plugged in again under another number.
    connected["head"] = nil
    recorder.reconnectIfStopped()
    let third = try await engine(after: second)
    recorder.choose("gone")
    try await Task.sleep(nanoseconds: 200_000_000)
    #expect(recorder.engine === third)
    recorder.choose("head")
    connected["head"] = 9
    recorder.reconnectIfStopped()
    _ = try await engine(after: third)
    try await Task.sleep(nanoseconds: 300_000_000)
    let total = recorder.elapsed
    #expect(total > before + 0.5 && failures == 0)
    recorder.stop()
    let file = try AVAudioFile(forReading: take)
    #expect(abs(Double(file.length) / file.processingFormat.sampleRate - total) < 0.05)
  }
}
private final class Connected: @unchecked Sendable {
  private let lock = NSLock()
  private var devices: [String: AudioDeviceID]
  init(_ devices: [String: AudioDeviceID]) { self.devices = devices }
  subscript(_ id: String) -> AudioDeviceID? {
    get { lock.withLock { devices[id] } }
    set { lock.withLock { devices[id] = newValue } }
  }
}
