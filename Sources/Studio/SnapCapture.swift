import AVFoundation
import Accelerate
import AppKit
import ScreenCaptureKit

/// Turns a pick into what macOS needs to take its picture or film it.
@MainActor enum SnapCapture {
  static func picture(_ target: SnapTarget, hidden: [CGWindowID]) async throws -> CGImage {
    let (filter, options) = try await source(target, hidden: hidden, video: false)
    return try await SCScreenshotManager.captureImage(
      contentFilter: filter, configuration: options)
  }

  /// For a video everything of OpenCapture is left out, also what opens later, such as the bubble
  /// with your face. Only its ordinary windows and the line stay in. `widget` keeps all of it in, for a demo.
  static func film(
    _ target: SnapTarget, hidden: [CGWindowID], face: Bool, widget: Bool, content known: ScreenContent
  ) async throws -> (SCContentFilter, SCStreamConfiguration) {
    if case .window = target { return try await source(target, hidden: hidden, video: true) }
    if widget { return try await source(target, hidden: hidden, video: true) }
    let showing = ScreenContent.filmed.subtracting(hidden)
    let content = try await known.content(for: target.screen)
    guard let us = content.applications.first(where: { $0.processID == getpid() }) else {
      // Without a window of ours on screen there is nothing to leave out, but a bubble may come.
      guard !face else { throw Issue("The camera bubble could not be left out of the video.") }
      return try await source(target, hidden: hidden, video: true)
    }
    return try source(target, video: true, in: content) { display in
      SCContentFilter(
        display: display, excludingApplications: [us],
        exceptingWindows: content.windows.filter {
          $0.owningApplication?.processID == us.processID && showing.contains($0.windowID)
        })
    }
  }
  static func source(_ target: SnapTarget, hidden: [CGWindowID], video: Bool) async throws -> (
    SCContentFilter, SCStreamConfiguration
  ) {
    let content = try await SCShareableContent.excludingDesktopWindows(
      false, onScreenWindowsOnly: true)
    return try source(target, video: video, in: content) { display in
      SCContentFilter(
        display: display,
        excludingWindows: content.windows.filter { hidden.contains($0.windowID) })
    }
  }
  private static func source(
    _ target: SnapTarget, video: Bool, in content: SCShareableContent,
    whole: (SCDisplay) -> SCContentFilter
  ) throws -> (SCContentFilter, SCStreamConfiguration) {
    let options = SCStreamConfiguration()
    options.showsCursor = video
    let filter: SCContentFilter
    let size: (width: Int, height: Int)
    switch target {
    case .window(let id, _):
      guard let window = content.windows.first(where: { $0.windowID == id }) else {
        throw Issue("That window is not on screen any more.")
      }
      filter = SCContentFilter(desktopIndependentWindow: window)
      options.ignoreShadowsSingleWindow = true
      size = SnapPlaces.pixels(
        filter.contentRect.size, scale: CGFloat(filter.pointPixelScale), video: video)
    case .area(_, let screen), .screen(let screen):
      guard let display = content.displays.first(where: { $0.displayID == screen.number }) else {
        throw Issue("That display is not available.")
      }
      filter = whole(display)
      let scale = screen.backingScaleFactor
      var points = screen.frame.size
      if case .area(let area, _) = target {
        var rect = SnapPlaces.inDisplay(area, screen: screen.frame)
        points = rect.size
        // An odd edge on a plain display would leave a black line in the video.
        let fitted = SnapPlaces.pixels(points, scale: scale, video: video)
        if video, max(points.width, points.height) * scale <= 4096 {
          rect.size = CGSize(
            width: CGFloat(fitted.width) / scale, height: CGFloat(fitted.height) / scale)
        }
        options.sourceRect = rect
      }
      size = SnapPlaces.pixels(points, scale: scale, video: video)
    }
    options.width = size.width
    options.height = size.height
    return (filter, options)
  }
}

/// Records with macOS's own recorder.
@MainActor final class SnapFilm: SnapFilming {
  private var take: FilmTake?
  private var face: FaceOverlay?, safely = false
  /// The chosen microphone. Nil, or one that is not connected, leaves it to the Mac.
  var microphone: () -> String? = { nil }
  /// A demo shows the widget. Every other video leaves out all of OpenCapture but its window.
  var showsWidget = false
  private var tell: @MainActor (FilmTiming) -> Void = { _ in }

