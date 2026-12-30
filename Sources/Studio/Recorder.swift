import AVFoundation
import Accelerate
import CoreAudio
import Foundation

/// The microphone could not be opened in time.
struct MicrophoneStuck: LocalizedError {
  /// It started, but no audio came.
  var silent = false
  var errorDescription: String? { "The microphone is not responding. Try again." }
}

/// Both hardware input and the muted acceptance-test player use the same file
/// writer, meter, pause gate, and stop path.
///
/// Call it from the main thread. Core Audio can block for a long time while a
/// device changes, so inputs are opened on a queue of their own, closed away from
/// it, and the main thread never waits for them.
final class Recorder {
  /// One open input.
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
  /// What the newest attempt still waits for: its input to have started, and its first audio.
  private var waiting:
    (id: Int, deadline: Double, started: Capture?, heard: Bool, then: (Result<Capture, Error>) -> Void)?
  private let preparing = DispatchQueue(label: "opencapture.microphone.ready", qos: .userInitiated)
  private var standsBy = false
  private var pressed = 0.0
  private var waitingPath: URL?  // The file of a take that has no audio yet.
  /// How long the input of the last take took to start, from the press. Its audio comes after.
  private(set) var startSeconds: Double?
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
  private var arrived = 0  // The attempt whose first audio has come.
  /// Prepared between takes, so that a press only has to start it.
  private var spare: (input: any Microphone, device: AudioDeviceID, followsMac: Bool)?
  private var rested = 0  // Counts the times a spare was given up, so that a late one is not kept.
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

