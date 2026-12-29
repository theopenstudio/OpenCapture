import AVFoundation
import AppKit

/// The Mac's camera, pictures only. Nothing is stored or sent from here.
@MainActor final class FaceCamera: FaceSource {
  private var take: CameraTake?
  private(set) var preview: CALayer?
  /// The chosen camera. Nil, or one that is not connected, leaves it to the Mac.
  var chosen: () -> String? = { nil }

  func start(into feed: FaceFeed) async throws {
    stop()
    guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
      throw Issue("The camera is not allowed.")
    }
    let take = CameraTake(feed: feed, chosen: chosen())
    self.take = take
    do {
      try await take.begin()
      guard self.take === take else { throw CancellationError() }
    } catch {
      take.end()
      if self.take === take { self.take = nil }
      throw error
    }
    let layer = AVCaptureVideoPreviewLayer(session: take.session)
    layer.videoGravity = .resizeAspectFill
    if let connection = layer.connection, connection.isVideoMirroringSupported {
      connection.automaticallyAdjustsVideoMirroring = false
      connection.isVideoMirrored = true
    }
    preview = layer
  }

  func stop() {
    take?.end()
    take = nil
    preview = nil
  }
}

/// One run of the camera. Starting and stopping share a queue, so a stop always comes last.
private final class CameraTake: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate,
  @unchecked Sendable
{
  let session = AVCaptureSession()
  private let feed: FaceFeed, chosen: String?
  private let control = DispatchQueue(label: "opencapture.face.camera")
  private let pictures = DispatchQueue(label: "opencapture.face.pictures")
  private let first = Answer<Void>()
  private let lock = NSLock()
  private var ended = false

  init(feed: FaceFeed, chosen: String?) { (self.feed, self.chosen) = (feed, chosen) }

  func begin() async throws {
    control.async { [self] in
      guard !lock.withLock({ ended }) else { return }
      do {
        try configure()
        session.startRunning()
      } catch { first.fire(.failure(error)) }
    }
    // A camera that another app holds, or a closed lid, gives no pictures.
    // The video is recording already, so a slow one gets its time.
    try await first.wait(seconds: 5, late: Issue("The camera gave no picture."))
  }

  private func configure() throws {
    let own = chosen.flatMap { AVCaptureDevice(uniqueID: $0) }
    guard let camera = own ?? AVCaptureDevice.default(for: .video) else {
      throw Issue("No camera was found.")
    }
    let input = try AVCaptureDeviceInput(device: camera)
    let output = AVCaptureVideoDataOutput()
    output.videoSettings = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ]
    output.alwaysDiscardsLateVideoFrames = true
    output.setSampleBufferDelegate(self, queue: pictures)
    session.beginConfiguration()
    defer { session.commitConfiguration() }
    guard session.canAddInput(input), session.canAddOutput(output) else {
      throw Issue("The camera could not be opened.")
    }
    session.addInput(input)
    session.addOutput(output)
    if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
  }

  func end() {
    lock.withLock { ended = true }
    first.fire(.failure(CancellationError()))
    control.async { [session] in
      if session.isRunning { session.stopRunning() }
    }
  }

  func captureOutput(
    _ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection
  ) {
    guard !lock.withLock({ ended }), let picture = buffer.imageBuffer else { return }
    var time = buffer.presentationTimeStamp
    if let clock = session.synchronizationClock {
      time = CMSyncConvertTime(time, from: clock, to: CMClockGetHostTimeClock())
    }
    feed.push(picture, at: time)
    first.fire(.success(()))
  }
}