  /// The next recording says how long its start took, once its first picture is in the file.
  func timed(_ tell: @escaping @MainActor (FilmTiming) -> Void) { self.tell = tell }

  /// The next recording has you in it.
  func use(_ face: FaceOverlay?) { self.face = face }
  func writeSafely() { safely = true }
  func mayMove() { moves = true }
  private let look = FilmLook()
  func look(_ show: (@MainActor (CGImage) -> Void)?) { look.watch(show) }
  private var moves = false
  /// What is being filmed, and which of our own windows it shows.
  private var showing: (target: SnapTarget, hidden: [CGWindowID], windows: Set<CGWindowID>)?

  func move(to screen: NSScreen, hidden: [CGWindowID]) async throws {
    // macOS's own recorder cannot be trusted with another display. See `FaceMovie`.
    guard let take, take.writesItself else { throw Issue("This recording stays on its display.") }
    try await point(take, at: .screen(screen), hidden: hidden)
  }
  /// Our window, or the one with the line, was opened while a display is filmed. It is shown like any other app's.
  func windowsChanged() {
    guard let take, let showing, !showsWidget else { return }
    if case .window = showing.target { return }
    guard !ScreenContent.filmed.isSubset(of: showing.windows) else { return }
    Task { try? await point(take, at: showing.target, hidden: showing.hidden) }
  }
  /// The size of the video and everything else about it stay as they are.
  private func point(_ take: FilmTake, at target: SnapTarget, hidden: [CGWindowID]) async throws {
    let windows = ScreenContent.filmed
    let (filter, _) = try await screenAnswer(within: 3) { [showsWidget] in
      try await SnapCapture.film(
        target, hidden: hidden, face: take.hasFace, widget: showsWidget, content: .shared)
    }
    guard self.take === take else { throw Issue("The recording has ended.") }
    try await take.show(filter)
    showing = (target, hidden, windows)
  }

  func start(
    _ target: SnapTarget, to url: URL, sound: Bool, hidden: [CGWindowID],
    level: @escaping @MainActor (Double) -> Void, failed: @escaping @MainActor (Error) -> Void
  ) async throws {
    take?.end()
    take?.detach()
    take = nil
    let face = self.face, safely = self.safely, moves = self.moves
    self.face = nil
    self.safely = false
    self.moves = false
    showing = nil
    defer { tell = { _ in } }
    func record(face: FaceOverlay? = nil, own: Bool = false) async throws {
      let began = ProcessInfo.processInfo.systemUptime, guessed = ScreenContent.shared.isKnown
      do {
        try await self.record(
          target, to: url, sound: sound, hidden: hidden, face: face, own: own, level: level,
          failed: failed)
      } catch {
        // It may be because what macOS had told us before was out of date. Ask again, once.
        ScreenContent.shared.forget()
        guard guessed, ProcessInfo.processInfo.systemUptime - began < 2 else { throw error }
        try await self.record(
          target, to: url, sound: sound, hidden: hidden, face: face, own: own, level: level,
          failed: failed)
      }
    }
    if let face {
      do { return try await record(face: face) } catch {
        // Never lose a recording: the screen alone, the way it is recorded without a camera.
        face.lost()
      }
    }
    if safely || moves {
      do { return try await record(own: true) } catch {
        // macOS's own recorder may still manage it.
      }
    }
    try await record()
  }

