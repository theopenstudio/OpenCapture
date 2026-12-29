import AVFoundation
import CoreAudio
import Foundation
import Testing

@testable import Studio

/// Real microphones, stood in for: nothing here opens a device.
@MainActor struct MicrophoneTests {
  private let mac: AudioDeviceID = 1, usb: AudioDeviceID = 7

  @Test func aChosenMicrophoneIsOpenedDirectly() async throws {
    let bench = try Bench(chosen: "usb", connected: ["usb": usb])
    defer { bench.clear() }
    try await bench.start()
    #expect(bench.devices.opened == [usb])
    #expect(bench.devices.askedForMac == 0)
    #expect(bench.recorder.microphone == "Microphone 7")
  }

  @Test func theMacsIsUsedWhenTheChosenOneDoesNotOpen() async throws {
    let bench = try Bench(chosen: "usb", connected: ["usb": usb])
    defer { bench.clear() }
    bench.devices.broken = [usb]
    try await bench.start()
    #expect(bench.devices.opened == [usb, mac])
    #expect(bench.recorder.microphone == "Microphone 1")
    try bench.devices.hear(seconds: 0.5)
    #expect(abs(bench.recorder.elapsed - 0.5) < 0.01)
    // It does not go back and forth, and it follows the Mac meanwhile.
    bench.devices.latest.changed()
    try await Task.sleep(nanoseconds: 200_000_000)
    #expect(bench.devices.opened == [usb, mac])
    bench.devices.mac = 2
    bench.devices.latest.changed()
    // The chosen one gets a few more tries first, as with any change.
    for _ in 0..<300 where bench.devices.opened.last != 2 {
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    #expect(bench.devices.opened.last == 2)
  }

  /// All that was said before and after a change is in the one file.
  @Test func aTakeGoesOnWhenTheDeviceChanges() async throws {
    let bench = try Bench()
    defer { bench.clear() }
    bench.devices.rates = [1: 16000, 2: 48000]
    try await bench.start()
    try bench.devices.hear(seconds: 1)
    // The Mac changes to another microphone.
    bench.devices.mac = 2
    bench.devices.latest.changed()
    try await bench.opened(2)
    try bench.devices.hear(seconds: 1)
    // That one changes its format.
    bench.devices.rates[2] = 24000
    bench.devices.latest.running = false
    bench.devices.latest.changed()
    try await bench.opened(3)
    try bench.devices.hear(seconds: 1)
    #expect(bench.devices.opened == [1, 2, 2])
    #expect(bench.devices.all[0].stopped && bench.devices.all[1].stopped)
    let total = bench.recorder.elapsed
    #expect(abs(total - 3) < 0.05 && bench.failures == 0)
    bench.recorder.stop()
    let file = try AVAudioFile(forReading: bench.take)
    #expect(file.processingFormat.sampleRate == 16000)
    #expect(abs(Double(file.length) / 16000 - total) < 0.001)
  }

  @Test func aChosenMicrophoneDoesNotFollowTheMac() async throws {
    let bench = try Bench(chosen: "usb", connected: ["usb": usb])
    defer { bench.clear() }
    try await bench.start()
    bench.devices.mac = 2
    bench.devices.latest.changed()
    try await Task.sleep(nanoseconds: 200_000_000)
    #expect(bench.devices.opened == [usb])
  }

  @Test func whatHasArrivedIsKeptWhenTheTakeStopsOrPauses() async throws {
    let bench = try Bench()
    defer { bench.clear() }
    try await bench.start()
    try bench.devices.hear(seconds: 0.5, held: true)
    bench.recorder.pause()
    // Said while paused, and not yet heard when the take goes on.
    try bench.devices.hear(seconds: 0.5, held: true)
    try bench.recorder.resume()
    try bench.devices.hear(seconds: 0.25, held: true)
    bench.recorder.stop()
    let file = try AVAudioFile(forReading: bench.take)
    #expect(file.length == 12000)
  }

  @Test func aDeviceWithManyChannelsIsRecorded() async throws {
    let bench = try Bench()
    defer { bench.clear() }
    bench.devices.channels = 4
    try await bench.start()
    try bench.devices.hear(seconds: 0.5)
    bench.recorder.stop()
    let file = try AVAudioFile(forReading: bench.take)
    #expect(file.processingFormat.channelCount == 4 && file.length == 8000)
  }

  @Test func theRingKeepsEverySampleInOrder() throws {
    let format = try #require(HALMicrophone.format(rate: 16000, channels: 2))
    var heard = [[Float]](repeating: [], count: 2)
    let ring = AudioRing(format, frames: 1000) { buffer in
      for channel in 0..<2 {
        heard[channel] += UnsafeBufferPointer(
          start: buffer.floatChannelData![channel], count: Int(buffer.frameLength))
      }
    }
    let slice = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 300))
    var next: Float = 0
    for _ in 0..<20 {
      for frame in 0..<300 {
        slice.floatChannelData![0][frame] = next
        slice.floatChannelData![1][frame] = -next
        next += 1
      }
      ring.write(slice.floatChannelData!, 300)
      ring.flush()
    }
    #expect(heard[0] == (0..<6000).map { Float($0) })
    #expect(heard[1] == (0..<6000).map { -Float($0) })
  }
}

