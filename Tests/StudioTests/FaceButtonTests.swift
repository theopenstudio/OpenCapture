import AVFoundation
import AppKit
import SwiftUI
import Testing

@testable import Studio

/// Your face, added to and taken out of a video that records, with the button in the recording bar.
@MainActor struct FaceButtonTests {
  private func bench() -> (SnapBench, FakeCamera) {
    // Menus act only in an app.
    _ = NSApplication.shared
    let b = SnapBench(), camera = FakeCamera()
    b.s.faceSource = camera
    b.s.cameraAccess = { .authorized }
    b.s.askCamera = { false }
    b.s.onFace = { $0 == nil ? nil : 4242 }
    return (b, camera)
  }
  private func recording(_ b: SnapBench) async throws {
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
  }
  private func end(_ b: SnapBench) async throws {
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
    b.end()
  }

  @Test func oneClickAddsYouAndTheNextTakesYouOut() async throws {
    let (b, camera) = bench()
    try await recording(b)
    // Written so that you can join, although you were not asked for.
    #expect(b.film.later === b.s.faceFeed && b.film.face == nil && camera.starts == 0 && !b.s.faceOn)
    camera.waits = true
    b.s.toggleFace()
    #expect(b.s.faceOn && b.s.faceStarting)
    camera.waits = false
    try await b.until { b.s.faceCame }
    #expect(camera.on && !b.s.faceStarting && b.film.shows == [true])
    b.s.toggleFace()
    // Off at once, and nothing of you is left for the video.
    #expect(!camera.on && !b.s.faceOn && b.s.faceRun == nil && b.s.faceFeed.latest(at: FaceFeed.now) == nil)
    try await b.until { b.film.shows == [true, false] }
    #expect(b.s.library.preferences.snapFace == nil && b.s.faceNote == nil)
    #expect(b.film.starts == 1 && b.film.stopped == 0)
    try await end(b)
    #expect(b.s.receipt == "Copied to clipboard")
  }

  @Test func quickClicksEndInTheStateLastAskedFor() async throws {
    for clicks in [4, 5] {
      let (b, camera) = bench()
      try await recording(b)
      camera.slow = true
      for _ in 0..<clicks { b.s.toggleFace() }
      let on = clicks % 2 == 1
      #expect(b.s.faceOn == on)
      try await b.until { camera.on == on && b.s.faceCame == on && b.film.shows.last == on }
      // Nothing that was asked before comes through later.
      try await Task.sleep(nanoseconds: 250_000_000)
      #expect(camera.on == on && b.s.faceOn == on && b.s.faceCame == on && b.s.faceNote == nil)
      #expect(b.film.shows.last == on)
      try await end(b)
      #expect(!camera.on)
    }
  }

  @Test func aClickWhileTheVideoIsStillStartingCounts() async throws {
    let (b, camera) = bench()
    b.film.waits = true
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    b.s.toggleFace()
    b.film.waits = false
    try await b.until { b.s.snapFilmRunning && b.s.faceCame }
    #expect(b.film.face != nil || b.film.shows == [true])
    #expect(camera.on)
    try await end(b)
  }

  @Test func theCameraIsAskedForOnTheFirstClickAndTheVideoGoesOn() async throws {
    for answer in [AVAuthorizationStatus.authorized, .denied] {
      let (b, camera) = bench()
      var allowed = AVAuthorizationStatus.notDetermined, asked = 0, waiting = true
      b.s.cameraAccess = { allowed }
      b.s.askCamera = {
        asked += 1
        while waiting { try? await Task.sleep(nanoseconds: 5_000_000) }
        allowed = answer
        return answer == .authorized
      }
      try await recording(b)
      b.s.toggleFace()
      try await b.until { asked == 1 }
      #expect(b.s.faceStarting && !camera.on && b.s.snapState == .filming)
      waiting = false
      if answer == .authorized {
        try await b.until { camera.on && b.s.faceCame }
      } else {
        try await b.until { b.s.faceNote != nil }
        #expect(b.s.faceNote == "Camera not allowed · screen only" && !b.s.faceOn && camera.starts == 0)
        #expect(b.s.message.contains("Allow Camera in System Settings"))
      }
      #expect(b.film.stopped == 0)
      try await end(b)
    }
  }

  @Test func aRecordingThatCannotDrawYouSaysSo() async throws {
    let (b, camera) = bench()
    b.film.faceless = true
    try await recording(b)
    b.s.toggleFace()
    try await b.until { b.s.faceNote != nil }
    #expect(b.s.faceNote == Studio.faceless && !camera.on && !b.s.faceOn && b.s.snapState == .filming)
    try await end(b)
  }

  @Test func whichCameraIsUsed() {
    let all = ["built-in", "usb", "phone"]
    func pick(_ chosen: String?, _ mac: String?, _ connected: [String], without lost: Set<String> = []) -> String? {
      FaceCamera.pick(chosen: chosen, mac: mac, connected: connected, without: lost)
    }
    #expect(pick("usb", "built-in", all) == "usb")
    // Not connected: the Mac's.
    #expect(pick("gone", "phone", all) == "phone")
    #expect(pick(nil, "phone", all) == "phone")
    // Neither: the first that is connected.
    #expect(pick("gone", nil, all) == "built-in")
    #expect(pick(nil, "gone", ["usb"]) == "usb")
    // One that stopped giving pictures is passed over.
    #expect(pick("usb", "built-in", all, without: ["usb"]) == "built-in")
    #expect(pick("usb", "usb", all, without: ["usb", "built-in"]) == "phone")
    #expect(pick("usb", "usb", ["usb"], without: ["usb"]) == nil)
    #expect(pick("usb", "usb", []) == nil)
  }