  private func record(
    _ target: SnapTarget, to url: URL, sound: Bool, hidden: [CGWindowID], face: FaceOverlay?,
    own: Bool, level: @escaping @MainActor (Double) -> Void,
    failed: @escaping @MainActor (Error) -> Void
  ) async throws {
    var timing = FilmTiming(asked: ProcessInfo.processInfo.systemUptime)
    let (filter, options) = try await screenAnswer { [showsWidget] in
      try await SnapCapture.film(
        target, hidden: hidden, face: face != nil, widget: showsWidget, content: .shared)
    }
    timing.found = ProcessInfo.processInfo.systemUptime
    let windows = ScreenContent.filmed
    options.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    options.captureMicrophone = sound
    if sound, let id = microphone(), AVCaptureDevice(uniqueID: id) != nil {
      options.microphoneCaptureDeviceID = id
    }
    let take = FilmTake(url: url, level: level, failed: failed)
    take.hasFace = face != nil
    take.look = look
    take.first = { [tell] picture in
      timing.picture = picture
      tell(timing)
    }
    // The preview holds on to one or two frames.
    options.queueDepth = 6
    if own || face != nil {
      // The frames come to us: to draw you in, or to write a file that is always complete.
      options.pixelFormat = kCVPixelFormatType_32BGRA
      options.colorSpaceName = CGColorSpace.sRGB
      // Another display may have another shape. It is fitted, with black beside it.
      options.scalesToFit = true
      options.preservesAspectRatio = true
      options.backgroundColor = .black
      try take.draw(
        face?.feed ?? FaceFeed(), alone: face == nil, width: options.width, height: options.height,
        sound: sound)
    }
    let stream = SCStream(filter: filter, configuration: options, delegate: take)
    take.stream = stream
    self.take = take
    do {
      // Without a listener for the frames macOS logs every one as dropped.
      try stream.addStreamOutput(take, type: .screen, sampleHandlerQueue: take.queue)
      if sound {
        try stream.addStreamOutput(take, type: .microphone, sampleHandlerQueue: take.queue)
      }
      if face == nil, !own {
        let output = SCRecordingOutputConfiguration()
        output.outputURL = url
        output.videoCodecType = .h264
        output.outputFileType = .mp4
        let recording = SCRecordingOutput(configuration: output, delegate: take)
        try stream.addRecordingOutput(recording)
        take.recording = recording
      }
      try await take.begin()
      showing = (target, hidden, windows)
    } catch {
      take.end()
      take.detach()
      if self.take === take { self.take = nil }
      // Our own writer is let go first, or it could delete the recording that follows.
      if own || face != nil { try? await take.finished.wait(seconds: 3, late: error) }
      try? FileManager.default.removeItem(at: url)
      throw error
    }
  }

