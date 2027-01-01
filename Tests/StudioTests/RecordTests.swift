import AVFoundation
import AppKit
import DictationCore
import Testing

@testable import Studio

/// The record keys, pictures during a video and the three choices of the picker.
@MainActor struct RecordTests {
  private func bench(on: Bool = false) -> (SnapBench, FakeCamera) {
    let b = SnapBench(), camera = FakeCamera()
    b.s.pointerScreen = { NSScreen.screens[0] }
    b.s.faceSource = camera
    b.s.cameraAccess = { .authorized }
    b.s.askCamera = { false }
    b.s.onFace = { $0 == nil ? nil : 4242 }
    if on { b.s.library.preferences.snapFace = true }
    return (b, camera)
  }
  private func recording(_ b: SnapBench, face: Bool? = nil) async throws {
    b.s.record(face: face)
    try await b.until { b.s.snapFilmRunning }
  }
  private func finished(_ b: SnapBench) async throws {
    try await b.until { b.s.snapState == .off && b.s.shownSnap != nil }
  }
  private func pictures(_ b: SnapBench) -> [Snap] { b.s.snaps.snaps.filter { $0.kind == .picture } }

  // MARK: The record keys

  @Test func oneKeyStartsAtOnceAndFinishes() async throws {
    let (b, camera) = bench()
    defer { b.end() }
    b.s.record()
    #expect(b.s.snapState == .filming && b.picker.done == nil)
    try await b.until { b.s.snapFilmRunning }
    b.s.record()
    try await finished(b)
    #expect(b.s.shownSnap?.kind == .video && b.film.stopped == 1 && camera.starts == 0)
  }
  @Test func anOpenPickerClosesAndItRecords() async throws {
    let (b, _) = bench()
    defer { b.end() }
    b.s.snap()
    #expect(b.s.snapState == .picking)
    b.s.record()
    #expect(b.s.snapState == .filming && b.picker.done == nil)
    try await b.until { b.s.snapFilmRunning }
    // Either key finishes it.
    b.s.record(face: true)
    try await finished(b)
  }
  @Test func theFaceKeyIsForThisVideoOnlyAndScreenKeyFollowsSavedChoice() async throws {
    let (b, camera) = bench()
    defer { b.end() }
    try await recording(b, face: true)
    #expect(camera.on && b.s.filmsFace && b.film.face != nil)
    #expect(b.s.library.preferences.snapFace == nil)
    b.s.record()
    try await finished(b)
    #expect(!camera.on && b.s.faceNote == nil && b.s.library.preferences.snapFace == nil)
    b.s.dismissReceipt()
    try await recording(b)
    #expect(!camera.on && camera.starts == 1 && !b.s.filmsFace)
    b.s.record()
    try await finished(b)
    // The ordinary screen key follows the saved camera choice.
    b.s.library.preferences.snapFace = true
    b.s.dismissReceipt()
    try await recording(b)
    #expect(camera.on && camera.starts == 2 && b.s.filmsFace)
    b.s.record()
    try await finished(b)
    #expect(b.s.library.preferences.snapFace == true)
    b.s.dismissReceipt()
    try await recording(b, face: true)
    #expect(camera.on && b.s.filmsFace)
    b.s.record()
    try await finished(b)
    #expect(b.s.library.preferences.snapFace == true)
  }

