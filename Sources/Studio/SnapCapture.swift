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
  /// `alone` says that what opens later is left out too.
  static func film(
    _ target: SnapTarget, hidden: [CGWindowID], face: Bool, widget: Bool, content known: ScreenContent
  ) async throws -> (SCContentFilter, SCStreamConfiguration, alone: Bool) {
    func plain(_ alone: Bool) async throws -> (SCContentFilter, SCStreamConfiguration, alone: Bool) {
      let (filter, options) = try await source(target, hidden: hidden, video: true)
      return (filter, options, alone)
    }
    if case .window = target { return try await plain(true) }
    if widget { return try await plain(false) }
    let showing = ScreenContent.filmed.subtracting(hidden)
    let content = try await known.content(for: target.screen)
    guard let us = content.applications.first(where: { $0.processID == getpid() }) else {
      // Without a window of ours on screen there is nothing to leave out, but a bubble may come.
      guard !face else { throw Issue("The camera bubble could not be left out of the video.") }
      return try await plain(false)
    }
    let (filter, options) = try source(target, video: true, in: content) { display in
      SCContentFilter(
        display: display, excludingApplications: [us],
        exceptingWindows: content.windows.filter {
          $0.owningApplication?.processID == us.processID && showing.contains($0.windowID)
        })
    }
    return (filter, options, true)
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
        let clipped = area.intersection(screen.frame)
        guard !clipped.isEmpty else { throw Issue("That area is outside its display.") }
        var rect = SnapPlaces.inDisplay(clipped, screen: screen.frame)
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

/// Records a screen, area or window and manages changes to the running capture.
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
  func mayShowFace(_ feed: FaceFeed) { later = feed }
  private var later: FaceFeed?
  /// The running recording leaves out whatever of ours opens later, such as the bubble.
  private var leavesUsOut = false
  func showFace(_ on: Bool) async throws {
    // macOS's own recorder cannot draw you in.
    guard let take, take.writesItself else { throw Issue("This recording stays without your camera.") }
    take.hasFace = on
    take.followScreen(!on)
    guard on, !leavesUsOut, !narrowing, let showing else { return }
    do { try await point(take, at: showing.target, hidden: showing.hidden) } catch {
      take.hasFace = false
      throw error
    }
  }
  func writeSafely() { safely = true }
  func mayMove() { moves = true }
  func mayNarrow() { narrows = true }
  private var narrows = false, choosing = false
  private let look = FilmLook()
  func look(_ show: (@MainActor (CGImage) -> Void)?, every: Double) {
    look.watch(show, every: every)
  }
  private var moves = false
  private var replacing = false, pointing = false
  /// What is being filmed, and which of our own windows it shows.
  private var showing: (target: SnapTarget, hidden: [CGWindowID], windows: Set<CGWindowID>)?

  func hideSource(_ hidden: Bool) { take?.hideSource(hidden) }

  func replaceSource(with target: SnapTarget, hidden: [CGWindowID]) async throws {
    guard let take, take.writesItself, !narrowing, !replacing, !pointing else {
      throw Issue("The recording cannot change its source right now.")
    }
    replacing = true
    defer {
      replacing = false
      if windowsCame {
        windowsCame = false
        windowsChanged()
      }
    }
    let windows = ScreenContent.filmed
    let (filter, options, alone) = try await screenAnswer(within: 3) { [showsWidget] in
      try await SnapCapture.film(
        target, hidden: hidden, face: take.hasFace, widget: showsWidget, content: .shared)
    }
    guard self.take === take else { throw Issue("The recording has ended.") }
    prepare(options, sound: false, own: true)
    try await take.replaceSource(filter, options)
    guard self.take === take else { throw Issue("The recording has ended.") }
    leavesUsOut = alone
    showing = (target, hidden, windows)
  }

  func move(to screen: NSScreen, hidden: [CGWindowID]) async throws {
    // macOS's own recorder cannot be trusted with another display. See `FaceMovie`.
    guard let take, take.writesItself else { throw Issue("This recording stays on its display.") }
    try await point(take, at: .screen(screen), hidden: hidden)
  }
  /// Our window, or the one with the line, was opened while a display is filmed. It is shown like any other app's.
  func windowsChanged() {
    guard let take, let showing, !showsWidget else { return }
    // Afterwards what is then filmed is pointed at anew.
    guard !narrowing, !replacing else { return windowsCame = true }
    if case .window = showing.target { return }
    guard !ScreenContent.filmed.isSubset(of: showing.windows) else { return }
    Task { try? await point(take, at: showing.target, hidden: showing.hidden) }
  }
  /// The size of the video and everything else about it stay as they are.
  private func point(_ take: FilmTake, at target: SnapTarget, hidden: [CGWindowID]) async throws {
    guard !replacing, !pointing else { throw Issue("The recording is changing its source.") }
    pointing = true
    defer { pointing = false }
    let windows = ScreenContent.filmed
    let (filter, _, alone) = try await screenAnswer(within: 3) { [showsWidget] in
      try await SnapCapture.film(
        target, hidden: hidden, face: take.hasFace, widget: showsWidget, content: .shared)
    }
    guard self.take === take else { throw Issue("The recording has ended.") }
    try await take.show(filter)
    leavesUsOut = alone
    showing = (target, hidden, windows)
  }

  private var narrowing = false, windowsCame = false
  /// Only that part of the display, or that window, from the first moment of the recording: in its own
  /// shape, in a file of its own, with everything that was said so far. The microphone is not touched,
  /// and the file before goes. When this throws, the recording goes on in it as it was.
  func narrow(to target: SnapTarget, in url: URL, hidden: [CGWindowID]) async throws {
    guard let take, take.writesItself, !narrowing, !replacing, !pointing else { throw Issue("This recording stays as it is.") }
    narrowing = true
    defer {
      narrowing = false
      if windowsCame {
        windowsCame = false
        windowsChanged()
      }
    }
    let windows = ScreenContent.filmed
    let (filter, options, alone) = try await screenAnswer(within: 3) { [showsWidget] in
      try await SnapCapture.film(
        target, hidden: hidden, face: take.hasFace, widget: showsWidget, content: .shared)
    }
    prepare(options, sound: false, own: true)
    // A picture of it first. What macOS cannot take a picture of, it cannot film either.
    let sample = try await screenAnswer(within: 3) {
      try await SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: options)
    }
    guard let picture = sample.imageBuffer else { throw Issue("macOS gave no picture of it.") }
    guard self.take === take else { throw Issue("The recording has ended.") }
    try await take.narrow(to: filter, options, picture, in: url)
    leavesUsOut = alone
    showing = (target, hidden, windows)
  }
  /// It is chosen, or never will be, so nothing is kept for a choice any more.
  func settle() {
    (narrows, choosing) = (false, false)
    take?.settle()
  }

  /// The same for every recording, and unchanged when a running one gets another shape.
  private func prepare(_ options: SCStreamConfiguration, sound: Bool, own: Bool) {
    options.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    options.captureMicrophone = sound
    if sound, let id = microphone(), AVCaptureDevice(uniqueID: id) != nil {
      options.microphoneCaptureDeviceID = id
    }
    // The preview holds on to one or two frames.
    options.queueDepth = 6
    guard own else { return }
    // The frames come to us: to draw you in, or to write a file that is always complete.
    options.pixelFormat = kCVPixelFormatType_32BGRA
    options.colorSpaceName = CGColorSpace.sRGB
    // Another display may have another shape. It is fitted, with black beside it.
    options.scalesToFit = true
    options.preservesAspectRatio = true
    options.backgroundColor = .black
  }

  func start(
    _ target: SnapTarget, to url: URL, sound: Bool, hidden: [CGWindowID],
    level: @escaping @MainActor (Double) -> Void, failed: @escaping @MainActor (Error) -> Void
  ) async throws {
    take?.end()
    take?.detach()
    take = nil
    let face = self.face, safely = self.safely, moves = self.moves, later = self.later
    self.face = nil
    self.later = nil
    self.safely = false
    self.moves = false
    choosing = narrows
    narrows = false
    showing = nil
    defer { tell = { _ in } }
    func record(face: FaceOverlay? = nil, own: Bool = false) async throws {
      let began = ProcessInfo.processInfo.systemUptime, guessed = ScreenContent.shared.isKnown
      do {
        try await self.record(
          target, to: url, sound: sound, hidden: hidden, face: face, later: later, own: own,
          level: level, failed: failed)
      } catch {
        // It may be because what macOS had told us before was out of date. Ask again, once.
        ScreenContent.shared.forget()
        guard guessed, ProcessInfo.processInfo.systemUptime - began < 2 else { throw error }
        try await self.record(
          target, to: url, sound: sound, hidden: hidden, face: face, later: later, own: own,
          level: level, failed: failed)
      }
    }
    if let face {
      do { return try await record(face: face) } catch {
        // Never lose a recording: the screen alone, the way it is recorded without a camera.
        face.lost()
      }
    }
    // Picked recordings must be able to blank their screen layer before opening the picker again.
    if choosing { return try await record(own: true) }
    switch target {
    case .area, .window: return try await record(own: true)
    case .screen: break
    }
    if safely || moves || later != nil {
      do { return try await record(own: true) } catch {
        // macOS's own recorder may still manage it.
      }
    }
    try await record()
  }

  private func record(
    _ target: SnapTarget, to url: URL, sound: Bool, hidden: [CGWindowID], face: FaceOverlay?,
    later: FaceFeed?, own: Bool, level: @escaping @MainActor (Double) -> Void,
    failed: @escaping @MainActor (Error) -> Void
  ) async throws {
    var timing = FilmTiming(asked: ProcessInfo.processInfo.systemUptime)
    let (filter, options, alone) = try await screenAnswer { [showsWidget] in
      try await SnapCapture.film(
        target, hidden: hidden, face: face != nil, widget: showsWidget, content: .shared)
    }
    timing.found = ProcessInfo.processInfo.systemUptime
    let windows = ScreenContent.filmed
    let writesItself = own || face != nil
    prepare(options, sound: sound && !writesItself, own: writesItself)
    let microphoneSource: (SCContentFilter, SCStreamConfiguration)?
    if sound, writesItself {
      // A picked window may close after a switch. Keep the microphone on a display stream of its own.
      let (filter, options, _) = try await screenAnswer(within: 3) { [showsWidget] in
        try await SnapCapture.film(
          .screen(target.screen), hidden: hidden, face: false, widget: showsWidget, content: .shared)
      }
      prepare(options, sound: true, own: false)
      options.width = 64
      options.height = 64
      options.minimumFrameInterval = CMTime(value: 1, timescale: 1)
      microphoneSource = (filter, options)
    } else {
      microphoneSource = nil
    }
    let take = FilmTake(url: url, level: level, failed: failed)
    take.hasSound = sound
    take.hasFace = face != nil
    take.look = look
    take.first = { [tell] picture in
      timing.picture = picture
      tell(timing)
    }
    if writesItself {
      take.setting = (filter, options)
      try take.draw(
        face?.feed ?? later ?? FaceFeed(), alone: face == nil, width: options.width, height: options.height,
        choosing: choosing)
    }
    let stream = SCStream(filter: filter, configuration: options, delegate: take)
    let microphoneStream = microphoneSource.map { filter, options in
      SCStream(filter: filter, configuration: options, delegate: take)
    }
    take.setInitialStream(stream, microphone: microphoneStream)
    self.take = take
    do {
      // Without a listener for the frames macOS logs every one as dropped.
      try stream.addStreamOutput(take, type: .screen, sampleHandlerQueue: take.queue)
      if sound {
        let audio = microphoneStream ?? stream
        try audio.addStreamOutput(take, type: .microphone, sampleHandlerQueue: take.queue)
        if microphoneStream != nil {
          try audio.addStreamOutput(take, type: .screen, sampleHandlerQueue: take.queue)
          try await take.startMicrophone()
        }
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
      leavesUsOut = alone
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
      take.dropBefore()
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
  /// Where it is written. Another file once it was narrowed.
  var url: URL { lock.withLock { place } }
  private var place: URL
  /// The file of before that. It goes once the new one can be opened without us.
  private var before: URL?
  let queue = DispatchQueue(label: "opencapture.snap.film")
  let started = Answer<Void>(), finished = Answer<Void>()
  private var stream: SCStream?
  private var microphoneStream: SCStream?
  // The screen can change without interrupting the stream that supplies the microphone.
  private var screenStream: SCStream?
  private var pendingScreen: (stream: SCStream, ready: Answer<CVPixelBuffer>)?
  private var replacementPicture: CVPixelBuffer?
  private var sourceHidden = false
  private var resumeAfter = CMTime.invalid

  func setInitialStream(_ stream: SCStream, microphone: SCStream?) {
    self.stream = stream
    microphoneStream = microphone
    screenStream = stream
  }
  var hasFace = false, hasSound = false
  /// How the stream was last set up, to go back to when a change does not work out.
  var setting: (filter: SCContentFilter, options: SCStreamConfiguration)?
  /// For the preview over the pill.
  var look: FilmLook?
  private(set) var writesItself = false
  var recording: SCRecordingOutput?
  /// Writes the file in place of macOS's recorder. From the start on it is only used on `queue`.
  private var movie: FaceMovie?
  /// The stream is on its way to another shape. Its pictures do not belong in the file now.
  private var switching = false, switched = CMTime.invalid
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
    place = url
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

  func draw(_ feed: FaceFeed, alone: Bool, width: Int, height: Int, choosing: Bool) throws {
    let movie = try FaceMovie(
      url: url, width: width, height: height, sound: hasSound, feed: feed, queue: queue)
    movie.followsScreen = alone
    movie.keepsVoice = choosing
    movie.began = { [weak self] in
      guard let self else { return }
      self.lock.withLock { self.running = true }
      gotPicture()
      started.fire(.success(()))
    }
    listen(to: movie)
    self.movie = movie
    writesItself = true
    self.feed = feed
    feed.listen { [weak self, queue] time in queue.async { self?.movie?.face(at: time) } }
    let pace = DispatchSource.makeTimerSource(queue: queue)
    pace.schedule(deadline: .now(), repeating: 1.0 / 30)
    pace.setEventHandler { [weak self] in self?.movie?.tick(at: FaceFeed.now) }
    pace.resume()
    self.pace = pace
  }
  /// Without you the screen sets the pace of the video, with you the camera does.
  func followScreen(_ on: Bool) { queue.async { self.movie?.followsScreen = on } }
  private func listen(to movie: FaceMovie) {
    movie.drawn = { [weak self] in self?.look?.offer($0) }
    movie.broke = { [weak self, weak movie] error in
      guard let self, self.movie === movie else { return }
      finished.fire(.failure(error))
      stopped(error)
    }
  }
  private func onQueue<T>(_ work: @escaping () -> T) async -> T {
    await withCheckedContinuation { next in queue.async { next.resume(returning: work()) } }
  }

  func narrow(
    to filter: SCContentFilter, _ options: SCStreamConfiguration, _ picture: CVPixelBuffer, in url: URL
  ) async throws {
    guard let feed, let setting, !isStopping else { throw Issue("The recording has ended.") }
    let sound = hasSound, queue = queue, width = options.width, height = options.height
    // Setting up an encoder takes a moment, and the recording goes on meanwhile.
    let next = try await Task.detached {
      try FaceMovie(url: url, width: width, height: height, sound: sound, feed: feed, queue: queue)
    }.value
    listen(to: next)
    // The file of now holds its last picture from here on. Its voice goes on.
    await onQueue { self.switching = true }
    do {
      // First what is filmed, then the shape, so a picture in the new shape always shows the new thing.
      try await show(filter)
      try await shape(options)
      let taken = await onQueue { () -> FaceMovie? in
        guard !self.isStopping, let old = self.movie, next.takeOver(from: old, picture) else { return nil }
        self.movie = next
        (self.switching, self.switched) = (false, FaceFeed.now)
        old.keepsVoice = false
        self.lock.withLock { (self.before, self.place) = (self.place, url) }
        return old
      }
      guard let old = taken else { throw Issue("The recording could not go on in another shape.") }
      self.setting = (filter, options)
      queue.async { old.finish { _ in } }
      // What is written every two seconds can be opened without us from then on.
      Task.detached { [weak self] in
        try? await Task.sleep(for: .seconds(6))
        // If the new one broke meanwhile, the one before is worth keeping.
        guard let self, !lock.withLock({ self.stoppedItself }) else { return }
        dropBefore()
      }
    } catch {
      // Back to how it was, before pictures count again.
      try? await show(setting.filter)
      try? await shape(setting.options)
      await onQueue {
        next.drop()
        (self.switching, self.switched) = (false, FaceFeed.now)
      }
      throw error
    }
  }
  func hideSource(_ hidden: Bool) {
    guard writesItself else { return }
    queue.sync {
      sourceHidden = hidden
      resumeAfter = FaceFeed.now
      if hidden {
        replacementPicture = movie?.clearScreen()
      } else if let picture = replacementPicture {
        replacementPicture = nil
        movie?.picture(picture)
      }
    }
  }

  /// Starts the new stream with the crop already installed. Its frames have a distinct identity
  /// even when macOS delivers samples from the old stream after the change.
  func replaceSource(_ filter: SCContentFilter, _ options: SCStreamConfiguration) async throws {
    guard let previous = setting, !isStopping else { throw Issue("The recording has ended.") }
    options.width = previous.options.width
    options.height = previous.options.height
    let next = SCStream(filter: filter, configuration: options, delegate: self)
    let ready = Answer<CVPixelBuffer>()
    try next.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    await onQueue { self.pendingScreen = (next, ready) }
    next.startCapture { [self] error in
      if let error { ready.fire(.failure(error)) }
      queue.async {
        if self.isStopping || (self.pendingScreen?.stream !== next && self.screenStream !== next) {
          next.stopCapture { _ in }
        }
      }
    }
    do {
      let picture = try await ready.wait(seconds: 3, late: Issue("The new source gave no picture."))
      try Task.checkCancellation()
      let previousStream = try queue.sync {
        guard !isStopping, pendingScreen?.stream === next else {
          throw Issue("The recording has ended.")
        }
        pendingScreen = nil
        let old = screenStream
        screenStream = next
        resumeAfter = FaceFeed.now
        movie?.clearScreen()
        if sourceHidden {
          replacementPicture = picture
        } else {
          movie?.picture(picture)
        }
        return old
      }
      setting = (filter, options)
      if let previousStream {
        try? previousStream.removeStreamOutput(self, type: .screen)
        previousStream.stopCapture { _ in }
      }
    } catch {
      await onQueue { self.pendingScreen = nil }
      try? next.removeStreamOutput(self, type: .screen)
      next.stopCapture { _ in }
      throw error
    }
  }

  func settle() { queue.async { self.movie?.keepsVoice = false } }
  /// Everything said in it is in the file that took over.
  func dropBefore() {
    guard let old = lock.withLock({
      defer { before = nil }
      return before
    }) else { return }
    try? FileManager.default.removeItem(at: old)
  }
  private func shape(_ options: SCStreamConfiguration) async throws {
    guard let stream = queue.sync(execute: { screenStream }), !isStopping else { throw Issue("The recording has ended.") }
    let answer = Answer<Void>()
    stream.updateConfiguration(options) { error in
      answer.fire(error.map { .failure($0) } ?? .success(()))
    }
    try await answer.wait(seconds: 3, late: Issue("macOS did not change the shape."))
  }

  /// The same recording goes on with something else in front of it.
  func show(_ filter: SCContentFilter) async throws {
    guard let stream = queue.sync(execute: { screenStream }), !isStopping else { throw Issue("The recording has ended.") }
    let answer = Answer<Void>()
    stream.updateContentFilter(filter) { error in
      answer.fire(error.map { .failure($0) } ?? .success(()))
    }
    try await answer.wait(seconds: 3, late: Issue("macOS did not change the display."))
    // A narrowing that fails goes back to what was filmed last.
    if let setting { self.setting = (filter, setting.options) }
  }

  func startMicrophone() async throws {
    guard let microphoneStream, !isStopping else { throw Issue("The recording has ended.") }
    let answer = Answer<Void>()
    microphoneStream.startCapture { [self] error in
      if isStopping { microphoneStream.stopCapture { _ in } }
      answer.fire(error.map { .failure($0) } ?? .success(()))
    }
    try await answer.wait(seconds: 3, late: Issue("The microphone did not start."))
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
      let current = queue.sync { (screenStream, pendingScreen) }
      current.1?.ready.fire(.failure(Issue("The recording has ended.")))
      current.1?.stream.stopCapture { _ in }
      if let screen = current.0, screen !== stream { screen.stopCapture { _ in } }
      stream?.stopCapture { _ in }
      microphoneStream?.stopCapture { _ in }
      if writesItself {
        feed?.listen(nil)
        pace?.cancel()
        // After the frames that are already waiting.
        queue.async { [self] in
          movie?.finish { [finished] error in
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
    try? (microphoneStream ?? stream)?.removeStreamOutput(self, type: .microphone)
    try? microphoneStream?.removeStreamOutput(self, type: .screen)
    if let screen = queue.sync(execute: { screenStream }), screen !== stream {
      try? screen.removeStreamOutput(self, type: .screen)
    }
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
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    queue.async { [self] in
      if pendingScreen?.stream === stream {
        let ready = pendingScreen?.ready
        pendingScreen = nil
        ready?.fire(.failure(error))
      } else if screenStream === stream || microphoneStream === stream {
        stopped(error)
      }
    }
  }

  func stream(
    _ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard !isStopping else { return }
    if type == .screen {
      guard let picture = buffer.imageBuffer else { return }
      if let pendingScreen, pendingScreen.stream === stream {
        let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
          as? [[SCStreamFrameInfo: Any]])?.first
        if info?[.status] as? Int == SCFrameStatus.complete.rawValue,
          CVPixelBufferGetWidth(picture) == movie?.width,
          CVPixelBufferGetHeight(picture) == movie?.height
        {
          pendingScreen.ready.fire(.success(picture))
        }
        return
      }
      guard screenStream === stream, !sourceHidden,
        !resumeAfter.isValid || buffer.presentationTimeStamp >= resumeAfter
      else { return }
      if let movie {
        // One that was on its way in the old shape. If no other comes, better that than none.
        let fits = CVPixelBufferGetWidth(picture) == movie.width && CVPixelBufferGetHeight(picture) == movie.height
        guard !switching,
          fits || !switched.isValid || CMTimeSubtract(FaceFeed.now, switched).seconds > 1
        else { return }
        return movie.picture(picture)
      }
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
    guard let samples = FaceMovie.samples(buffer) else { return nil }
    var rms: Float = 0
    vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
    return max(0, min(1, (20 * log10(Double(max(rms, 0.00001))) + 55) / 55))
  }
}
