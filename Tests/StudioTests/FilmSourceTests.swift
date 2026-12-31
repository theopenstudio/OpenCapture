import AVFoundation
import Testing

@testable import Studio

struct FilmSourceTests {
  @Test(arguments: [false, true])
  func clearsTheScreenAndAcceptsAnotherPictureInTheSameMovie(withCamera: Bool) async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
    defer { try? FileManager.default.removeItem(at: url) }
    let queue = DispatchQueue(label: "film.source.test")
    let feed = FaceFeed()
    feed.spot = FaceSpot(x: 0.75, y: 0.5)
    let movie = try FaceMovie(url: url, width: 320, height: 180, sound: false, feed: feed, queue: queue)
    let first = try picture(blue: 255, red: 0)
    let replacement = try picture(blue: 0, red: 255)
    let camera = facePicture()
    var corners = [UInt32]()
    var cameraOnBlack = false
    queue.sync {
      movie.followsScreen = true
      movie.drawn = { frame in
        CVPixelBufferLockBaseAddress(frame, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddress(frame) else { return }
        let color = address.load(as: UInt32.self) & 0x00FF_FFFF
        corners.append(color)
        if color == 0 {
          let size = CGSize(width: movie.width, height: movie.height)
          let point = FaceLayout.frame(
            feed.spot, in: CGRect(origin: .zero, size: size), diameter: FaceLayout.diameter(in: size))
          let offset = Int(point.midY) * CVPixelBufferGetBytesPerRow(frame) + Int(point.midX) * 4
          let center = address.load(fromByteOffset: offset, as: UInt32.self)
          cameraOnBlack = cameraOnBlack || center & 0x0000_FF00 != 0
        }
      }
      movie.picture(first)
      if withCamera { feed.push(camera, at: FaceFeed.now) }
      let saved = movie.clearScreen()
      #expect(saved === first)
    }

    for _ in 0..<8 {
      try await Task.sleep(for: .milliseconds(30))
      queue.sync { movie.tick(at: FaceFeed.now) }
    }
    queue.sync { movie.picture(replacement) }
    let error: Error? = await withCheckedContinuation { reply in
      queue.async { movie.finish { reply.resume(returning: $0) } }
    }
    #expect(error == nil)
    queue.sync {
      movie.drawn = { _ in }
      #expect(corners.first == 0x0000_FF)
      #expect(corners.contains(0))
      #expect(corners.last == 0xFF_0000)
      #expect(cameraOnBlack == withCamera)
    }
    let asset = AVURLAsset(url: url)
    let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
    #expect(try await track.load(.naturalSize) == CGSize(width: 320, height: 180))
  }

  private func picture(blue: UInt32, red: UInt32) throws -> CVPixelBuffer {
    var result: CVPixelBuffer?
    CVPixelBufferCreate(
      nil, 320, 180, kCVPixelFormatType_32BGRA,
      [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &result)
    let buffer = try #require(result)
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let address = try #require(CVPixelBufferGetBaseAddress(buffer))
    for row in 0..<180 {
      let pixels = address.advanced(by: row * CVPixelBufferGetBytesPerRow(buffer))
        .assumingMemoryBound(to: UInt32.self)
      for column in 0..<320 {
        pixels[column] = 0xFF00_0000 | red << 16 | blue
      }
    }
    return buffer
  }
}