  @Test func thePickerAndOrdinaryScreenKeyRememberCameraChoice() async throws {
    for on in [false, true] {
      let (b, camera) = bench(on: on)
      defer { b.end() }
      try Files.dir(b.folder)
      b.s.setFace(on)
      b.s.writer.flush()
      b.s.library = try JSONDecoder().decode(
        Library.self, from: Data(contentsOf: b.folder.appendingPathComponent("Library.json")))
      #expect(b.s.library.preferences.snapFace == (on ? true : nil))
      try await recording(b)
      #expect(b.s.filmsFace == on && camera.on == on)
      b.s.record()
      try await finished(b)
      b.s.dismissReceipt()
      b.s.startSnap(video: true)
      #expect(b.picker.offered?.camera == on)
      b.picker.choose(SnapChoice(target: b.anywhere, video: true))
      try await b.until { b.s.snapFilmRunning }
      #expect(b.s.filmsFace == on && camera.on == on)
      b.s.record()
      try await finished(b)
    }
  }
  @Test func theCameraIsAskedBeforeTheVideoAndNeverBlocksIt() async throws {
    for answer in [true, false] {
      let (b, camera) = bench()
      defer { b.end() }
      var access = AVAuthorizationStatus.notDetermined, asked = 0
      b.s.cameraAccess = { access }
      b.s.askCamera = {
        asked += 1
        access = answer ? .authorized : .denied
        return answer
      }
      b.s.record(face: true)
      // Nothing is recorded until the question is answered, and a second press asks nothing more.
      #expect(b.s.snapState == .off)
      b.s.record(face: true)
      try await b.until { b.s.snapFilmRunning }
      #expect(asked == 1 && camera.on == answer && (b.s.faceNote == nil) == answer)
      #expect(b.s.library.preferences.snapFace == nil)
    }
    let (b, camera) = bench()
    defer { b.end() }
    b.s.cameraAccess = { .denied }
    try await recording(b, face: true)
    #expect(!camera.on && b.s.faceNote == "Camera not allowed · screen only")
  }
  @Test func withoutScreenRecordingItSaysSo() {
    let (b, _) = bench()
    defer { b.end() }
    b.s.screenAllowed = { false }
    b.s.record()
    #expect(b.s.snapState == .off && b.s.receipt == "Allow Screen Recording, then snap again")
  }
  /// While you speak it adds the screen. See EyesTests.
  @Test func whileWordsAreBeingMadeNothingStarts() {
    let (b, _) = bench()
    defer { b.end() }
    for phase in [Phase.transcribing, .cleaning] {
      b.s.phase = phase
      b.s.record()
      #expect(b.s.snapState == .off && b.s.eyesWaiting == nil)
    }
    b.s.phase = .idle
  }

  // MARK: Pictures during a video

  @Test func picturesAreSavedAndTheVideoGoesOn() async throws {
    let (b, _) = bench()
    defer { b.end() }
    try await recording(b)
    b.s.snap()
    b.s.snap()
    b.s.pictureWhileFilming()
    try await b.until { pictures(b).count == 3 && b.s.filmPictures.isEmpty }
    #expect(b.s.snapState == .filming && b.film.stopped == 0 && b.s.shownSnap == nil)
    #expect(!b.s.showsResult && b.s.filmNote == "Picture saved")
    #expect(WidgetSize.shows(b.s) == .filming)
    b.s.filmNoteUntil = 0
    b.s.tick(interactive: false)
    #expect(b.s.filmNote == nil)
    b.s.record()
    try await finished(b)
    #expect(b.s.shownSnap?.kind == .video)
  }
  @Test func aPictureThatFailsIsSaidAndTheCameraNoteStays() async throws {
    let (b, _) = bench()
    defer { b.end() }
    b.s.cameraAccess = { .denied }
    try await recording(b, face: true)
    let note = b.s.faceNote, one = WidgetSize.recording(b.s).height
    b.s.snapPicture = { _, _ in throw Issue("No") }
    b.s.snap()
    try await b.until { b.s.filmNote != nil }
    #expect(b.s.filmNote == "Couldn't save the picture" && b.s.faceNote == note)
    #expect(WidgetSize.recording(b.s).height == one + FaceNotePill.height + 6)
    #expect(b.s.snapState == .filming)
  }
  @Test func theSaveQuestionIsLeftAlone() async throws {
    let (b, _) = bench()
    defer { b.end() }
    try await recording(b)
    b.s.snapStarted = b.s.uptime - 60
    b.s.cancelSnap()
    #expect(b.s.snapAsks)
    b.s.snap()
    try await b.until { pictures(b).count == 1 }
    #expect(b.s.snapAsks && b.s.snapState == .filming)
  }
  @Test func aPictureStillBeingTakenIsNotLost() async throws {
    for quit in [false, true] {
      let (b, _) = bench()
      defer { b.end() }
      b.s.snapPicture = { _, _ in
        try await Task.sleep(nanoseconds: 200_000_000)
        return snapImage()
      }
      try await recording(b)
      b.s.snap()
      if quit {
        await b.s.shutdown()
      } else {
        b.s.record()
        try await b.until { pictures(b).count == 1 }
        try await finished(b)
        #expect(b.s.shownSnap?.kind == .video)
      }
      #expect(pictures(b).count == 1 && b.s.snaps.snaps.count == 2)
    }
  }
  /// A picture that could not go into its folder while the video was moving is not the video's news.
  @Test func aPictureDoesNotMakeAVideoClaimTheWrongFolder() async throws {
    let (b, _) = bench()
    defer { b.end() }
    let videos = b.folder.appendingPathComponent("videos")
    let pictures = b.folder.appendingPathComponent("gone")
    for folder in [videos, pictures] { try Files.dir(folder) }
    try b.s.snaps.choose(pictures, for: .picture)
    try b.s.snaps.choose(videos, for: .video)
    try FileManager.default.removeItem(at: pictures)
    let file = try b.s.snaps.newFile(.video)
    try Data(count: 1_000_000).write(to: file)
    var taken = false
    b.s.snaps.whileMoving = {
      _ = try? b.s.snaps.add(snapImage())
      #expect(b.s.snaps.missed != nil)
      taken = true
    }
    let placed = await b.s.snaps.place(file, .video)
    #expect(taken)
    #expect(placed.deletingLastPathComponent().path == videos.path && b.s.snaps.missed == nil)
  }
  @Test func inASessionTheKeysPutThingsIntoIt() async throws {
    let (b, camera) = bench()
    defer { b.end() }
    let s = b.s
    try Files.dir(b.folder.appendingPathComponent("Temporary"))
    s.shelfFolder.root = b.folder.appendingPathComponent("shelf")
    s.recorder.fixtureInput = DraftTests.speech
    s.ready = true
    s.agentGesture(.lock)
    try await b.until { s.inSession }
    try await recording(b, face: true)
    #expect(s.captured.map(\.video) == [true] && camera.on && s.library.preferences.snapFace == nil)
    s.snap()
    try await b.until { s.captured.count == 2 && s.captured[1].url != nil }
    #expect(s.snapState == .filming && s.filmNote == nil)
    s.clickEyes()
    try await b.until { s.snapState == .off && s.captured[0].url != nil }
    #expect(s.inSession && s.phase == .recording)
    s.discard()
  }

