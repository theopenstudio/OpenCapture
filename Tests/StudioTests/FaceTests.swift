import AVFoundation
import AppKit
import CoreImage
import Testing

@testable import Studio

/// A camera that only pretends. It gives one green picture with a red left edge.
@MainActor final class FakeCamera: FaceSource {
  var starts = 0, stops = 0, on = false, broken = false, slow = false, waits = false
  var preview: CALayer? { on ? CALayer() : nil }
  private var run = 0
  private(set) var feed: FaceFeed?
  /// The cameras that are connected, the chosen one, the Mac's, and the one in use.
  var connected = ["built-in"], chosen: String?, mac: String? = "built-in"
  private(set) var camera: String?
  func start(into feed: FaceFeed, without lost: Set<String>) async throws {
    starts += 1
    run += 1
    let mine = run
    if slow { try await Task.sleep(nanoseconds: 80_000_000) }
    while waits { try await Task.sleep(nanoseconds: 5_000_000) }
    if broken { throw Issue("The camera is in use.") }
    guard mine == run else { throw CancellationError() }
    guard let found = FaceCamera.pick(chosen: chosen, mac: mac, connected: connected, without: lost)
    else { throw Issue("No camera was found.") }
    camera = found
    self.feed = feed
    on = true
    send()
  }
  func stop() {
    run += 1
    if on { stops += 1 }
    on = false
    camera = nil
  }
  func send() { feed?.push(facePicture(), at: FaceFeed.now) }
}

func picture(_ width: Int, _ height: Int, _ paint: (CGContext) -> Void) -> CVPixelBuffer {
  var made: CVPixelBuffer?
  CVPixelBufferCreate(
    nil, width, height, kCVPixelFormatType_32BGRA,
    [kCVPixelBufferIOSurfacePropertiesKey: [String: Any]()] as CFDictionary, &made)
  let buffer = made!
  CVPixelBufferLockBaseAddress(buffer, [])
  defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
  paint(
    CGContext(
      data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        | CGBitmapInfo.byteOrder32Little.rawValue)!)
  return buffer
}
private func screenPicture() -> CVPixelBuffer {
  picture(640, 360) {
    $0.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
    $0.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
  }
}
func facePicture() -> CVPixelBuffer {
  picture(320, 180) {
    $0.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
    $0.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
    // The left edge of the middle square, to see that you are mirrored.
    $0.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    $0.fill(CGRect(x: 70, y: 0, width: 50, height: 180))
  }
}
private func tone(at time: CMTime, channels: Int) -> CMSampleBuffer {
  let format = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: AVAudioChannelCount(channels),
    interleaved: false)!
  let sound = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1600)!
  sound.frameLength = 1600
  for channel in 0..<channels {
    for i in 0..<1600 { sound.floatChannelData![channel][i] = Float(sin(Double(i) * 0.06)) * 0.4 }
  }
  var timing = CMSampleTimingInfo(
    duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: time,
    decodeTimeStamp: .invalid)
  var made: CMSampleBuffer?
  CMSampleBufferCreate(
    allocator: nil, dataBuffer: nil, dataReady: false, makeDataReadyCallback: nil, refcon: nil,
    formatDescription: format.formatDescription, sampleCount: 1600, sampleTimingEntryCount: 1,
    sampleTimingArray: &timing, sampleSizeEntryCount: 0, sampleSizeArray: nil,
    sampleBufferOut: &made)
  CMSampleBufferSetDataBufferFromAudioBufferList(
    made!, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0,
    bufferList: sound.audioBufferList)
  return made!
}

