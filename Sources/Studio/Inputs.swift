import AVFoundation
import AppKit
import CoreAudio
import SwiftUI

/// A microphone or camera that was chosen. The name is kept to say which one is missing.
struct InputDevice: Codable, Hashable, Identifiable {
  let id: String, name: String
}
extension InputDevices {
  static let cameraTypes: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .external, .continuityCamera]
}
enum InputKind: String, CaseIterable {
  case microphone = "Microphone", camera = "Camera"
  var icon: String { self == .microphone ? "mic" : "web.camera" }
}

/// What is connected now, and what macOS uses when nothing is chosen.
struct InputDevices: Equatable {
  var microphones = [InputDevice](), cameras = [InputDevice]()
  var macMicrophone = "", macCamera = ""

  subscript(kind: InputKind) -> [InputDevice] { kind == .microphone ? microphones : cameras }
  func mac(_ kind: InputKind) -> String { kind == .microphone ? macMicrophone : macCamera }

  /// Core Audio can take a while to answer, so never ask on the main thread.
  static func now() -> InputDevices {
    func list(_ types: [AVCaptureDevice.DeviceType], _ media: AVMediaType) -> [InputDevice] {
      AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: media, position: .unspecified)
        .devices.map { InputDevice(id: $0.uniqueID, name: $0.localizedName) }
    }
    return InputDevices(
      microphones: list([.microphone], .audio),
      cameras: list(cameraTypes, .video),
      macMicrophone: AVCaptureDevice.default(for: .audio)?.localizedName ?? "",
      macCamera: AVCaptureDevice.default(for: .video)?.localizedName ?? "")
  }
  /// Core Audio's number for a microphone. Nil when it is not connected.
  static func audioDevice(_ id: String) -> AudioDeviceID? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var name = id as CFString
    var device = AudioDeviceID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioDeviceID>.size)
    let status = withUnsafeMutablePointer(to: &name) {
      AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), $0,
        &size, &device)
    }
    return status == noErr && device != kAudioObjectUnknown ? device : nil
  }
}

/// The microphone and camera are OpenCapture's own choice. Without one it uses what the Mac uses.
extension Studio {
  func chosen(_ kind: InputKind) -> InputDevice? {
    kind == .microphone ? library.preferences.microphone : library.preferences.camera
  }
  /// The one that is used now. A chosen one that is not connected leaves it to the Mac.
  func inputName(_ kind: InputKind) -> String {
    if let chosen = chosen(kind), inputs[kind].contains(where: { $0.id == chosen.id }) { return chosen.name }
    return kind == .microphone ? microphoneName() : inputs.mac(.camera)
  }
  /// Nil goes back to what the Mac uses. A recording goes on with the new microphone.
  func choose(_ kind: InputKind, _ device: InputDevice?) {
    guard chosen(kind) != device else { return }
    if kind == .microphone { library.preferences.microphone = device } else { library.preferences.camera = device }
    save()
    if kind == .microphone { recorder.choose(device?.id) } else { restartFace(to: device?.id) }
  }
  func refreshInputs() {
    let find = findInputs
    Task {
      let found = await Task.detached { find() }.value
      if found != inputs { inputs = found }
    }
  }

  func inputMenu(_ kind: InputKind) -> NSMenu {
    let menu = NSMenu(title: kind.rawValue)
    menu.autoenablesItems = false
    let filming = snapState == .filming
    if kind == .camera {
      let on = library.preferences.snapFace == true
      let face = ActionItem("Show my face in videos") { [weak self] in self?.setFace(!on) }
      face.state = on ? .on : .off
      face.isEnabled = !filming
      menu.addItem(face)
      menu.addItem(.separator())
    }
    if filming, kind == .microphone {
      let note = NSMenuItem(title: "Starts with the next video", action: nil, keyEquivalent: "")
      note.isEnabled = false
      menu.addItem(note)
    }
    let now = chosen(kind), mac = kind == .microphone ? microphoneName() : inputs.mac(.camera)
    func add(_ title: String, _ device: InputDevice?) {
      let item = ActionItem(title) { [weak self] in self?.choose(kind, device) }
      item.state = now?.id == device?.id ? .on : .off
      menu.addItem(item)
    }
    add(mac.isEmpty ? "Same as Mac" : "Same as Mac (\(mac))", nil)
    for device in inputs[kind] { add(device.name, device) }
    if let now, !inputs[kind].contains(where: { $0.id == now.id }) { add("\(now.name) (not connected)", now) }
    if kind == .microphone {
      menu.addItem(.separator())
      menu.addItem(ActionItem("Sound Settings…") { [weak self] in self?.openSoundSettings() })
    }
    return menu
  }

