import AVFoundation
import AppKit

/// The Mac's camera, pictures only. Nothing is stored or sent from here.
@MainActor final class FaceCamera: FaceSource {
  private var take: CameraTake?
  private(set) var preview: CALayer?
  /// The chosen camera. Nil, or one that is not connected, leaves it to the Mac.
  var chosen: () -> String? = { nil }
  var camera: String? { take?.camera }

  /// The chosen camera if it is connected, else the Mac's, else the first that is connected.
  nonisolated static func pick(
    chosen: String?, mac: String?, connected: [String], without lost: Set<String> = []
  ) -> String? {
    let there = connected.filter { !lost.contains($0) }
    return [chosen, mac].compactMap { $0 }.first(where: there.contains) ?? there.first
  }

  func start(into feed: FaceFeed, without lost: Set<String>) async throws {
    stop()
    guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
      throw Issue("The camera is not allowed.")
    }
    let take = CameraTake(feed: feed, chosen: chosen(), lost: lost)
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
  private let feed: FaceFeed, chosen: String?, lost: Set<String>
  private var used: String?
  var camera: String? { lock.withLock { used } }
  private let control = DispatchQueue(label: "opencapture.face.camera")
  private let pictures = DispatchQueue(label: "opencapture.face.pictures")
  private let first = Answer<Void>()
  private let lock = NSLock()
  private var ended = false

  init(feed: FaceFeed, chosen: String?, lost: Set<String>) {
    (self.feed, self.chosen, self.lost) = (feed, chosen, lost)
  }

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
    // Asked now, so one that was just plugged in is there.
    let there = AVCaptureDevice.DiscoverySession(
      deviceTypes: InputDevices.cameraTypes, mediaType: .video, position: .unspecified
    ).devices.filter { $0.isConnected }
    let id = FaceCamera.pick(
      chosen: chosen, mac: AVCaptureDevice.default(for: .video)?.uniqueID,
      connected: there.map { $0.uniqueID }, without: lost)
    guard let camera = there.first(where: { $0.uniqueID == id }) else {
      throw Issue("No camera was found.")
    }
    lock.withLock { used = camera.uniqueID }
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
    guard let picture = buffer.imageBuffer else { return }
    var time = buffer.presentationTimeStamp
    if let clock = session.synchronizationClock {
      time = CMSyncConvertTime(time, from: clock, to: CMClockGetHostTimeClock())
    }
    // Behind the lock, so nothing arrives in the video after `end`.
    let pushed = lock.withLock {
      guard !ended else { return false }
      feed.push(picture, at: time)
      return true
    }
    guard pushed else { return }
    first.fire(.success(()))
  }
}