  /// Seconds of the newest sound that `roll` puts at the start of the next file.
  var keepsTail = 0.0
  private var tail = [AVAudioPCMBuffer]()
  private var energy: Float = 0, gathered = 0
  /// The sound of the current file, kept beside it only while `keepsTail` is set, so that it can be
  /// read while it is being written. `dropped` frames of its start are no longer held.
  private var sound = [AVAudioPCMBuffer](), dropped = 0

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
  /// Returns at once. `opened` runs on the main thread when the first audio arrives, or with
  /// the reason it never will. It does not run if the take is stopped first.
  func start(_ path: URL, opened: @escaping (Error?) -> Void) {
    end()
    pressed = ProcessInfo.processInfo.systemUptime
    startSeconds = nil
    recording = true
    microphone = nil
    lock.withLock {
      frames = 0
      sampleRate = 16000
      paused = false
      level = 0
      loudest = 0
      tail = []
      (sound, dropped) = ([], 0)
      energy = 0
      gathered = 0
      heardUntil = 0
      failureSent = false
    }
    waitingPath = path
    open(path, orMac: true) { [weak self] result in
      guard let self else { return }
      self.waitingPath = nil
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
  /// `orMac` uses the Mac's microphone when the chosen one does not open. `limit` is for an
  /// attempt that takes over from one whose input changed before any audio came.
  private func open(
    _ path: URL?, orMac: Bool, limit: Double? = nil, then: @escaping (Result<Capture, Error>) -> Void
  ) {
    attempt += 1
    let id = attempt, fixture = fixtureInput, before = beforeOpening
    let chosen = chosen, find = find
    let now = ProcessInfo.processInfo.systemUptime
    let limit = limit ?? openLimit, deadline = now + limit
    // An earlier attempt never came back, so this one must not queue behind it.
    if let waitingSince, now - waitingSince > 1 { queue = Self.newQueue() }
    waitingSince = now
    opening = true
    waiting = (id, deadline, nil, false, then)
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
      let started = ProcessInfo.processInfo.systemUptime
      DispatchQueue.main.async {
        if self?.attempt == id { self?.waitingSince = nil }
        // Stopped, replaced or given up on in the meantime.
        guard let self, self.attempt == id, self.opening else {
          if case .success(let next) = result { Self.close(next, on: queue) }
          return
        }
        switch result {
        case .success(let next):
          if self.startSeconds == nil { self.startSeconds = started - self.pressed }
          self.waiting?.started = next
          self.finishOpening()
          // Its format may have changed already, and then no audio will come.
          self.restartIfChanged(path, orMac: orMac)
        case .failure(let error):
          self.waiting = nil
          self.opening = false
          then(.failure(error))
        }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + limit) { [weak self] in
      guard let self, self.attempt == id, self.opening else { return }
      let started = self.abandonOpening()
      self.lock.withLock { self.current = 0 }
      then(.failure(MicrophoneStuck(silent: started)))
    }
  }
  /// The input counts as open when it has started and audio has come from it.
  private func finishOpening() {
    guard let waiting, waiting.heard, let next = waiting.started else { return }
    self.waiting = nil
    opening = false
    waiting.then(.success(next))
  }
  private func audioArrived(_ id: Int) {
    guard opening, waiting?.id == id else { return }
    waiting?.heard = true
    finishOpening()
  }
  /// Gives up on the attempt in progress. True when its input had started.
  @discardableResult private func abandonOpening() -> Bool {
    let started = waiting?.started
    waiting = nil
    opening = false
    if let started { Self.close(started, on: queue) }
    return started != nil
  }
  /// A Bluetooth microphone can change its format between starting and its first audio.
  /// The limit of the first try holds, however often this happens.
  private func restartIfChanged(_ path: URL?, orMac: Bool) {
    guard opening, let waiting, let started = waiting.started else { return }
    let mac = macMicrophone
    queue.async { [weak self] in
      let right = Self.still(started, mac)
      DispatchQueue.main.async {
        guard let self, !right, self.waiting?.id == waiting.id, self.waiting?.started === started
        else { return }
        let left = waiting.deadline - ProcessInfo.processInfo.systemUptime
        guard left > 0.1 else { return }
        self.abandonOpening()
        self.open(path, orMac: orMac, limit: left, then: waiting.then)
      }
    }
  }
  private static func still(_ capture: Capture, _ mac: () -> AudioDeviceID?) -> Bool {
    capture.engine?.isRunning
      ?? (capture.input?.isRunning == true && (!capture.followsMac || capture.device == mac()))
  }
  /// Never on the queue that opens: a driver that is slow to close must not delay the next take.
  private static func close(_ capture: Capture, on queue: DispatchQueue, then: (() -> Void)? = nil) {
    // The test player keeps to one thread.
    (capture.engine == nil ? DispatchQueue.global(qos: .userInitiated) : queue).async {
      capture.close()
      if let then { DispatchQueue.main.async(execute: then) }
    }
  }

  /// Between takes, keeps the current microphone prepared and not started.
  func standBy(_ on: Bool) {
    guard on != standsBy else { return }
    standsBy = on
    if on { prepare() } else { rest() }
  }
  /// Prepares again when the device, its format or the choice is another. Never during a take.
  func prepare() {
    guard standsBy, !recording, fixtureInput == nil else { return }
    let chosen = chosen, find = find, mac = macMicrophone, make = openMicrophone
    let rested = lock.withLock { self.rested }
    let changed = changed
    preparing.async { [weak self] in
      guard let self else { return }
      let asked = chosen.flatMap(find), device = asked ?? mac()
      let old = self.lock.withLock { self.spare }
      if let old, old.device == device, old.followsMac == (asked == nil), old.input.isReady { return }
      let dropped = self.lock.withLock { () -> (any Microphone)? in
        guard let old, self.spare?.input === old.input else { return nil }
        self.spare = nil
        return old.input
      }
      dropped?.stop()
      guard let device, let input = try? make(device, asked == nil, changed) else { return }
      let kept = self.lock.withLock {
        guard self.rested == rested, self.spare == nil else { return false }
        self.spare = (input, device, asked == nil)
        return true
      }
      if !kept { input.stop() }
    }
  }
  /// Lets go of the prepared microphone, as before sleep.
  func rest() {
    let old = lock.withLock {
      rested += 1
      defer { spare = nil }
      return spare?.input
    }
    if let old { DispatchQueue.global(qos: .utility).async { old.stop() } }
  }
  /// The prepared one, if it is the one wanted and still good.
  private func takeSpare(_ device: AudioDeviceID, followsMac: Bool) -> (any Microphone)? {
    let old = lock.withLock {
      defer { spare = nil }
      return spare
    }
    guard let old else { return nil }
    if old.device == device, old.followsMac == followsMac, old.input.isReady { return old.input }
    DispatchQueue.global(qos: .utility).async { old.input.stop() }
    return nil
  }
  /// The thread that reports a change must not wait for the main thread.
  private var changed: @Sendable () -> Void {
    { [weak self] in DispatchQueue.main.async { self?.reconnectIfStopped() } }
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
    func start(_ input: any Microphone) throws {
      next.input = input
      next.device = wanted
      next.followsMac = device == nil
      next.name = input.name
      try create(path, input.format, id)
      lock.withLock { if current == id { flowing = input } }
      try input.start { [weak self] buffer in self?.receive(buffer, id) }
    }
    if let ready = takeSpare(wanted, followsMac: device == nil) {
      do { return try start(ready) } catch { ready.stop() }  // It went stale. Open it afresh.
    }
    try start(openMicrophone(wanted, device == nil, changed))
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
    guard recording else { return prepare() }
    if opening { return restartIfChanged(waitingPath, orMac: true) }
    guard let capture else { return }
    let chosen = chosen, find = find, mac = macMicrophone
    queue.async { [weak self] in
      let right = Self.still(capture, mac) && capture.asked == chosen.flatMap(find)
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
        // One that starts and stays silent gets one more turn, with the Mac's if need be.
        let stuck = error as? MicrophoneStuck
        let next = stuck?.silent == true ? max(attempt + 1, 6) : attempt + 1
        guard attempt < (stuck == nil ? 15 : 6), stuck?.silent != false else {
          self.recording = false
          self.onFailure("The microphone stopped responding. Choose a microphone and start again.")
          return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
          self?.reconnect(attempt: next, take: take)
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
    var failure: String?, first = false
    lock.withLock {
      if id == current, arrived != id, buffer.frameLength > 0 {
        arrived = id
        first = true
      }
      guard id == current, !paused, let writer, !failureSent else { return }
      do {
        let output = try matched(buffer, to: writer.processingFormat)
        if output.frameLength > 0 { try writer.write(from: output) }
        frames += AVAudioFramePosition(output.frameLength)
        if keepsTail > 0, output.frameLength > 0, let copy = output.copy() as? AVAudioPCMBuffer {
          tail.append(copy)
          sound.append(copy)
          var held = tail.reduce(0) { $0 + Int($1.frameLength) }
          while held - Int(tail[0].frameLength) >= Int(keepsTail * sampleRate) {
            held -= Int(tail.removeFirst().frameLength)
          }
        }
        if let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
          var rms: Float = 0
          vDSP_rmsqv(samples, 1, &rms, vDSP_Length(buffer.frameLength))
          loudest = max(loudest, rms)
          if rms > Self.quietRMS { heardUntil = frames }
          if keepsTail > 0 {
            energy += rms * rms
            gathered += 1
          }
          level = max(0, min(1, (20 * log10(Double(max(rms, 0.00001))) + 55) / 55))
        }
      } catch {
        failure = error.localizedDescription
        failureSent = true
      }
    }
    if first { DispatchQueue.main.async { [weak self] in self?.audioArrived(id) } }
    if let failure { DispatchQueue.main.async { [weak self] in self?.onFailure(failure) } }
  }
  /// How loud the sound since the last call was, in dBFS. Nil when none has come in.
  func takeLevel() -> Double? {
    lock.withLock {
      guard gathered > 0 else { return nil }
      let rms = (energy / Float(gathered)).squareRoot()
      (energy, gathered) = (0, 0)
      return 20 * log10(Double(max(rms, 0.00001)))
    }
  }
  /// Goes on in a new file without stopping the microphone. The new one begins with the end of the
  /// old one, so that a word that has just begun is whole.
  func roll(to path: URL) throws {
    flush()
    try lock.withLock {
      guard let old = writer else { throw Issue("Nothing is being recorded.") }
      let next = try AVAudioFile(
        forWriting: path, settings: old.fileFormat.settings,
        commonFormat: old.processingFormat.commonFormat,
        interleaved: old.processingFormat.isInterleaved)
      for buffer in tail { try next.write(from: buffer) }
      writer = next
      (sound, dropped) = (tail, 0)
    }
  }
  /// The sound of the current file from `seconds` into it, in one piece. What came before is let
  /// go. Nil when there is none.
  func heard(from seconds: Double) -> AVAudioPCMBuffer? {
    let held: ([AVAudioPCMBuffer], Int) = lock.withLock {
      var skip = max(0, Int(seconds * sampleRate) - dropped)
      while let first = sound.first, skip >= Int(first.frameLength) {
        skip -= Int(first.frameLength)
        dropped += Int(first.frameLength)
        sound.removeFirst()
      }
      return (sound, skip)
    }
    // Joined outside the lock, so the audio thread never waits. The pieces are never changed.
    let pieces = held.0
    var skip = held.1
    guard let format = pieces.first?.format else { return nil }
    let total = pieces.reduce(0) { $0 + Int($1.frameLength) } - skip
    guard total > 0,
      let whole = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total))
    else { return nil }
    whole.frameLength = AVAudioFrameCount(total)
    let width = Int(format.streamDescription.pointee.mBytesPerFrame)
    let target = UnsafeMutableAudioBufferListPointer(whole.mutableAudioBufferList)
    var at = 0
    for piece in pieces {
      let source = UnsafeMutableAudioBufferListPointer(piece.mutableAudioBufferList)
      let count = Int(piece.frameLength) - skip
      for (to, from) in zip(target, source) {
        guard let to = to.mData, let from = from.mData else { return nil }
        memcpy(to + at * width, from + skip * width, count * width)
      }
      at += count
      skip = 0
    }
    return whole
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
    end(then: { [weak self] in self?.prepare() })
  }
  /// `then` runs when the input has been closed.
  private func end(then: (() -> Void)? = nil) {
    take += 1  // Abandons any reconnect still waiting to run.
    recording = false
    flush()
    waitingPath = nil
    abandonOpening()
    disconnect(then: then)
    lock.withLock {
      flowing = nil
      current = 0
      writer = nil
      converter = nil
      (sound, dropped) = ([], 0)
      paused = true
    }
  }
  private func disconnect(then: (() -> Void)? = nil) {
    guard let old = capture else {
      then?()
      return
    }
    capture = nil
    flush()
    Self.close(old, on: queue, then: then)
  }
}