/// A recorder whose microphones are made up.
@MainActor private final class Bench {
  let recorder = Recorder(), devices = Devices()
  let folder: URL, take: URL
  private(set) var failures = 0
  init(chosen: String? = nil, connected: [String: AudioDeviceID] = [:]) throws {
    folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("OpenCapture-mic-" + UUID().uuidString)
    try Files.dir(folder)
    take = folder.appendingPathComponent("take.wav")
    recorder.find = { connected[$0] }
    let devices = devices
    recorder.macMicrophone = { devices.askMac() }
    recorder.openMicrophone = { device, _, changed in try devices.open(device, changed) }
    recorder.choose(chosen)
    recorder.onFailure = { [weak self] _ in self?.failures += 1 }
  }
  func start() async throws {
    var result: Error??
    recorder.start(take) { result = $0 }
    for _ in 0..<300 where result == nil { try await Task.sleep(nanoseconds: 10_000_000) }
    let error = try #require(result)
    #expect(error == nil)
  }
  func opened(_ count: Int) async throws {
    for _ in 0..<300 where devices.opened.count < count || recorder.opening {
      try await Task.sleep(nanoseconds: 10_000_000)
    }
    try await Task.sleep(nanoseconds: 50_000_000)
  }
  func clear() {
    recorder.stop()
    try? Files.fm.removeItem(at: folder)
  }
}

private final class Devices: @unchecked Sendable {
  private let lock = NSLock()
  private var made = [FakeMicrophone](), asked = 0, log = [AudioDeviceID](), macDevice: AudioDeviceID = 1
  var broken: Set<AudioDeviceID> = [], rates: [AudioDeviceID: Double] = [:], channels: UInt32 = 1
  var mac: AudioDeviceID {
    get { lock.withLock { macDevice } }
    set { lock.withLock { macDevice = newValue } }
  }
  var opened: [AudioDeviceID] { lock.withLock { log } }
  var all: [FakeMicrophone] { lock.withLock { made } }
  var latest: FakeMicrophone { all.last! }
  var askedForMac: Int { lock.withLock { asked } }
  func askMac() -> AudioDeviceID? {
    lock.withLock {
      asked += 1
      return macDevice
    }
  }
  func open(_ device: AudioDeviceID, _ changed: @escaping @Sendable () -> Void) throws -> any Microphone {
    try lock.withLock {
      log.append(device)
      if broken.contains(device) { throw Issue("It does not open.") }
      let format = HALMicrophone.format(rate: rates[device] ?? 16000, channels: channels)!
      let microphone = FakeMicrophone("Microphone \(device)", format, changed)
      made.append(microphone)
      return microphone
    }
  }
  /// `held` leaves it where the real-time thread would have put it.
  func hear(seconds: Double, held: Bool = false) throws {
    let microphone = latest, format = microphone.format
    let frames = AVAudioFrameCount(format.sampleRate * seconds)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
    buffer.frameLength = frames
    for channel in 0..<Int(format.channelCount) {
      for frame in 0..<Int(frames) { buffer.floatChannelData![channel][frame] = 0.2 }
    }
    microphone.arrive(buffer)
    if !held { microphone.flush() }
  }
}

private final class FakeMicrophone: Microphone, @unchecked Sendable {
  let name: String?, format: AVAudioFormat, changed: @Sendable () -> Void
  private let lock = NSRecursiveLock()
  private var waiting = [AVAudioPCMBuffer](), heard: ((AVAudioPCMBuffer) -> Void)?
  var running = true
  private(set) var stopped = false
  init(_ name: String, _ format: AVAudioFormat, _ changed: @escaping @Sendable () -> Void) {
    self.name = name
    self.format = format
    self.changed = changed
  }
  var isRunning: Bool { running }
  func start(_ heard: @escaping (AVAudioPCMBuffer) -> Void) throws { lock.withLock { self.heard = heard } }
  func arrive(_ buffer: AVAudioPCMBuffer) { lock.withLock { waiting.append(buffer) } }
  func flush() {
    lock.withLock {
      let buffers = waiting
      waiting = []
      for buffer in buffers { heard?(buffer) }
    }
  }
  func stop() {
    flush()
    stopped = true
  }
}