  @Test func choosingACameraSwitchesTheRunningVideoAndAddsYou() async throws {
    let (b, camera) = bench()
    let desk = InputDevice(id: "built-in", name: "Built-in"), usb = InputDevice(id: "usb", name: "USB")
    b.s.inputs.cameras = [desk, usb]
    b.s.inputs.macCamera = "Built-in"
    camera.connected = ["built-in", "usb"]
    camera.chosen = nil
    func ticked() -> [String] { b.s.faceMenu().items.filter { $0.state == .on }.map(\.title) }
    func press(_ name: String) throws {
      let menu = b.s.faceMenu()
      let item = try #require(menu.item(withTitle: name))
      menu.performActionForItem(at: menu.index(of: item))
    }
    try await recording(b)
    #expect(b.s.faceMenu().items.map(\.title) == ["Built-in", "USB"] && ticked() == ["Built-in"])
    camera.chosen = "usb"
    try press("USB")
    try await b.until { b.s.faceCame }
    #expect(b.s.faceOn && camera.camera == "usb" && b.s.library.preferences.camera == usb && ticked() == ["USB"])
    let starts = camera.starts
    try press("USB")
    #expect(camera.starts == starts && camera.on)
    camera.chosen = "built-in"
    try press("Built-in")
    #expect(b.s.faceStarting && b.s.faceFeed.latest(at: FaceFeed.now) == nil)
    try await b.until { b.s.faceCame }
    #expect(camera.camera == "built-in" && camera.starts == starts + 1 && b.s.library.preferences.camera == desk)
    #expect(b.film.starts == 1 && b.film.stopped == 0 && b.s.faceNote == nil)
    b.s.inputs.cameras = []
    #expect(b.s.faceMenu().items.map(\.title) == ["No camera connected"])
    try await end(b)
  }

  @Test func anUnpluggedCameraMakesWayForAnotherWithoutAWord() async throws {
    let (b, camera) = bench()
    camera.connected = ["usb", "built-in"]
    camera.chosen = "usb"
    try await recording(b)
    b.s.toggleFace()
    try await b.until { b.s.faceCame }
    #expect(camera.camera == "usb")
    camera.connected = ["built-in"]
    b.s.faceFeed.clear()
    b.s.followFace()
    try await b.until { b.s.faceCame && camera.camera == "built-in" }
    #expect(b.s.faceNote == nil && b.s.faceOn && b.film.stopped == 0)
    try await end(b)
  }

  /// Nothing moves under the pointer when you come or go.
  @Test func theBarIsAsWideWithYouAsWithout() async throws {
    let (b, camera) = bench()
    try await recording(b)
    let s = b.s
    let width = RecordingPill.width(s), cancel = RecordingPill.cancelCenter(s), room = RecordingPill.room(s)
    let size = WidgetSize.of(s)
    camera.waits = true
    s.toggleFace()
    #expect(s.faceStarting && RecordingPill.width(s) == width && RecordingPill.cancelCenter(s) == cancel)
    camera.waits = false
    try await b.until { s.faceCame }
    #expect(RecordingPill.width(s) == width && RecordingPill.cancelCenter(s) == cancel)
    #expect(RecordingPill.room(s) == room && WidgetSize.of(s) == size)
    try await end(b)
    // While only the voice is recorded there is room for the button, at the left of what is there.
    let (other, _) = bench()
    defer { other.end() }
    other.s.phase = .recording
    other.s.recordingLocked = true
    let narrow = RecordingPill.width(other.s), space = RecordingPill.room(other.s)
    #expect(space == narrow + RecordingIcon.pair + RecordingIcon.gap + 42)
    other.s.snapState = .filming
    #expect(RecordingPill.width(other.s) == space && RecordingPill.room(other.s) == space)
  }

  /// Pictures of the bar with you off, on the way and on, when OPENCAPTURE_VIEW_CAPTURES is set.
  @Test func theButtonInEveryState() async throws {
    let (b, camera) = bench()
    let s = b.s
    s.mic = true
    for i in 0..<20 { s.meter.add(0.2 + 0.7 * abs(sin(Double(i)))) }
    try await recording(b)
    s.snapSeconds = 67
    func pill(_ name: String) throws { try drawn(Indicator(s: s), WidgetSize.of(s), "face-" + name) }
    try pill("off")
    camera.waits = true
    s.toggleFace()
    try pill("starting")
    camera.waits = false
    try await b.until { s.faceCame }
    try pill("on")
    try await end(b)
  }
}

/// Draws a view of the app to a file, on nothing.
@MainActor func drawn(_ view: some View, _ size: NSSize, _ name: String) throws {
  guard let folder = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] else { return }
  let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key))
  let window = NSWindow(
    contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size), styleMask: [.borderless],
    backing: .buffered, defer: false)
  window.isReleasedWhenClosed = false
  (window.isOpaque, window.backgroundColor, window.alphaValue) = (false, .clear, 0)
  window.appearance = NSAppearance(named: .darkAqua)
  window.contentView = host
  defer { window.close() }
  host.frame = NSRect(origin: .zero, size: size)
  host.layoutSubtreeIfNeeded()
  RunLoop.current.run(until: Date().addingTimeInterval(0.3))
  let image = try #require(
    NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 3, pixelsHigh: Int(size.height) * 3,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
  image.size = size
  host.cacheDisplay(in: host.bounds, to: image)
  try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
  try image.representation(using: .png, properties: [:])?.write(
    to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
}
