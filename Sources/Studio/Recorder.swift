import AVFoundation
import Accelerate
import CoreAudio
import Foundation

/// The microphone could not be opened in time.
struct MicrophoneStuck: LocalizedError {
  var errorDescription: String? { "The microphone is not responding. Try again." }
}

/// Both hardware input and the muted acceptance-test player use the same file
/// writer, meter, pause gate, and stop path.
///
/// Call it from the main thread. Core Audio can block for a long time while a
/// device changes, so graphs are opened and closed on a queue of their own and
/// the main thread never waits for them.
final class Recorder {
  /// One open input. Only `queue` opens, inspects and closes it.
  final class Capture {
    /// A real microphone, or the player that stands in for one in tests.
    fileprivate var input: (any Microphone)?, engine: AVAudioEngine?
    fileprivate var node: AVAudioNode?, observer: NSObjectProtocol?, name: String?
    /// The chosen microphone at the time, or nil for the one the Mac uses.
    fileprivate var asked: AudioDeviceID?
    /// The one that was opened, and whether that was because the Mac uses it.
    fileprivate var device: AudioDeviceID?, followsMac = false
    fileprivate func close() {
      if let observer { NotificationCenter.default.removeObserver(observer) }
      observer = nil
      engine?.stop()
      node?.removeTap(onBus: 0)
      node = nil
      input?.stop()
    }
  }
  private let lock = NSLock()
  private var queue = Recorder.newQueue()
  private var capture: Capture?
  private var recording = false, take = 0
  /// The newest attempt to open a graph, and when the queue got it.
  private var attempt = 0, waitingSince: Double?
  private(set) var opening = false
  private(set) var microphone: String?
  /// The chosen microphone. Nil, or one that is not connected, leaves it to the Mac.
  private(set) var chosen: String?
  /// Whether a chosen microphone is connected, and its number.
  var find: (String) -> AudioDeviceID? = InputDevices.audioDevice
  /// Opens one microphone, and the one the Mac uses. Tests stand in for both.
  var openMicrophone: (AudioDeviceID, Bool, @escaping @Sendable () -> Void) throws -> any Microphone = {
    try HALMicrophone($0, followsMac: $1, changed: $2)
  }
  var macMicrophone: () -> AudioDeviceID? = HALMicrophone.macInput
  // Guarded by `lock`.
  private var flowing: (any Microphone)?  // The one whose audio is wanted.
  private var current = 0  // The attempt whose audio is wanted. Late ones are ignored.
  private var converter: AVAudioConverter?
  private var writer: AVAudioFile?
  private var paused = false
  private var sampleRate = 16000.0
  private var frames: AVAudioFramePosition = 0
  private var level = 0.0, loudest: Float = 0
  /// Where the take was when sound last came in. Zero until the first sound.
  private var heardUntil: AVAudioFramePosition = 0
  private var failureSent = false

  var fixtureInput: URL?
  /// Bluetooth needs a moment to switch modes. Anything longer is stuck.
  var openLimit = 4.0
  /// Stands in for a driver that does not return, in tests.
  var beforeOpening: () -> Void = {}
  var onFailure: (String) -> Void = { _ in }
  /// The fixture player of a test.
  var engine: AVAudioEngine? { capture?.engine }
  var elapsed: Double { lock.withLock { Double(frames) / sampleRate } }
  var power: Double { lock.withLock { level } }
  /// The loudest moment of the take in dBFS, to tell a silent microphone from unclear speech.
  var peak: Double { lock.withLock { 20 * log10(Double(max(loudest, 0.00001))) } }

  /// A dead or muted microphone gives about -97 dBFS or less. Speech and most rooms are far above this.
  static let quietBelow = -80.0
  /// How long nothing may be heard: at the start of a take, and after there was sound. The second
  /// is longer, because some microphones go silent by themselves while you pause to think.
  static let quietStart = 4.0, quietLater = 15.0
  private static let quietRMS = Float(pow(10, quietBelow / 20))
  /// Nothing has come from the microphone for so long that it is probably the wrong one, or muted.
  var hearsNothing: Bool {
    lock.withLock {
      Double(frames - heardUntil) / sampleRate >= (heardUntil == 0 ? Self.quietStart : Self.quietLater)
    }
  }

