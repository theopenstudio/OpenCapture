import AVFoundation
import CoreImage

/// Draws your face in a circle onto one picture of the screen.
final class FaceCompositor {
  /// No color matching: screen and camera pixels are copied as they are.
  private let context = CIContext(options: [.workingColorSpace: NSNull()])
  private var masks: (d: CGFloat, face: CIImage, ring: CIImage)?

  private static func circle(_ radius: CGFloat, _ color: CIColor) -> CIImage {
    CIFilter(
      name: "CIRadialGradient",
      parameters: [
        "inputCenter": CIVector(x: 0, y: 0), "inputRadius0": max(0, radius - 0.75),
        "inputRadius1": radius + 0.75, "inputColor0": color, "inputColor1": CIColor.clear,
      ])!.outputImage!.cropped(
        to: CGRect(x: -radius - 1, y: -radius - 1, width: radius * 2 + 2, height: radius * 2 + 2))
  }

  func draw(_ screen: CVPixelBuffer, face: CVPixelBuffer?, spot: FaceSpot, into out: CVPixelBuffer) {
    let size = CGSize(width: CVPixelBufferGetWidth(out), height: CVPixelBufferGetHeight(out))
    let full = CGRect(origin: .zero, size: size)
    var image = CIImage(cvPixelBuffer: screen, options: [.colorSpace: NSNull()])
    if image.extent.size != size {
      image = image.transformed(
        by: CGAffineTransform(
          scaleX: size.width / image.extent.width, y: size.height / image.extent.height))
    }
    if let face {
      let d = FaceLayout.diameter(in: size)
      let place = FaceLayout.frame(spot, in: full, diameter: d)
      let middle = CGPoint(x: place.midX, y: place.midY)
      if masks?.d != d {
        masks = (
          d, Self.circle(d / 2, CIColor.white),
          Self.circle(d / 2 + max(2, d * 0.015), CIColor(red: 0.75, green: 0.94, blue: 0.78)))
      }
      let camera = CIImage(cvPixelBuffer: face, options: [.colorSpace: NSNull()])
      let side = min(camera.extent.width, camera.extent.height)
      // The middle square, sized to the circle and mirrored, as you see yourself on screen.
      let me = camera
        .transformed(by: CGAffineTransform(translationX: -camera.extent.midX, y: -camera.extent.midY))
        .transformed(by: CGAffineTransform(scaleX: -d / side, y: d / side))
        .transformed(by: CGAffineTransform(translationX: middle.x, y: middle.y))
      let move = CGAffineTransform(translationX: middle.x, y: middle.y)
      let ringed = masks!.ring.transformed(by: move).composited(over: image)
      image = me.applyingFilter(
        "CIBlendWithAlphaMask",
        parameters: [
          kCIInputBackgroundImageKey: ringed,
          kCIInputMaskImageKey: masks!.face.transformed(by: move),
        ])
    }
    context.render(image.cropped(to: full), to: out, bounds: full, colorSpace: nil)
  }
}

/// Writes a video of the screen with you in it, and your voice.
/// Everything is called on `queue`, so nothing here needs a lock.
final class FaceMovie: @unchecked Sendable {
  let queue: DispatchQueue
  private let writer: AVAssetWriter
  private let video: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private var audio: AVAssetWriterInput?
  private let feed: FaceFeed
  private let compositor = FaceCompositor()
  private var screen: CVPixelBuffer?
  private var last = CMTime.invalid
  private var finished = false
  /// Without a camera to set the pace, every new picture of the screen is a frame.
  var followsScreen = false
  /// The first frame is in the file.
  var began: () -> Void = {}
  /// Each frame as it went into the file, with you in it.
  var drawn: (CVPixelBuffer) -> Void = { _ in }
  /// The file cannot be written any further.
  var broke: (Error) -> Void = { _ in }