  // MARK: The picker

  @Test func theThreeChoicesAndTheirKeys() {
    let bar = SnapBarModel()
    var changes = [[Bool]]()
    bar.changed = { changes.append([$0, $1]) }
    #expect(SnapBarChoice.allCases.map(\.name) == ["Picture", "Video", "Video + face"])
    #expect(["p", "v", "c", "f", "x"].map { SnapBarChoice(key: $0) }
      == [.picture, .video, .videoWithFace, .videoWithFace, nil])
    bar.pick(.videoWithFace)
    #expect(bar.choice == .videoWithFace)
    bar.pick(.picture)
    #expect(bar.choice == .picture && bar.camera)
    bar.pick(.video)
    bar.pick(.video)
    #expect(changes == [[true, true], [false, true], [true, false]])
  }
  /// Somebody who once filmed must not film again when they want a picture.
  @Test func thePickerAlwaysOpensOnAPicture() async throws {
    let (b, _) = bench()
    defer { b.end() }
    b.s.snap()
    #expect(b.picker.offered?.video == false)
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    b.s.record()
    try await finished(b)
    b.s.snap()
    #expect(b.picker.offered?.video == false)
    b.picker.choose(nil)
    // Only what asks for a video opens on one.
    b.s.startSnap(video: true)
    #expect(b.picker.offered?.video == true)
    b.picker.choose(nil)
  }

  // MARK: The pill

  @Test func thePillOfAVideoHasFourButtons() async throws {
    let (b, _) = bench()
    defer { b.end() }
    try await recording(b)
    let width = RecordingPill.width(b.s)
    // Your face and the arrow to the cameras are two of them.
    let expected: CGFloat = 14 + 7 + 24 + 56 + 38 + 2 * 10 + 6 + 4 * 28 + 28 + 14
    #expect(width == expected)
    #expect(RecordingPill.cancelCenter(b.s) == width - 7 - 28 * 1.5)
  }
}
