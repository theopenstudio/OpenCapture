import AVFoundation
import AppKit
import DictationCore
import Testing

@testable import Studio

/// A display that is not there, so these run on a Mac with one.
final class PretendScreen: NSScreen {
  let id: CGDirectDisplayID, place: CGRect
  init(_ id: CGDirectDisplayID, _ place: CGRect) {
    (self.id, self.place) = (id, place)
    super.init()
  }
  override var frame: NSRect { place }
  override var localizedName: String { "Display \(id)" }
  override var visibleFrame: NSRect { place.insetBy(dx: 0, dy: 20) }
  override var deviceDescription: [NSDeviceDescriptionKey: Any] { [.init("NSScreenNumber"): id] }
}

@MainActor struct FollowDisplayTests {
  let left = PretendScreen(71, CGRect(x: 0, y: 0, width: 1920, height: 1080))
  let right = PretendScreen(72, CGRect(x: 1920, y: 0, width: 1080, height: 1920))

  /// The pointer is on the left of two displays.
  private func bench() -> SnapBench {
    let b = SnapBench()
    b.s.screens = { [left, right] }
    b.s.pointerScreen = { left }
    return b
  }
  private func settle(_ b: SnapBench, on screen: NSScreen) async throws {
    b.s.pointerScreen = { screen }
    let end = b.s.uptime + DisplayFollower.settle + 0.1
    while b.s.uptime < end {
      b.s.tick(interactive: false)
      try await Task.sleep(for: .milliseconds(10))
    }
    // A busy Mac can sleep past the end. The app keeps looking, so look once more.
    b.s.tick(interactive: false)
  }

  @Test func theVideoGoesWhereThePointerSettlesAndBack() async throws {
    let b = bench()
    defer { b.end() }
    b.s.record()
    try await b.until { b.s.snapFilmRunning }
    #expect(b.film.mayMoves == 1)
    try await settle(b, on: left)
    #expect(b.film.moved.isEmpty)
    try await settle(b, on: right)
    try await b.until { b.film.moved == [72] }
    try await settle(b, on: left)
    try await b.until { b.film.moved == [72, 71] }
    #expect(b.s.diagnostics.recent().filter { $0.event == .filmMoved }.count == 2)
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
    // One video, not one for each display.
    #expect(b.film.stopped == 1 && b.s.snaps.snaps.count == 1 && b.s.filmDisplay == nil)
  }
  @Test func brushingTheEdgeStays() async throws {
    let b = bench()
    defer { b.end() }
    b.s.record()
    try await b.until { b.s.snapFilmRunning }
    for screen in [right, left, right, left, right, left] {
      b.s.pointerScreen = { screen }
      // Without a pause, or a busy Mac could make this a long stay.
      for _ in 0..<5 { b.s.tick(interactive: false) }
    }
    #expect(b.film.moved.isEmpty)
    b.s.dropSnap()
    try await b.until { b.s.snapState == .off }
  }
  /// What someone picked is what they get, and one display leaves nothing to follow.
  @Test func aPickedDisplayAndASingleOneStay() async throws {
    let b = bench()
    defer { b.end() }
    b.s.snap()
    b.picker.choose(SnapChoice(target: .screen(left), video: true))
    try await b.until { b.s.snapFilmRunning }
    try await settle(b, on: right)
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
    b.s.screens = { [left] }
    b.s.pointerScreen = { left }
    b.s.record()
    try await b.until { b.s.snapFilmRunning }
    try await settle(b, on: right)
    #expect(b.film.mayMoves == 0 && b.film.moved.isEmpty)
    b.s.finishSnap()
    try await b.until { b.s.snapState == .off }
  }
  @Test func whenItCannotSwitchTheVideoGoesOnAndSaysSo() async throws {
    let b = bench()
    defer { b.end() }
    b.film.refuses = true
    b.s.record()
    try await b.until { b.s.snapFilmRunning }
    try await settle(b, on: right)
    try await b.until { b.s.filmNote == "Still recording the other display" }
    #expect(b.s.snapState == .filming && b.s.snapFilmRunning && b.s.filmDisplay == nil)
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
  }
  @Test func yourFaceComesAlongAndIsNotTornFromYourHand() async throws {
    let b = bench(), camera = FakeCamera()
    defer { b.end() }
    var bounds = [CGRect]()
    b.s.faceSource = camera
    b.s.cameraAccess = { .authorized }
    b.s.onFace = {
      if let place = $0?.bounds { bounds.append(place) }
      return $0 == nil ? nil : 4242
    }
    b.s.record(face: true)
    try await b.until { b.s.snapFilmRunning && b.s.faceCame }
    #expect(bounds.last == left.visibleFrame)
    b.s.moveFace(.standard, done: false)
    camera.send()
    try await settle(b, on: right)
    #expect(b.film.moved.isEmpty)
    b.s.moveFace(.standard, done: true)
    b.s.pointerScreen = { right }
    let end = b.s.uptime + 1
    while b.s.uptime < end, b.film.moved.isEmpty {
      camera.send()
      b.s.tick(interactive: false)
      try await Task.sleep(for: .milliseconds(10))
    }
    try await b.until { bounds.last == right.visibleFrame }
    b.s.finishSnap()
    try await b.until { b.s.snapState == .off }
  }

  /// Two real displays in one file. Nothing of the picture is kept or looked at.
  @Test(.enabled(if: ScreenPicture.allowed && NSScreen.screens.count > 1))
  func realVideoGoesOnWithAnotherDisplay() async throws {
    _ = NSApplication.shared
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("OpenCapture-move-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("one.mp4"), film = SnapFilm(), screens = NSScreen.screens
    var failures = 0
    film.mayMove()
    try await film.start(
      .screen(screens[0]), to: url, sound: false, hidden: [], level: { _ in },
      failed: { _ in failures += 1 })
    try await Task.sleep(for: .seconds(0.6))
    let asked = ProcessInfo.processInfo.systemUptime
    try await film.move(to: screens[1], hidden: [])
    let took = ProcessInfo.processInfo.systemUptime - asked
    try await Task.sleep(for: .seconds(0.6))
    try await film.move(to: screens[0], hidden: [])
    try await Task.sleep(for: .seconds(0.6))
    try await film.stop()
    let asset = AVURLAsset(url: url)
    let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
    let length = try await asset.load(.duration).seconds
    let size = try await track.load(.naturalSize)
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    reader.add(output)
    #expect(reader.startReading())
    var times = [Double]()
    while let frame = output.copyNextSampleBuffer() {
      if frame.numSamples > 0 { times.append(frame.presentationTimeStamp.seconds) }
    }
    let gap = zip(times.dropFirst(), times).map { $0 - $1 }.max() ?? 9
    print("MOVED in", took, "s, video", length, "s, frames", times.count, "longest gap", gap, "s")
    #expect(failures == 0 && reader.status == .completed && length > 1.6 && gap < 0.5)
    let scale = screens[0].backingScaleFactor
    #expect(
      size.width == (screens[0].frame.width * scale).rounded() || size.width <= 4096)
  }
}
