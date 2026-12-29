import AVFoundation
import AppKit
import SwiftUI
import Testing

@testable import Studio

/// A microphone that hears nothing is said while there is still time to change it.
@MainActor struct QuietTests {
  /// Plays parts one after the other: seconds, and how loud (0 is silence).
  private func bench(_ parts: [(Double, Float)]) throws -> SnapBench {
    let b = SnapBench()
    try Files.dir(b.folder.appendingPathComponent("Temporary"))
    let url = b.folder.appendingPathComponent("microphone.wav")
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
    let frames = parts.reduce(0) { $0 + Int($1.0 * 16_000) }
    let buffer = try #require(
      AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
    buffer.frameLength = buffer.frameCapacity
    var at = 0
    for (seconds, loud) in parts {
      for i in at..<at + Int(seconds * 16_000) {
        buffer.floatChannelData![0][i] = Float(sin(Double(i) / 6)) * loud
      }
      at += Int(seconds * 16_000)
    }
    try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    b.s.recorder.fixtureInput = url
    b.s.ready = true
    return b
  }
  /// Runs the clock of the app until this moment of the take. Returns when the warning was up.
  private func record(_ b: SnapBench, until end: Double) async throws -> [Double] {
    if b.s.phase == .idle { b.s.act(.lock) }
    var warned = [Double]()
    let limit = b.s.uptime + end + 10
    while b.s.elapsed < end, b.s.uptime < limit {
      b.s.tick(interactive: false)
      if b.s.quietMicrophone != nil { warned.append(b.s.elapsed) }
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    #expect(b.s.elapsed >= end)
    return warned
  }

  @Test func aSilentStartWarnsUntilSoundComesIn() async throws {
    let b = try bench([(5.5, 0), (3, 0.3)])
    defer { b.end() }
    var sizes = [CGFloat]()
    b.s.onHUD = { _ in sizes.append(WidgetSize.of(b.s).height) }
    let warned = try await record(b, until: 7)
    #expect(try #require(warned.first) >= 4 && warned[0] < 4.5)
    #expect(try #require(warned.last) > 5.2 && warned.last! < 5.9)
    // The panel grew for the warning and went back, and the recording went on.
    #expect(sizes.contains(86 + KeysLine.room) && sizes.last == 48 + KeysLine.room)
    #expect(b.s.phase == .recording)
    b.s.discard()
  }
  @Test func itWarnsWhenTheSoundStopsButNotInAPause() async throws {
    let b = try bench([(1, 0.3), (12, 0), (1, 0.3), (18, 0)])
    defer { b.end() }
    let warned = try await record(b, until: 30)
    #expect(try #require(warned.first) >= 28.9 && warned[0] < 29.6)
    b.s.discard()
    #expect(b.s.quietMicrophone == nil)
  }
  /// A tone of about -63 dBFS, much quieter than speech into a microphone turned far down.
  @Test func quietSoundIsNotSilence() async throws {
    let b = try bench([(7, 0.001)])
    defer { b.end() }
    #expect(try await record(b, until: 6).isEmpty)
    b.s.discard()
  }
  @Test func pausingAndCancellingPutTheWarningAway() async throws {
    let b = try bench([(12, 0)])
    defer { b.end() }
    #expect(try await !record(b, until: 4.4).isEmpty)
    b.s.act(.pause)
    #expect(b.s.phase == .paused && b.s.quietMicrophone == nil && WidgetSize.of(b.s).height == 48 + KeysLine.room)
    b.s.act(.pause)
    #expect(try await !record(b, until: 5).isEmpty)
    b.s.act(.cancel)
    #expect(b.s.cancelling && WidgetSize.shows(b.s) == .cancelling)
    b.s.discard()
    #expect(b.s.phase == .idle && b.s.quietMicrophone == nil)
  }
  @Test func theWarningFitsThePanel() throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.phase = .recording
    for name in ["", "RØDE PodMic USB", "Studio Display Microphone with a very long name"] {
      b.s.quietMicrophone = name
      let size = WidgetSize.of(b.s)
      let pill = NSHostingView(rootView: QuietPill(s: b.s, microphone: name).fixedSize())
      #expect(pill.fittingSize.width + 8 <= size.width && size.height == 86 + KeysLine.room)
      // The words themselves need no more than the width they were given.
      let words = NSHostingView(
        rootView: Text(QuietPill.words(name)).font(.system(size: 11.5)).fontWeight(.medium))
      let button = NSHostingView(
        rootView: Text(QuietPill.button).font(.system(size: 11.5)).fontWeight(.semibold))
      #expect(
        words.fittingSize.width + button.fittingSize.width + 26 + 15 + 16
          <= QuietPill.width(name) + 0.5)
    }
  }
}
