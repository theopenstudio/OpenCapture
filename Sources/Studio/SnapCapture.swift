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

  static func source(_ target: SnapTarget, hidden: [CGWindowID], video: Bool) async throws -> (
    SCContentFilter, SCStreamConfiguration
  ) {
    let content = try await SCShareableContent.excludingDesktopWindows(
      false, onScreenWindowsOnly: true)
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
      let number = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID
      guard let display = content.displays.first(where: { $0.displayID == number }) else {
        throw Issue("That display is not available.")
      }
      filter = SCContentFilter(
        display: display,
        excludingWindows: content.windows.filter { hidden.contains($0.windowID) })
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

  func start(
    _ target: SnapTarget, to url: URL, sound: Bool, hidden: [CGWindowID],
    level: @escaping @MainActor (Double) -> Void, failed: @escaping @MainActor (Error) -> Void
  ) async throws {
    take?.end()
    take?.detach()
    take = nil
    let (filter, options) = try await screenAnswer {
      try await SnapCapture.source(target, hidden: hidden, video: true)
    }
    options.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    options.captureMicrophone = sound
    let take = FilmTake(url: url, level: level, failed: failed)
    let stream = SCStream(filter: filter, configuration: options, delegate: take)
    // Without a listener for the frames macOS logs every one as dropped.
    try stream.addStreamOutput(take, type: .screen, sampleHandlerQueue: take.queue)
    if sound {
      try stream.addStreamOutput(take, type: .microphone, sampleHandlerQueue: take.queue)
    }
    let output = SCRecordingOutputConfiguration()
    output.outputURL = url
    output.videoCodecType = .h264
    output.outputFileType = .mp4
    let recording = SCRecordingOutput(configuration: output, delegate: take)
    try stream.addRecordingOutput(recording)
    take.stream = stream
    take.recording = recording
    self.take = take
    do {
      try await take.begin()
    } catch {
      take.end()
      take.detach()
      if self.take === take { self.take = nil }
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
  let queue = DispatchQueue(label: "openspeech.snap.film")
  let started = Answer<Void>(), finished = Answer<Void>()
  var stream: SCStream?
  var recording: SCRecordingOutput?
  private let level: @MainActor (Double) -> Void
  private let failed: @MainActor (Error) -> Void
  private let lock = NSLock()
  private var running = false, stopping = false, stoppedItself = false

  init(
    url: URL, level: @escaping @MainActor (Double) -> Void,
    failed: @escaping @MainActor (Error) -> Void
  ) {
    self.url = url
    self.level = level
    self.failed = failed
  }

  private var isStopping: Bool { lock.withLock { stopping } }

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
    if first { stream?.stopCapture { _ in } }
    return already
  }

  /// The stream holds its listeners, so this lets both go.
  func detach() {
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
    guard type == .microphone, !isStopping, let loudness = Self.loudness(buffer) else { return }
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