  /// The arrow beside your face in the recording bar: the cameras that are connected now.
  func faceMenu() -> NSMenu {
    let menu = NSMenu(title: InputKind.camera.rawValue)
    menu.autoenablesItems = false
    let cameras = inputs.cameras
    func there(_ id: String?) -> String? { cameras.first { $0.id == id }?.id }
    let ticked =
      there(faceOn ? faceSource?.camera : nil) ?? there(chosen(.camera)?.id)
      ?? (cameras.first { $0.name == inputs.macCamera } ?? cameras.first)?.id
    for device in cameras {
      let item = ActionItem(device.name) { [weak self] in self?.chooseFace(device) }
      item.state = device.id == ticked ? .on : .off
      menu.addItem(item)
    }
    if cameras.isEmpty {
      let none = NSMenuItem(title: "No camera connected", action: nil, keyEquivalent: "")
      none.isEnabled = false
      menu.addItem(none)
    }
    return menu
  }
  /// The video switches to it, and you are in it if you were not.
  func chooseFace(_ device: InputDevice) {
    let was = faceOn
    choose(.camera, device)
    // Also when it was the chosen one already, and another stands in for it.
    if was { restartFace(to: device.id) } else { putFace(true) }
  }
  /// The list is read first, so a camera that was just plugged in is in it.
  func openFaceMenu(_ view: NSView) {
    let find = findInputs
    Task {
      inputs = await Task.detached { find() }.value
      openInputMenu(faceMenu(), view)
    }
  }

  /// A right-click on the widget, whatever it shows.
  func widgetMenu() -> NSMenu {
    let menu = NSMenu(title: "OpenCapture")
    menu.autoenablesItems = false
    for kind in InputKind.allCases {
      let item = NSMenuItem(title: kind.rawValue, action: nil, keyEquivalent: "")
      item.image = NSImage(systemSymbolName: kind.icon, accessibilityDescription: nil)
      item.submenu = inputMenu(kind)
      menu.addItem(item)
    }
    menu.addItem(.separator())
    if remaining > 0 { menu.addItem(ActionItem("Undo Last Paste") { [weak self] in self?.undo() }) }
    if pastedShelf != nil {
      menu.addItem(ActionItem("Bring Back Last Prompt") { [weak self] in self?.bringBack() })
    }
    menu.addItem(ActionItem("Give Feedback…") { [weak self] in self?.openNote() })
    menu.addItem(ActionItem("Settings…") { [weak self] in self?.openFromWidget(.settings) })
    menu.addItem(ActionItem("Quit OpenCapture") { NSApp.terminate(nil) })
    return menu
  }
}

final class ActionItem: NSMenuItem {
  private let run: () -> Void
  init(_ title: String, _ run: @escaping () -> Void) {
    self.run = run
    super.init(title: title, action: #selector(act), keyEquivalent: "")
    target = self
  }
  @available(*, unavailable) required init(coder: NSCoder) { fatalError() }
  @objc private func act() { run() }
}

/// A button that opens the microphones or cameras. An AppKit menu, because a SwiftUI one is
/// built again each time the clock of a recording moves.
struct InputButton<Label: View>: View {
  let s: Studio, kind: InputKind
  @ViewBuilder var label: Label
  @ViewState private var anchor = MenuAnchor()
  var body: some View {
    Button {
      guard let view = anchor.view else { return }
      s.openInputMenu(s.inputMenu(kind), view)
    } label: {
      label
    }.background(MenuAnchorView(anchor: anchor).accessibilityHidden(true))
      .accessibilityLabel("\(kind.rawValue), \(s.inputName(kind)). Change")
  }
}
/// The small arrow beside your face in the recording bar.
struct CameraArrow: View {
  let s: Studio
  static let width: CGFloat = 14
  @ViewState private var anchor = MenuAnchor()
  var body: some View {
    Button {
      if let view = anchor.view { s.openFaceMenu(view) }
    } label: {
      Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
        .foregroundStyle(.white.opacity(0.7))
        .frame(width: Self.width, height: 34).contentShape(Rectangle())
    }.background(MenuAnchorView(anchor: anchor).accessibilityHidden(true))
      .tip(Tip("Choose a camera")).accessibilityLabel("Choose a camera")
  }
}
private final class MenuAnchor { weak var view: NSView? }
private struct MenuAnchorView: NSViewRepresentable {
  final class Anchor: NSView { override func hitTest(_ point: NSPoint) -> NSView? { nil } }
  let anchor: MenuAnchor
  func makeNSView(context: Context) -> NSView { Anchor() }
  func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}