  func stop() async throws {
    guard let take else { return }
    defer {
      take.detach()
      if self.take === take { self.take = nil }
    }
    let ended = take.end()
    do {
      try await take.finished.wait(
        seconds: 10, late: Issue("The recording did not finish."))
    } catch {
      // What macOS had already written when it stopped by itself is worth keeping.
      let size = (try? take.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
      guard ended, size > 0 else { throw error }
    }
  }
}

/// One recording. macOS calls in on its own queues, so what changes is behind a lock.
private final class FilmTake: NSObject, SCStreamDelegate, SCStreamOutput,
  SCRecordingOutputDelegate, @unchecked Sendable
{
  let url: URL
  let queue = DispatchQueue(label: "opencapture.snap.film")
  let started = Answer<Void>(), finished = Answer<Void>()
  var stream: SCStream?
  var hasFace = false
  /// For the preview over the pill.
  var look: FilmLook?
  var writesItself: Bool { movie != nil }
  var recording: SCRecordingOutput?
  /// Set when you are in the video. It writes the file in place of macOS's recorder.
  private var movie: FaceMovie?
  private var feed: FaceFeed?
  private var pace: DispatchSourceTimer?
  /// Told once, when the first picture is in the file.
  var first: @MainActor (Double) -> Void = { _ in }
  private let level: @MainActor (Double) -> Void
  private let failed: @MainActor (Error) -> Void
  private let lock = NSLock()
  private var running = false, stopping = false, stoppedItself = false, pictured = false

  init(
    url: URL, level: @escaping @MainActor (Double) -> Void,
    failed: @escaping @MainActor (Error) -> Void
  ) {
    self.url = url
    self.level = level
    self.failed = failed
  }

  private var isStopping: Bool { lock.withLock { stopping } }
  private func gotPicture() {
    guard lock.withLock({
      defer { pictured = true }
      return !pictured
    }) else { return }
    let time = ProcessInfo.processInfo.systemUptime
    Task { @MainActor in first(time) }
  }

  func draw(_ feed: FaceFeed, alone: Bool, width: Int, height: Int, sound: Bool) throws {
    let movie = try FaceMovie(
      url: url, width: width, height: height, sound: sound, feed: feed, queue: queue)
    movie.followsScreen = alone
    movie.began = { [weak self] in
      guard let self else { return }
      self.lock.withLock { self.running = true }
      gotPicture()
      started.fire(.success(()))
    }
    movie.drawn = { [weak self] in self?.look?.offer($0) }
    movie.broke = { [weak self] error in
      self?.finished.fire(.failure(error))
      self?.stopped(error)
    }
    self.movie = movie
    self.feed = feed
    feed.listen { [weak movie, queue] time in queue.async { movie?.face(at: time) } }
    let pace = DispatchSource.makeTimerSource(queue: queue)
    pace.schedule(deadline: .now(), repeating: 1.0 / 30)
    pace.setEventHandler { [weak movie] in movie?.tick(at: FaceFeed.now) }
    pace.resume()
    self.pace = pace
  }

  /// The same recording goes on with something else in front of it.
  func show(_ filter: SCContentFilter) async throws {
    guard let stream, !isStopping else { throw Issue("The recording has ended.") }
    let answer = Answer<Void>()
    stream.updateContentFilter(filter) { error in
      answer.fire(error.map { .failure($0) } ?? .success(()))
    }
    try await answer.wait(seconds: 3, late: Issue("macOS did not change the display."))
  }

  /// Returns when frames are going into the file.
  func begin() async throws {
    launch()
    try await started.wait(seconds: 5, late: Issue("The recording did not start."))
  }

  /// The handler form, because the awaited one could keep us past the limit.
  private func launch() {
    guard let stream else { return }
    stream.startCapture { [weak self] error in
      guard let self else { return }
      if let error {
        started.fire(.failure(error))
      } else if isStopping {
        // It came up after we had given up on it.
        stream.stopCapture { _ in }
      }
    }
  }

  /// Stops without waiting. Says whether macOS had already stopped by itself.
  @discardableResult func end() -> Bool {
    let (first, already) = lock.withLock {
      defer { stopping = true }
      return (!stopping, stoppedItself)
    }
    if first {
      stream?.stopCapture { _ in }
      if let movie {
        feed?.listen(nil)
        pace?.cancel()
        // After the frames that are already waiting.
        queue.async { [finished] in
          movie.finish { error in
            finished.fire(error.map { .failure($0) } ?? .success(()))
          }
        }
      }
    }
    return already
  }

  /// The stream holds its listeners, so this lets both go.
  func detach() {
    look?.forget()
    try? stream?.removeStreamOutput(self, type: .screen)
    try? stream?.removeStreamOutput(self, type: .microphone)
  }

  /// macOS ended it, not us. Told once, and only about a recording that had begun.
  private func stopped(_ error: Error) {
    started.fire(.failure(error))
    let tell = lock.withLock {
      guard !stopping, !stoppedItself else { return false }
      stoppedItself = true
      return running
    }
    guard tell else { return }
    Task { @MainActor in
      if !isStopping { failed(error) }
    }
  }

  func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
    lock.withLock { running = true }
    started.fire(.success(()))
  }
  func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
    finished.fire(.failure(error))
    stopped(error)
  }
  func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
    finished.fire(.success(()))
    stopped(Issue("macOS ended the recording."))
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) { stopped(error) }

  func stream(
    _ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard !isStopping else { return }
    if type == .screen {
      guard let picture = buffer.imageBuffer else { return }
      if let movie { return movie.picture(picture) }
      gotPicture()
      look?.offer(picture, keep: true)
      return
    }
    movie?.sound(buffer)
    guard type == .microphone, let loudness = Self.loudness(buffer) else { return }
    Task { @MainActor in
      if !isStopping { level(loudness) }
    }
  }

  /// The same scale as the dictation wave: 0 at -55 dB and below, 1 at full.
  private static func loudness(_ buffer: CMSampleBuffer) -> Double? {
    guard let format = buffer.formatDescription?.audioStreamBasicDescription else { return nil }
    let isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0
    let step =
      format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
      ? 1 : max(1, Int(format.mChannelsPerFrame))
    let rms: Float? = try? buffer.withAudioBufferList { list, _ in
      guard let first = list.first, let data = first.mData else { return nil }
      var samples: [Float]
      if isFloat, format.mBitsPerChannel == 32 {
        samples = Array(
          UnsafeBufferPointer(
            start: data.assumingMemoryBound(to: Float.self),
            count: Int(first.mDataByteSize) / 4))
      } else if !isFloat, format.mBitsPerChannel == 16 {
        let raw = UnsafeBufferPointer(
          start: data.assumingMemoryBound(to: Int16.self), count: Int(first.mDataByteSize) / 2)
        samples = raw.map { Float($0) / 32768 }
      } else {
        return nil
      }
      guard !samples.isEmpty else { return nil }
      var rms: Float = 0
      vDSP_rmsqv(&samples, step, &rms, vDSP_Length(samples.count / step))
      return rms
    }
    guard let rms else { return nil }
    return max(0, min(1, (20 * log10(Double(max(rms, 0.00001))) + 55) / 55))
  }
}