  private static func newQueue() -> DispatchQueue {
    DispatchQueue(label: "opencapture.microphone", qos: .userInitiated)
  }
  /// Returns at once. `opened` runs on the main thread when audio arrives, or with
  /// the reason it never will. It does not run if the take is stopped first.
  func start(_ path: URL, opened: @escaping (Error?) -> Void) {
    stop()
    recording = true
    microphone = nil
    lock.withLock {
      frames = 0
      sampleRate = 16000
      paused = false
      level = 0
      loudest = 0
      heardUntil = 0
      failureSent = false
    }
    open(path, orMac: true) { [weak self] result in
      guard let self else { return }
      switch result {
      case .success(let next):
        self.use(next)
        opened(nil)
      case .failure(let error):
        self.stop()
        opened(error)
      }
    }
  }
  /// A take that is running goes on with the new microphone.
  func choose(_ id: String?) {
    chosen = id
    reconnectIfStopped()
  }
  private func use(_ next: Capture) {
    capture = next
    microphone = next.name ?? microphone
    reconnectIfStopped()  // The device or the choice may have changed while it opened.
  }
  /// `orMac` uses the Mac's microphone when the chosen one does not open.
  private func open(
    _ path: URL?, orMac: Bool, then: @escaping (Result<Capture, Error>) -> Void
  ) {
    attempt += 1
    let id = attempt, fixture = fixtureInput, before = beforeOpening
    let chosen = chosen, find = find
    let now = ProcessInfo.processInfo.systemUptime
    // An earlier attempt never came back, so this one must not queue behind it.
    if let waitingSince, now - waitingSince > 1 { queue = Self.newQueue() }
    waitingSince = now
    opening = true
    lock.withLock { current = id }
    let queue = queue
    queue.async { [weak self] in
      before()
      let result = Result { () throws -> Capture in
        guard let self else { throw CancellationError() }
        let asked = chosen.flatMap(find)
        func graph(_ device: AudioDeviceID?) throws -> Capture {
          let next = Capture()
          next.asked = asked
          do { try self.connect(next, id, path, fixture, device) } catch {
            next.close()
            throw error
          }
          return next
        }
        do { return try graph(asked) } catch {
          guard asked != nil, orMac else { throw error }
          return try graph(nil)
        }
      }
      DispatchQueue.main.async {
        if self?.attempt == id { self?.waitingSince = nil }
        // Stopped, replaced or given up on in the meantime.
        guard let self, self.attempt == id, self.opening else {
          if case .success(let next) = result { queue.async { next.close() } }
          return
        }
        self.opening = false
        then(result)
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + openLimit) { [weak self] in
      guard let self, self.attempt == id, self.opening else { return }
      self.opening = false
      self.lock.withLock { self.current = 0 }
      then(.failure(MicrophoneStuck()))
    }
  }
  /// Opens and starts the current input. The first one of a take also creates its
  /// file, once the format is known and before any audio arrives.
  private func connect(
    _ next: Capture, _ id: Int, _ path: URL?, _ fixture: URL?, _ device: AudioDeviceID?
  ) throws {
    if let fixture {
      try play(next, id, path, fixture)
      return
    }
    // Only the wanted device is opened. The Mac's is not looked at when another was chosen.
    guard let wanted = device ?? macMicrophone() else { throw Issue("No microphone is connected.") }
    let input = try openMicrophone(wanted, device == nil) { [weak self] in
      // The thread that reports this must not wait for the main thread.
      DispatchQueue.main.async { self?.reconnectIfStopped() }
    }
    next.input = input
    next.device = wanted
    next.followsMac = device == nil
    next.name = input.name
    try create(path, input.format, id)
    lock.withLock { if current == id { flowing = input } }
    try input.start { [weak self] buffer in self?.receive(buffer, id) }
  }
  private func play(_ next: Capture, _ id: Int, _ path: URL?, _ fixture: URL) throws {
    let graph = AVAudioEngine()
    next.engine = graph
    let source = try AVAudioFile(forReading: fixture)
    let player = AVAudioPlayerNode()
    graph.attach(player)
    graph.connect(player, to: graph.mainMixerNode, format: source.processingFormat)
    graph.mainMixerNode.outputVolume = 0
    player.scheduleFile(source, at: nil)
    let format = player.outputFormat(forBus: 0)
    try create(path, format, id)
    next.node = player
    player.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      self?.receive(buffer, id)
    }
    // With `queue: .main` the audio thread that posts this waits for the main
    // thread. If the main thread waits for audio at that moment, both hang.
    next.observer = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange, object: graph, queue: nil
    ) { [weak self] _ in
      DispatchQueue.main.async { self?.reconnectIfStopped() }
    }
    graph.prepare()
    try graph.start()
    player.play()
  }
  private func create(_ path: URL?, _ format: AVAudioFormat, _ id: Int) throws {
    guard format.sampleRate > 0, format.channelCount > 0 else {
      throw Issue("The audio input has no available channels.")
    }
    guard let path else { return }
    var settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
      AVNumberOfChannelsKey: format.channelCount, AVLinearPCMBitDepthKey: 16,
      AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
    ]
    if format.channelCount > 2, let layout = format.channelLayout {
      settings[AVChannelLayoutKey] = Data(
        bytes: layout.layout, count: MemoryLayout<AudioChannelLayout>.size)
    }
    try lock.withLock {
      guard current == id else { throw CancellationError() }
      writer = try AVAudioFile(
        forWriting: path, settings: settings, commonFormat: format.commonFormat,
        interleaved: format.isInterleaved)
      sampleRate = format.sampleRate
    }
  }
  /// Bluetooth microphones change mode moments after capture starts, which changes
  /// their format or stops them. Reconnect to the current input and keep writing the same take.
  /// The same when another microphone was chosen, or the chosen one came or went.
  func reconnectIfStopped() {
    guard let capture, recording, !opening else { return }
    let chosen = chosen, find = find, mac = macMicrophone
    queue.async { [weak self] in
      let running =
        capture.engine?.isRunning
        ?? (capture.input?.isRunning == true && (!capture.followsMac || capture.device == mac()))
      let right = running && capture.asked == chosen.flatMap(find)
      DispatchQueue.main.async {
        guard let self, !right, self.capture === capture else { return }
        self.reconnect(attempt: 1, take: self.take)
      }
    }
  }
  private func reconnect(attempt: Int, take: Int) {
    guard take == self.take else { return }
    disconnect()
    // A Bluetooth microphone needs a few tries. After those, any microphone is better than none.
    open(nil, orMac: attempt > 5) { [weak self] result in
      guard let self, take == self.take else { return }
      switch result {
      case .success(let next): self.use(next)
      case .failure(let error):
        guard attempt < 15, !(error is MicrophoneStuck) else {
          self.recording = false
          self.onFailure("The microphone stopped responding. Choose a microphone and start again.")
          return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
          self?.reconnect(attempt: attempt + 1, take: take)
        }
      }
    }
  }
  /// The take keeps the format it started with, so a new input may need converting.
  private func matched(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) throws
    -> AVAudioPCMBuffer
  {
    if buffer.format == format { return buffer }
    if converter?.inputFormat != buffer.format || converter?.outputFormat != format {
      converter = AVAudioConverter(from: buffer.format, to: format)
    }
    let ratio = format.sampleRate / buffer.format.sampleRate
    guard let converter,
      let output = AVAudioPCMBuffer(
        pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64)
    else { throw Issue("The new microphone format is not supported.") }
    var supplied = false
    var failure: NSError?
    converter.convert(to: output, error: &failure) { _, status in
      status.pointee = supplied ? .noDataNow : .haveData
      defer { supplied = true }
      return supplied ? nil : buffer
    }
    if let failure { throw failure }
    return output
  }
  private func receive(_ buffer: AVAudioPCMBuffer, _ id: Int) {
    var failure: String?
    lock.withLock {
      guard id == current, !paused, let writer, !failureSent else { return }
      do {
        let output = try matched(buffer, to: writer.processingFormat)
        if output.frameLength > 0 { try writer.write(from: output) }
        frames += AVAudioFramePosition(output.frameLength)
        if let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
          var rms: Float = 0
          vDSP_rmsqv(samples, 1, &rms, vDSP_Length(buffer.frameLength))
          loudest = max(loudest, rms)
          if rms > Self.quietRMS { heardUntil = frames }
          level = max(0, min(1, (20 * log10(Double(max(rms, 0.00001))) + 55) / 55))
        }
      } catch {
        failure = error.localizedDescription
        failureSent = true
      }
    }
    if let failure { DispatchQueue.main.async { [weak self] in self?.onFailure(failure) } }
  }
  /// Writes what has arrived, before something changes what happens to it.
  private func flush() { lock.withLock { flowing }?.flush() }
  func pause() {
    flush()
    lock.withLock {
      paused = true
      level = 0
    }
  }
  func resume() throws {
    guard recording else { throw Issue("Microphone disconnected.") }
    flush()  // What came in while paused is dropped, not written after all.
    lock.withLock { paused = false }
    reconnectIfStopped()
  }
  func stop() {
    take += 1  // Abandons any reconnect still waiting to run.
    recording = false
    opening = false
    flush()
    disconnect()
    lock.withLock {
      flowing = nil
      current = 0
      writer = nil
      converter = nil
      paused = true
    }
  }
  private func disconnect() {
    guard let old = capture else { return }
    capture = nil
    flush()
    queue.async { old.close() }
  }
}