/// The bytes of a microphone with whole numbers, the way it really sends them.
private func raw(
  _ samples: [Double], bits: Int, bytes: Int, flags: AudioFormatFlags = 0, channels: Int = 1, at time: CMTime = .zero
) -> CMSampleBuffer {
  let high = flags & kAudioFormatFlagIsAlignedHigh != 0, big = flags & kAudioFormatFlagIsBigEndian != 0
  var data = [UInt8]()
  for sample in samples {
    for channel in 0..<channels {
      // Only the first channel has the sound.
      var value = Int64(((channel == 0 ? sample : 0) * Double(Int64(1) << (bits - 1))).rounded())
      if high { value <<= Int64(bytes * 8 - bits) }
      let parts = (0..<bytes).map { UInt8(truncatingIfNeeded: value >> Int64(8 * $0)) }
      data += big ? parts.reversed() : parts
    }
  }
  let frame = UInt32(bytes * channels)
  var format = AudioStreamBasicDescription(
    mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
    mFormatFlags: flags | kAudioFormatFlagIsSignedInteger | (bits == bytes * 8 ? kAudioFormatFlagIsPacked : 0),
    mBytesPerPacket: frame, mFramesPerPacket: 1, mBytesPerFrame: frame, mChannelsPerFrame: UInt32(channels),
    mBitsPerChannel: UInt32(bits), mReserved: 0)
  var description: CMAudioFormatDescription?, block: CMBlockBuffer?, made: CMSampleBuffer?
  CMAudioFormatDescriptionCreate(
    allocator: nil, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
    extensions: nil, formatDescriptionOut: &description)
  CMBlockBufferCreateWithMemoryBlock(
    allocator: nil, memoryBlock: nil, blockLength: data.count, blockAllocator: nil, customBlockSource: nil,
    offsetToData: 0, dataLength: data.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
  CMBlockBufferReplaceDataBytes(with: data, blockBuffer: block!, offsetIntoDestination: 0, dataLength: data.count)
  CMAudioSampleBufferCreateReadyWithPacketDescriptions(
    allocator: nil, dataBuffer: block!, formatDescription: description!, sampleCount: samples.count,
    presentationTimeStamp: time, packetDescriptions: nil, sampleBufferOut: &made)
  return made!
}

/// Red, green and blue at a place counted from the bottom left.
private func color(_ image: CGImage, _ x: CGFloat, _ y: CGFloat) -> (r: Int, g: Int, b: Int) {
  var pixel = [UInt8](repeating: 0, count: 4)
  let context = CGContext(
    data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
    space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  context.draw(
    image, in: CGRect(x: -x, y: -y, width: CGFloat(image.width), height: CGFloat(image.height)))
  return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
}

struct FaceLayoutTests {
  @Test func theBubbleStaysInsideAndItsSpotComesBack() {
    let area = CGRect(x: -500, y: 200, width: 1000, height: 600)
    let d = FaceLayout.diameter(in: area.size)
    #expect(d == 132)
    for spot in [FaceSpot.standard, FaceSpot(x: 0, y: 1), FaceSpot(x: 0.3, y: 0.7)] {
      let frame = FaceLayout.frame(spot, in: area, diameter: d)
      #expect(area.contains(frame))
      let back = FaceLayout.spot(at: frame.origin, in: area, diameter: d)
      #expect(abs(back.x - spot.x) < 0.001 && abs(back.y - spot.y) < 0.001)
    }
    #expect(
      FaceLayout.spot(at: CGPoint(x: 9000, y: -9000), in: area, diameter: d) == FaceSpot.standard)
    // An area smaller than the smallest bubble on screen.
    let small = CGRect(x: 0, y: 0, width: 50, height: 40)
    let tiny = FaceLayout.diameter(in: small.size, atLeast: FaceLayout.smallest)
    #expect(tiny == 40 && small.contains(FaceLayout.frame(.standard, in: small, diameter: tiny)))
  }
  @Test func anOldCameraPictureIsNotDrawn() {
    let feed = FaceFeed()
    let then = CMTime(seconds: 100, preferredTimescale: 600)
    feed.push(facePicture(), at: then)
    #expect(feed.latest(at: CMTime(seconds: 101, preferredTimescale: 600)) != nil)
    #expect(feed.latest(at: CMTime(seconds: 102, preferredTimescale: 600)) == nil)
    feed.clear()
    #expect(feed.latest(at: then) == nil)
  }
}

/// Renders short videos from made-up screen, camera and microphone, and looks at the pixels.
struct FaceMovieTests {
  private func render(
    sound: Bool, channels: Int = 2, spoken: Bool = true, spot: FaceSpot = .standard,
    lostAfter: Int? = nil, microphone: ((CMTime) -> CMSampleBuffer)? = nil, to url: URL
  ) async throws {
    let feed = FaceFeed(), queue = DispatchQueue(label: "face.test")
    feed.spot = spot
    let movie = try FaceMovie(
      url: url, width: 640, height: 360, sound: sound, feed: feed, queue: queue)
    let start = FaceFeed.now
    let camera = facePicture(), screen = screenPicture()
    for i in 0..<60 {
      let time = CMTimeAdd(start, CMTime(value: CMTimeValue(i), timescale: 30))
      queue.sync {
        if let lostAfter, i >= lostAfter { feed.clear() } else { feed.push(camera, at: time) }
        if i == 0 { movie.picture(screen) }
        movie.face(at: time)
        if sound, spoken { movie.sound(microphone?(time) ?? tone(at: time, channels: channels)) }
      }
      try await Task.sleep(nanoseconds: 12_000_000)
    }
    let error: Error? = await withCheckedContinuation { next in
      queue.async { movie.finish { next.resume(returning: $0) } }
    }
    #expect(error == nil)
  }
  /// Frames never come exactly on time. With frames out of order in the file, macOS 27.2 gave up on
  /// about half of such videos once they were longer than two seconds.
  @Test func unevenFramesNeverBreakTheFile() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let screen = screenPicture()
    try await withThrowingTaskGroup(of: String?.self) { group in
      for number in 0..<6 {
        let url = folder.appendingPathComponent("\(number).mp4")
        let queue = DispatchQueue(label: "face.uneven.\(number)")
        let movie = try FaceMovie(
          url: url, width: 640, height: 360, sound: false, feed: FaceFeed(), queue: queue)
        var broken: Error?
        movie.broke = { broken = $0 }
        group.addTask {
          var time = FaceFeed.now
          let end = CMTimeAdd(time, CMTime(value: 7, timescale: 1))
          while time < end {
            queue.sync {
              movie.picture(screen)
              movie.face(at: time)
            }
            time = CMTimeAdd(time, CMTime(seconds: .random(in: 0.033..<0.045), preferredTimescale: 1_000_000_000))
            try await Task.sleep(nanoseconds: 4_000_000)
          }
          let error: Error? = await withCheckedContinuation { next in
            queue.async { movie.finish { next.resume(returning: $0) } }
          }
          return (broken ?? error).map { "\(number): \($0)" }
        }
      }
      for try await problem in group { #expect(problem == nil) }
    }
  }
  private func folder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("OpenCapture-face-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }
  private func frame(_ url: URL, at seconds: Double) async throws -> CGImage {
    let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    maker.requestedTimeToleranceBefore = .zero
    maker.requestedTimeToleranceAfter = .zero
    return try await maker.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
  }

  @Test(.disabled(if: onGitHub, "Needs video rendered in real time, which GitHub's virtual Mac cannot do"))
  func theFrameHasYouInsideTheCircleAndTheScreenOutside() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    for spot in [FaceSpot.standard, FaceSpot(x: 0, y: 1)] {
      let url = folder.appendingPathComponent("\(spot.x).mp4")
      try await render(sound: true, spot: spot, to: url)
      let image = try await frame(url, at: 1)
      let d = FaceLayout.diameter(in: CGSize(width: 640, height: 360))
      let place = FaceLayout.frame(spot, in: CGRect(x: 0, y: 0, width: 640, height: 360), diameter: d)
      let middle = color(image, place.midX, place.midY)
      #expect(middle.g > 200 && middle.b < 70, "\(middle)")
      // The camera's left edge is on the right: you are mirrored.
      let right = color(image, place.maxX - d * 0.1, place.midY)
      #expect(right.r > 200 && right.g < 70, "\(right)")
      // Just outside the circle, and inside its square: the screen.
      let corner = color(image, place.minX + 3, place.minY + 3)
      #expect(corner.b > 200 && corner.g < 70, "\(corner)")
      let far = color(image, 640 - place.midX, 360 - place.midY)
      #expect(far.b > 200 && far.g < 70, "\(far)")
      let asset = AVURLAsset(url: url)
      #expect(try await asset.load(.isPlayable))
      #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
      let length = try await asset.load(.duration).seconds
      #expect(length > 1.8 && length < 2.4, "\(length)")
      if spot == .standard, let kept = ProcessInfo.processInfo.environment["OPENCAPTURE_FACE_FRAME"] {
        try ScreenPicture.save(image, to: URL(fileURLWithPath: kept))
      }
    }
  }
  /// The camera takes a second to open. The video has been running, and moving, since the start.
  @Test(.disabled(if: onGitHub, "Needs video rendered in real time, which GitHub's virtual Mac cannot do"))
  func theScreenKeepsItsPaceUntilTheCameraJoins() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("late.mp4")
    let feed = FaceFeed(), queue = DispatchQueue(label: "face.late")
    let movie = try FaceMovie(
      url: url, width: 640, height: 360, sound: false, feed: feed, queue: queue)
    let camera = facePicture(), screen = screenPicture()
    for i in 0..<50 {
      let time = FaceFeed.now
      queue.sync {
        movie.picture(screen)
        if i >= 25 {
          feed.push(camera, at: time)
          movie.face(at: time)
        }
        movie.tick(at: time)
      }
      try await Task.sleep(nanoseconds: 33_000_000)
    }
    let error: Error? = await withCheckedContinuation { next in
      queue.async { movie.finish { next.resume(returning: $0) } }
    }
    #expect(error == nil)
    let d = FaceLayout.diameter(in: CGSize(width: 640, height: 360))
    let place = FaceLayout.frame(
      .standard, in: CGRect(x: 0, y: 0, width: 640, height: 360), diameter: d)
    let before = color(try await frame(url, at: 0.3), place.midX, place.midY)
    let after = color(try await frame(url, at: 1.5), place.midX, place.midY)
    #expect(before.b > 200 && before.g < 70 && after.g > 200, "\(before) \(after)")
    let track = try #require(
      try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
    let rate = try await track.load(.nominalFrameRate)
    #expect(rate > 18, "\(rate)")
  }
  @Test func aCameraThatStopsLeavesTheRestOfTheVideo() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("lost.mp4")
    try await render(sound: false, lostAfter: 30, to: url)
    let d = FaceLayout.diameter(in: CGSize(width: 640, height: 360))
    let place = FaceLayout.frame(
      .standard, in: CGRect(x: 0, y: 0, width: 640, height: 360), diameter: d)
    let before = color(try await frame(url, at: 0.5), place.midX, place.midY)
    let after = color(try await frame(url, at: 1.6), place.midX, place.midY)
    #expect(before.g > 200 && after.b > 200 && after.g < 70, "\(before) \(after)")
    #expect(try await AVURLAsset(url: url).load(.duration).seconds > 1.8)
  }
  @Test(.disabled(if: onGitHub, "Needs video rendered in real time, which GitHub's virtual Mac cannot do"))
  func aSilentMicrophoneDoesNotHoldTheVideoBack() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("quiet.mp4")
    try await render(sound: true, spoken: false, to: url)
    let asset = AVURLAsset(url: url)
    #expect(try await asset.load(.isPlayable))
    let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
    let rate = try await track.load(.nominalFrameRate)
    #expect(rate > 25, "\(rate)")
  }
  /// The face button: the screen alone, then you, then the screen alone, then you again.
  @Test(.disabled(if: onGitHub, "Needs video rendered in real time, which GitHub's virtual Mac cannot do"))
  func aFaceThatJoinsLeavesAndReturnsGivesOneVideo() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("button.mp4")
    let feed = FaceFeed(), queue = DispatchQueue(label: "face.button")
    let movie = try FaceMovie(url: url, width: 640, height: 360, sound: true, feed: feed, queue: queue)
    movie.followsScreen = true
    let camera = facePicture(), screen = screenPicture()
    let start = FaceFeed.now
    for i in 0..<120 {
      let time = FaceFeed.now, you = (30..<60).contains(i) || i >= 90
      queue.sync {
        if i == 30 || i == 90 { movie.followsScreen = false }
        if i == 60 {
          feed.clear()
          movie.followsScreen = true
        }
        if you { feed.push(camera, at: time) }
        movie.picture(screen)
        if you { movie.face(at: time) }
        movie.tick(at: time)
        movie.sound(tone(at: time, channels: 1))
      }
      let wait = CMTimeSubtract(CMTimeAdd(start, CMTime(value: CMTimeValue(i + 1), timescale: 30)), FaceFeed.now).seconds
      if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
    }
    let error: Error? = await withCheckedContinuation { next in
      queue.async { movie.finish { next.resume(returning: $0) } }
    }
    #expect(error == nil)
    let d = FaceLayout.diameter(in: CGSize(width: 640, height: 360))
    let place = FaceLayout.frame(.standard, in: CGRect(x: 0, y: 0, width: 640, height: 360), diameter: d)
    for (seconds, you) in [(0.5, false), (1.5, true), (2.6, false), (3.5, true)] {
      let seen = color(try await frame(url, at: seconds), place.midX, place.midY)
      #expect(you ? seen.g > 200 && seen.b < 70 : seen.b > 200 && seen.g < 70, "\(seconds): \(seen)")
    }
    let asset = AVURLAsset(url: url)
    let length = try await asset.load(.duration).seconds
    #expect(length > 3.8 && length < 4.4, "\(length)")
    let pictures = try await asset.loadTracks(withMediaType: .video)
    #expect(pictures.count == 1)
    #expect(try await pictures[0].load(.naturalSize) == CGSize(width: 640, height: 360))
    #expect(try await pictures[0].load(.nominalFrameRate) > 20)
    let sound = try #require(try await asset.loadTracks(withMediaType: .audio).first)
    #expect(try await sound.load(.timeRange).duration.seconds > 3.7)
  }
  /// The whole screen is recorded for a while, and then only a part of it is wanted.
  @Test func anotherFileTakesOverWithEveryWordAndNothingOfTheFirstPicture() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = folder.appendingPathComponent("whole.mp4"), second = folder.appendingPathComponent("part.mp4")
    let queue = DispatchQueue(label: "face.over"), feed = FaceFeed()
    let whole = try FaceMovie(url: first, width: 640, height: 360, sound: true, feed: feed, queue: queue)
    whole.followsScreen = true
    whole.keepsVoice = true
    let part = try FaceMovie(url: second, width: 200, height: 300, sound: true, feed: feed, queue: queue)
    let blue = screenPicture()
    let green = picture(200, 300) {
      $0.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
      $0.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
    }
    var writing = whole
    let start = FaceFeed.now
    for i in 0..<90 {
      queue.sync {
        if i == 40 {
          #expect(part.takeOver(from: whole, green))
          whole.keepsVoice = false
          writing = part
        }
        writing.picture(writing === whole ? blue : green)
        // The time of the sound is exact, whatever the test's own pace is.
        writing.sound(tone(at: CMTimeAdd(start, CMTime(value: CMTimeValue(i + 1), timescale: 30)), channels: 1))
      }
      let next = CMTimeAdd(start, CMTime(value: CMTimeValue(i + 1), timescale: 30))
      let wait = CMTimeSubtract(next, FaceFeed.now).seconds
      if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
    }
    for movie in [whole, part] {
      let error: Error? = await withCheckedContinuation { next in
        queue.async { movie.finish { next.resume(returning: $0) } }
      }
      #expect(error == nil)
    }
    let asset = AVURLAsset(url: second)
    let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
    #expect(try await track.load(.naturalSize) == CGSize(width: 200, height: 300))
    #expect(try await asset.load(.duration).seconds > 2.9)
    for time in [0, 0.6, 1.2, 2.5] {
      let seen = color(try await frame(second, at: time), 100, 150)
      #expect(seen.g > 200 && seen.b < 70, "\(time): \(seen)")
    }
    // Every tenth of a second from the first word to the last has sound in it.
    let sound = try #require(try await asset.loadTracks(withMediaType: .audio).first)
    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(
      track: sound,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 48_000,
      ])
    reader.add(output)
    #expect(reader.startReading())
    var samples = [Int16]()
    while let buffer = output.copyNextSampleBuffer() {
      guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
      var bytes = [Int16](repeating: 0, count: CMBlockBufferGetDataLength(block) / 2)
      let count = bytes.count * 2
      bytes.withUnsafeMutableBytes {
        _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count, destination: $0.baseAddress!)
      }
      samples += bytes
    }
    let spans = stride(from: 4800, to: samples.count - 9600, by: 4800).map { at in
      samples[at..<at + 4800].reduce(0) { max($0, abs(Int($1))) }
    }
    #expect(spans.count > 25 && spans.allSatisfy { $0 > 6000 }, "\(spans)")
  }
  /// Many USB microphones record in 24 bits. Every video with one of them was silent.
  @Test func soundOfEveryKindIsRead() throws {
    let wave = [0, 0.5, -0.5, 0.25, -1]
    let kinds: [(bits: Int, bytes: Int, flags: AudioFormatFlags, channels: Int)] = [
      (16, 2, 0, 1), (24, 3, 0, 1), (32, 4, 0, 1), (24, 4, 0, 1), (24, 4, kAudioFormatFlagIsAlignedHigh, 1),
      (16, 2, kAudioFormatFlagIsBigEndian, 1), (24, 3, kAudioFormatFlagIsBigEndian, 1), (24, 3, 0, 2), (24, 3, 0, 4),
    ]
    for kind in kinds {
      let buffer = raw(wave, bits: kind.bits, bytes: kind.bytes, flags: kind.flags, channels: kind.channels)
      let read = try #require(FaceMovie.samples(buffer), "\(kind)")
      #expect(read.count == wave.count && zip(read, wave).allSatisfy { abs(Double($0) - $1) < 0.001 }, "\(kind) \(read)")
      #expect(FaceMovie.mono(buffer)?.numSamples == wave.count, "\(kind)")
    }
  }
  @Test func aMicrophoneWith24BitsIsHeardInTheVideo() async throws {
    let folder = try folder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("usb.mp4"), wave = (0..<1600).map { sin(Double($0) * 0.06) * 0.4 }
    try await render(sound: true, microphone: { raw(wave, bits: 24, bytes: 3, at: $0) }, to: url)
    let asset = AVURLAsset(url: url)
    let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
    #expect(try await track.load(.timeRange).duration.seconds > 1.5)
    // The wave itself, not only a track.
    let file = try AVAudioFile(forReading: url)
    let sound = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 48_000))
    try file.read(into: sound)
    let loudest = (0..<Int(sound.frameLength)).map { abs(sound.floatChannelData![0][$0]) }.max() ?? 0
    #expect(loudest > 0.3 && loudest < 0.6, "\(loudest)")
  }
  @Test func manyChannelsBecomeOne() throws {
    let mono = try #require(FaceMovie.mono(tone(at: .zero, channels: 2)))
    #expect(mono.formatDescription?.audioStreamBasicDescription?.mChannelsPerFrame == 1)
    #expect(mono.numSamples == 1600)
  }
}