  init(url: URL, width: Int, height: Int, sound: Bool, feed: FaceFeed, queue: DispatchQueue) throws {
    self.queue = queue
    self.feed = feed
    writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    // What is written stays readable if something ends it early.
    writer.movieFragmentInterval = CMTime(value: 2, timescale: 1)
    video = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoColorPropertiesKey: [
          AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
          AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
          AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
        AVVideoCompressionPropertiesKey: [
          AVVideoAverageBitRateKey: max(1_000_000, width * height * 4),
          AVVideoExpectedSourceFrameRateKey: 30,
          // Out of order and never quite on time, frames break a file written in parts.
          AVVideoAllowFrameReorderingKey: false,
          AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
        ],
      ])
    video.expectsMediaDataInRealTime = true
    adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: video,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
      ])
    guard writer.canAdd(video) else { throw Issue("The video could not be set up.") }
    writer.add(video)
    if sound {
      let input = AVAssetWriterInput(
        mediaType: .audio,
        outputSettings: [
          AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
          AVEncoderBitRateKey: 96_000,
        ])
      input.expectsMediaDataInRealTime = true
      guard writer.canAdd(input) else { throw Issue("The sound could not be set up.") }
      writer.add(input)
      audio = input
    }
    guard writer.startWriting() else { throw writer.error ?? Issue("The video could not start.") }
  }

  /// The screen as it is now. A still screen sends nothing, so the last one is kept.
  func picture(_ buffer: CVPixelBuffer) {
    let first = screen == nil
    screen = buffer
    let now = FaceFeed.now
    // Until the camera shows something, and after it stopped, the screen sets the pace itself.
    if first || followsScreen || feed.latest(at: now) == nil { frame(at: now) }
  }

  /// A camera picture sets the pace and the time, so lips and voice stay together.
  func face(at time: CMTime) { frame(at: time) }

  /// Keeps the video moving when no camera picture has arrived for a moment.
  func tick(at now: CMTime) {
    guard last.isValid, CMTimeSubtract(now, last).seconds > 0.1 else { return }
    // A little behind, so a camera picture that is on its way is not too old to use.
    frame(at: CMTimeSubtract(now, CMTime(value: 1, timescale: 20)))
  }

  private func frame(at time: CMTime, closing: Bool = false) {
    guard !finished, let screen, writer.status == .writing, video.isReadyForMoreMediaData,
      !last.isValid || CMTimeSubtract(time, last).seconds > (closing ? 0 : 1.0 / 45),
      let pool = adaptor.pixelBufferPool
    else { return check() }
    var made: CVPixelBuffer?
    guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let made
    else { return }
    let start = !last.isValid
    if start { writer.startSession(atSourceTime: time) }
    compositor.draw(screen, face: feed.latest(at: time), spot: feed.spot, into: made)
    guard adaptor.append(made, withPresentationTime: time) else { return check() }
    last = time
    drawn(made)
    if start { began() }
  }

  func sound(_ buffer: CMSampleBuffer) {
    guard !finished, last.isValid, writer.status == .writing, let audio,
      audio.isReadyForMoreMediaData, let mono = Self.mono(buffer)
    else { return }
    if !audio.append(mono) { check() }
  }

  private func check() {
    guard !finished, writer.status == .failed else { return }
    finished = true
    broke(writer.error ?? Issue("The video could not be written."))
  }

  /// Ends the file. Answers with an error when it has no picture or could not be completed.
  func finish(done: @escaping @Sendable (Error?) -> Void) {
    frame(at: FaceFeed.now, closing: true)
    finished = true
    screen = nil
    guard writer.status == .writing, last.isValid else {
      let error = writer.error ?? Issue("The video has no picture in it.")
      // Cancelling deletes the file. After a failure, what was written is worth keeping.
      if !last.isValid { writer.cancelWriting() }
      return done(error)
    }
    video.markAsFinished()
    audio?.markAsFinished()
    writer.finishWriting { [writer] in
      done(writer.status == .completed ? nil : writer.error ?? Issue("The video was not finished."))
    }
  }

  /// The first channel as plain samples. A microphone gives its own format: many USB ones have 24
  /// bits, and leaving one out would make every video with it silent.
  static func samples(_ buffer: CMSampleBuffer) -> [Float]? {
    guard let format = buffer.formatDescription?.audioStreamBasicDescription,
      format.mFormatID == kAudioFormatLinearPCM
    else { return nil }
    let flags = format.mFormatFlags, bits = Int(format.mBitsPerChannel)
    let apart = flags & kAudioFormatFlagIsNonInterleaved != 0
    let channels = apart ? 1 : max(1, Int(format.mChannelsPerFrame))
    let frame = Int(format.mBytesPerFrame), wide = frame / channels
    guard bits > 0, wide * 8 >= bits, wide <= 8 else { return nil }
    let isFloat = flags & kAudioFormatFlagIsFloat != 0
    guard isFloat ? bits == wide * 8 && (bits == 32 || bits == 64) : wide <= 4 else { return nil }
    let big = flags & kAudioFormatFlagIsBigEndian != 0
    let signed = flags & kAudioFormatFlagIsSignedInteger != 0
    // In a container that is wider than the sample, it sits at the top or at the bottom.
    let low = bits < wide * 8 && flags & kAudioFormatFlagIsAlignedHigh == 0
    let samples: [Float]? = try? buffer.withAudioBufferList { list, _ in
      guard let first = list.first, let data = first.mData else { return nil }
      let raw = UnsafeRawBufferPointer(start: data, count: Int(first.mDataByteSize))
      return (0..<raw.count / frame).map { index in
        var value: UInt64 = 0
        for byte in 0..<wide {
          value |= UInt64(raw[index * frame + byte]) << UInt64(8 * (big ? wide - 1 - byte : byte))
        }
        if isFloat {
          return bits == 32
            ? Float(bitPattern: UInt32(truncatingIfNeeded: value)) : Float(Double(bitPattern: value))
        }
        // The top bit of the sample becomes the top bit of the number, whatever its size.
        value <<= UInt64(64 - (low ? bits : wide * 8))
        if !signed { value ^= 1 << 63 }
        return Float(Double(Int64(bitPattern: value)) / 0x1p63)
      }
    }
    return samples.flatMap { $0.isEmpty ? nil : $0 }
  }
  /// One channel of plain samples, whatever the microphone gives. More than two channels
  /// would otherwise be able to fail the whole file.
  static func mono(_ buffer: CMSampleBuffer) -> CMSampleBuffer? {
    guard var format = buffer.formatDescription?.audioStreamBasicDescription,
      let samples = samples(buffer)
    else { return nil }
    format.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
    format.mChannelsPerFrame = 1
    format.mBitsPerChannel = 32
    format.mBytesPerFrame = 4
    format.mBytesPerPacket = 4
    format.mFramesPerPacket = 1
    var description: CMAudioFormatDescription?
    var block: CMBlockBuffer?
    var made: CMSampleBuffer?
    let bytes = samples.count * 4
    guard
      CMAudioFormatDescriptionCreate(
        allocator: nil, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0,
        magicCookie: nil, extensions: nil, formatDescriptionOut: &description) == noErr,
      CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
        customBlockSource: nil, offsetToData: 0, dataLength: bytes,
        flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr,
      let block, let description,
      samples.withUnsafeBytes({
        CMBlockBufferReplaceDataBytes(
          with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes)
      }) == noErr,
      CMAudioSampleBufferCreateReadyWithPacketDescriptions(
        allocator: nil, dataBuffer: block, formatDescription: description,
        sampleCount: samples.count, presentationTimeStamp: buffer.presentationTimeStamp,
        packetDescriptions: nil, sampleBufferOut: &made) == noErr
    else { return nil }
    return made
  }
}