@MainActor struct FaceModeTests {
  private func bench(on: Bool = true) -> (SnapBench, FakeCamera) {
    let b = SnapBench(), camera = FakeCamera()
    b.s.faceSource = camera
    b.s.cameraAccess = { .authorized }
    b.s.askCamera = { false }
    b.s.onFace = { $0 == nil ? nil : 4242 }
    if on { b.s.library.preferences.snapFace = true }
    return (b, camera)
  }
  private func video(_ b: SnapBench) {
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
  }

  @Test func offByDefaultAndTheCameraIsNeverTouched() async throws {
    let (b, camera) = bench(on: false)
    defer { b.end() }
    #expect(b.s.library.preferences.snapFace == nil)
    video(b)
    try await b.until { b.s.snapFilmRunning }
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
    #expect(camera.starts == 0 && b.film.face == nil && b.s.receipt == "Copied to clipboard")
  }
  @Test func theCameraRunsOnlyForTheVideo() async throws {
    let (b, camera) = bench()
    defer { b.end() }
    b.s.snap()
    #expect(camera.starts == 0)
    b.s.pickerChanged(video: true, camera: true)
    try await b.until { camera.on }
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    #expect(camera.on && camera.starts == 1 && b.film.face?.window == 4242)
    b.s.moveFace(FaceSpot(x: 0, y: 1), done: true)
    #expect(b.s.library.preferences.snapFaceSpot == FaceSpot(x: 0, y: 1))
    b.s.finishSnap()
    #expect(!camera.on)
    try await b.until { b.s.shownSnap != nil }
    #expect(camera.stops == 1 && b.s.faceNote == nil)
  }
  @Test func turningToPictureOrGivingUpTurnsTheCameraOff() async throws {
    let (b, camera) = bench()
    defer { b.end() }
    camera.slow = true
    b.s.snap()
    b.s.pickerChanged(video: true, camera: true)
    b.s.pickerChanged(video: false, camera: true)
    b.s.pickerChanged(video: true, camera: true)
    b.s.snap()
    try await Task.sleep(nanoseconds: 200_000_000)
    #expect(b.s.snapState == .off && !camera.on)
    b.s.snap()
    b.s.pickerChanged(video: true, camera: true)
    try await b.until { camera.on }
    b.s.pickerChanged(video: true, camera: false)
    #expect(!camera.on && b.s.library.preferences.snapFace == nil)
  }
  @Test func aCameraThatCannotStartNeverStopsTheVideo() async throws {
    for refused in [false, true] {
      let (b, camera) = bench()
      defer { b.end() }
      camera.broken = !refused
      if refused { b.s.cameraAccess = { .denied } }
      video(b)
      try await b.until { b.s.snapFilmRunning && b.s.faceNote != nil }
      // Without permission it is known at once. Otherwise the video has begun by then.
      #expect((b.film.face == nil) == refused && !camera.on)
      #expect(WidgetSize.shows(b.s) == .filming)
      b.s.finishSnap()
      try await b.until { b.s.shownSnap != nil }
      #expect(b.s.receipt == "Copied · without your camera" && b.s.snaps.snaps.count == 1)
    }
  }
  /// The screen and the voice do not wait for the camera.
  @Test func theVideoStartsBeforeTheCamera() async throws {
    let (b, camera) = bench()
    defer { b.end() }
    camera.waits = true
    video(b)
    try await b.until { b.s.snapFilmRunning }
    b.s.tick(interactive: false)
    #expect(!camera.on && b.film.face != nil && b.s.filmsFace && b.s.faceNote == nil)
    camera.waits = false
    try await b.until { b.s.faceCame }
    #expect(camera.on && b.s.faceNote == nil)
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
    #expect(!camera.on && b.s.receipt == "Copied to clipboard")
  }
  @Test func aVideoThatEndsBeforeTheCameraSaysSo() async throws {
    let (b, camera) = bench()
    defer { b.end() }
    camera.waits = true
    video(b)
    try await b.until { b.s.snapFilmRunning }
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
    #expect(b.s.receipt == "Copied · without your camera")
    camera.waits = false
    try await Task.sleep(nanoseconds: 60_000_000)
    #expect(!camera.on && b.s.faceRun == nil && b.s.faceNote == nil)
  }
  @Test func anUnpluggedCameraIsSaidAndTheVideoGoesOn() async throws {
    let (b, camera) = bench()
    defer { b.end() }
    video(b)
    try await b.until { b.s.snapFilmRunning && b.s.faceCame }
    camera.connected = []
    b.s.faceFeed.clear()
    b.s.followFace()
    try await b.until { b.s.faceNote != nil }
    #expect(b.s.faceNote == Studio.faceless && !camera.on && b.s.snapState == .filming)
    #expect(b.film.stopped == 0)
  }
  @Test func cancelAndQuitTurnTheCameraOff() async throws {
    for quit in [false, true] {
      let (b, camera) = bench()
      defer { b.end() }
      video(b)
      try await b.until { b.s.snapFilmRunning }
      if quit { await b.s.shutdown() } else { b.s.cancelSnap() }
      try await b.until { b.s.snapState == .off }
      #expect(!camera.on && b.s.snaps.snaps.count == (quit ? 1 : 0))
    }
  }
  @Test func theCameraIsAskedForOnlyWhenTurnedOn() async throws {
    let (b, camera) = bench(on: false)
    defer { b.end() }
    var asked = 0
    var allowed = AVAuthorizationStatus.notDetermined
    b.s.cameraAccess = { allowed }
    b.s.askCamera = {
      asked += 1
      allowed = .authorized
      return true
    }
    video(b)
    try await b.until { b.s.snapFilmRunning }
    b.s.finishSnap()
    try await b.until { b.s.shownSnap != nil }
    #expect(asked == 0)
    b.s.setFace(true)
    try await b.until { b.s.library.preferences.snapFace == true }
    // Setting it is not using it.
    #expect(asked == 1 && camera.starts == 0)
  }
  @Test func thePickerBarTellsOfEveryChange() {
    let bar = SnapBarModel()
    var changes = [[Bool]]()
    bar.changed = { changes.append([$0, $1]) }
    bar.set(video: true)
    bar.set(camera: true)
    bar.set(camera: true)
    #expect(changes == [[true, false], [true, true]])
  }
}
