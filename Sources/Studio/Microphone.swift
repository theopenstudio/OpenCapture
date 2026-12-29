import AVFoundation
import AudioToolbox
import CoreAudio
import Synchronization

/// One open input device. Making it prepares it, and no audio flows until it is started.
/// Safe from any thread, so that it can be closed away from the one that opens the next.
protocol Microphone: AnyObject {
  var name: String? { get }
  /// What it delivers. Set once it is open.
  var format: AVAudioFormat { get }
  /// False once the device is gone, has stopped, or has another format.
  var isRunning: Bool { get }
  /// Prepared, not started, and the device is still as it was.
  var isReady: Bool { get }
  /// `heard` is never called from the real-time thread, and one call at a time.
  func start(_ heard: @escaping (AVAudioPCMBuffer) -> Void) throws
  /// Hands on what has arrived and has not been heard yet. Safe from any thread, and it asks
  /// Core Audio nothing, so it does not wait for a device that is stuck.
  func flush()
  /// Nothing arrives after this returns.
  func stop()
}

/// An input-only Core Audio unit on exactly one device.
///
/// `AVAudioEngine.inputNode` is not used here: it first builds a unit on the Mac's own input and
/// output, and with a Bluetooth headset there that takes seconds, whatever microphone is wanted.
final class HALMicrophone: Microphone {
  let name: String?
  private(set) var format: AVAudioFormat
  private let device: AudioDeviceID
  private var unit: AudioUnit?
  private var ring: AudioRing?
  private let ringLock = NSLock()
  private let lock = NSLock()  // The unit. Never taken on the real-time or the main thread.
  /// Where Core Audio puts each slice. Allocated once, for the real-time thread.
  private var scratch: AVAudioPCMBuffer?
  /// What the device said when the unit was prepared or started.
  private var rate = 0.0, channels: UInt32 = 0
  private var listeners: [(AudioObjectID, AudioObjectPropertyAddress)] = []
  private var token: UInt = 0
  private let stopped = Atomic<Bool>(false)
  private static let largestSlice: UInt32 = 8192

  /// The microphone the Mac uses. Nil when there is none.
  static func macInput() -> AudioDeviceID? {
    var device = AudioDeviceID(kAudioObjectUnknown)
    let found = read(
      AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, into: &device)
    return found && device != kAudioObjectUnknown ? device : nil
  }

  /// `followsMac` also reports when the Mac changes to another microphone.
  /// `changed` runs on a Core Audio thread and must not wait for anything.
  init(_ device: AudioDeviceID, followsMac: Bool, changed: @escaping @Sendable () -> Void) throws {
    self.device = device
    var name: Unmanaged<CFString>?
    name = Self.read(device, kAudioObjectPropertyName, into: &name) ? name : nil
    self.name = name?.takeRetainedValue() as String?

    var description = AudioComponentDescription(
      componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
      componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
    guard let component = AudioComponentFindNext(nil, &description) else {
      throw Issue("This Mac has no audio input unit.")
    }
    var made: AudioUnit?
    try Self.check(AudioComponentInstanceNew(component, &made))
    guard let unit = made else { throw Issue("The audio input could not be opened.") }
    self.unit = unit
    format = AVAudioFormat()
    do {
      // Input on, output off, before the device is set: the Mac's speakers are never opened.
      try Self.set(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, UInt32(1))
      try Self.set(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, UInt32(0))
      try Self.set(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, device)
      try Self.set(
        unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, Self.largestSlice)
      try Self.set(
        unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
        AURenderCallbackStruct(
          inputProc: Self.input, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque()))
      try configure(unit)
      // Initialized and not started: no audio flows, and a press only has to start it.
      try Self.check(AudioUnitInitialize(unit))
      (rate, channels) = deviceFormat()
      watch(followsMac, changed)
    } catch {
      stop()
      throw error
    }
  }
  deinit { stop() }

  /// Takes the format the device has now.
  private func configure(_ unit: AudioUnit) throws {
    var hardware = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    try Self.check(
      AudioUnitGetProperty(
        unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, &hardware, &size))
    guard hardware.mSampleRate > 0, hardware.mChannelsPerFrame > 0,
      let format = Self.format(rate: hardware.mSampleRate, channels: hardware.mChannelsPerFrame),
      let scratch = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: Self.largestSlice)
    else { throw Issue("The audio input has no available channels.") }
    self.format = format
    self.scratch = scratch
    try Self.set(
      unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1,
      format.streamDescription.pointee)
  }
  /// Float32, one buffer for each channel. More than two need a layout.
  static func format(rate: Double, channels: UInt32) -> AVAudioFormat? {
    if channels <= 2 { return AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels) }
    guard let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels)
    else { return nil }
    return AVAudioFormat(standardFormatWithSampleRate: rate, channelLayout: layout)
  }

  func start(_ heard: @escaping (AVAudioPCMBuffer) -> Void) throws {
    try lock.withLock {
      guard let unit else { throw CancellationError() }
      // Starting can itself put a Bluetooth microphone in another mode.
      for attempt in 1...3 {
        let ring = AudioRing(format, heard: heard)
        ringLock.withLock { self.ring = ring }
        try Self.check(AudioOutputUnitStart(unit))
        (rate, channels) = deviceFormat()
        if attempt == 3 || rate == 0 || rate == format.sampleRate { return }
        AudioOutputUnitStop(unit)
        AudioUnitUninitialize(unit)
        ring.flush()
        try configure(unit)
        try Self.check(AudioUnitInitialize(unit))
      }
    }
  }
  private static let input: AURenderCallback = { refCon, flags, time, bus, frames, _ in
    let microphone = Unmanaged<HALMicrophone>.fromOpaque(refCon).takeUnretainedValue()
    return microphone.render(flags, time, bus, frames)
  }
  /// On the real-time thread: no locks, no allocation, no files.
  private func render(
    _ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
    _ time: UnsafePointer<AudioTimeStamp>, _ bus: UInt32, _ frames: UInt32
  ) -> OSStatus {
    // `ring` and `scratch` only change while the unit is stopped.
    guard let unit, let scratch, let ring, frames <= scratch.frameCapacity else { return noErr }
    scratch.frameLength = frames
    let status = AudioUnitRender(unit, flags, time, bus, frames, scratch.mutableAudioBufferList)
    if status == noErr, let samples = scratch.floatChannelData { ring.write(samples, Int(frames)) }
    return status
  }
  func flush() { ringLock.withLock { ring }?.flush() }

  var isRunning: Bool {
    lock.withLock {
      guard let unit else { return false }
      var running: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
      AudioUnitGetProperty(
        unit, kAudioOutputUnitProperty_IsRunning, kAudioUnitScope_Global, 0, &running, &size)
      return running != 0 && unchanged
    }
  }
  var isReady: Bool { lock.withLock { unit != nil && unchanged } }
  private var unchanged: Bool {
    var alive: UInt32 = 0
    guard !stopped.load(ordering: .acquiring),
      Self.read(device, kAudioDevicePropertyDeviceIsAlive, into: &alive), alive != 0
    else { return false }
    return deviceFormat() == (rate, channels)
  }
  private func deviceFormat() -> (Double, UInt32) {
    var rate = 0.0
    if !Self.read(device, kAudioDevicePropertyNominalSampleRate, into: &rate) { rate = 0 }
    var address = Self.address(kAudioDevicePropertyStreamConfiguration, kAudioDevicePropertyScopeInput)
    var size: UInt32 = 0, channels: UInt32 = 0
    if AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 {
      let data = UnsafeMutableRawPointer.allocate(
        byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
      defer { data.deallocate() }
      if AudioObjectGetPropertyData(device, &address, 0, nil, &size, data) == noErr {
        let list = data.assumingMemoryBound(to: AudioBufferList.self)
        channels = UnsafeMutableAudioBufferListPointer(list).reduce(0) { $0 + $1.mNumberChannels }
      }
    }
    return (rate, channels)
  }

  // Core Audio gets a number, never a pointer, so a late notification finds nothing freed.
  private static let watchers = Mutex<
    (next: UInt, all: [UInt: @Sendable (AudioObjectPropertySelector) -> Void])
  >((1, [:]))
  private static let notified: AudioObjectPropertyListenerProc = { _, count, addresses, data in
    let token = UInt(bitPattern: data)
    guard let notify = watchers.withLock({ $0.all[token] }) else { return noErr }
    for index in 0..<Int(count) { notify(addresses[index].mSelector) }
    return noErr
  }
  private func watch(_ followsMac: Bool, _ changed: @escaping @Sendable () -> Void) {
    let notify: @Sendable (AudioObjectPropertySelector) -> Void = { [weak self] selector in
      if selector == kAudioDevicePropertyIOStoppedAbnormally {
        self?.stopped.store(true, ordering: .releasing)
      }
      changed()
    }
    token = Self.watchers.withLock { watchers in
      let token = watchers.next
      watchers.next += 1
      watchers.all[token] = notify
      return token
    }
    var wanted = [
      (device, Self.address(kAudioDevicePropertyDeviceIsAlive)),
      (device, Self.address(kAudioDevicePropertyIOStoppedAbnormally)),
      (device, Self.address(kAudioDevicePropertyNominalSampleRate)),
      (device, Self.address(kAudioDevicePropertyStreamConfiguration, kAudioDevicePropertyScopeInput)),
      (device, Self.address(kAudioDevicePropertyStreamFormat, kAudioDevicePropertyScopeInput)),
    ]
    if followsMac {
      wanted.append(
        (AudioObjectID(kAudioObjectSystemObject), Self.address(kAudioHardwarePropertyDefaultInputDevice)))
    }
    for (object, address) in wanted {
      var address = address
      if AudioObjectAddPropertyListener(
        object, &address, Self.notified, UnsafeMutableRawPointer(bitPattern: token)) == noErr
      {
        listeners.append((object, address))
      }
    }
  }

  func stop() {
    lock.withLock { close() }
    flush()
  }
  private func close() {
    for (object, address) in listeners {
      var address = address
      AudioObjectRemovePropertyListener(
        object, &address, Self.notified, UnsafeMutableRawPointer(bitPattern: token))
    }
    listeners = []
    Self.watchers.withLock { $0.all[token] = nil }
    if let unit {
      // Returns when the callback is not running and will not run again.
      AudioOutputUnitStop(unit)
      AudioUnitUninitialize(unit)
      AudioComponentInstanceDispose(unit)
    }
    unit = nil
  }

  private static func check(_ status: OSStatus) throws {
    guard status == noErr else {
      throw NSError(
        domain: NSOSStatusErrorDomain, code: Int(status),
        userInfo: [NSLocalizedDescriptionKey: "The microphone could not be opened (\(status))."])
    }
  }
  private static func set<T>(
    _ unit: AudioUnit, _ property: AudioUnitPropertyID, _ scope: AudioUnitScope,
    _ element: AudioUnitElement, _ value: T
  ) throws {
    try withUnsafePointer(to: value) {
      try check(
        AudioUnitSetProperty(unit, property, scope, element, $0, UInt32(MemoryLayout<T>.size)))
    }
  }
  private static func address(
    _ selector: AudioObjectPropertySelector,
    _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
      mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
  }
  private static func read<T>(
    _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, into value: inout T
  ) -> Bool {
    var address = address(selector), size = UInt32(MemoryLayout<T>.size)
    return withUnsafeMutablePointer(to: &value) {
      AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
    } == noErr
  }
}

/// Audio on its way from the real-time thread to the file, which is written on a queue of its own.
/// One thread writes, and nothing is allocated after it is made.
final class AudioRing: @unchecked Sendable {
  private let channels: Int, capacity: Int
  private let samples: UnsafeMutableBufferPointer<UnsafeMutablePointer<Float>>
  private let written = Atomic<Int>(0), taken = Atomic<Int>(0)
  private let queue = DispatchQueue(label: "opencapture.audio", qos: .userInitiated)
  private let wake: DispatchSourceUserDataAdd
  private let chunk: AVAudioPCMBuffer
  private let heard: (AVAudioPCMBuffer) -> Void

  /// Four seconds unless said, far longer than a disk keeps anyone waiting.
  init(_ format: AVAudioFormat, frames: Int? = nil, heard: @escaping (AVAudioPCMBuffer) -> Void) {
    channels = Int(format.channelCount)
    let capacity = frames ?? Int(format.sampleRate * 4)
    self.capacity = capacity
    samples = .allocate(capacity: channels)
    for channel in 0..<channels { samples[channel] = .allocate(capacity: capacity) }
    chunk = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
    self.heard = heard
    wake = DispatchSource.makeUserDataAddSource(queue: queue)
    wake.setEventHandler { [weak self] in self?.drain() }
    wake.activate()
  }
  deinit {
    wake.cancel()
    for channel in 0..<channels { samples[channel].deallocate() }
    samples.deallocate()
  }
  /// What does not fit is dropped: the real-time thread never waits.
  func write(_ source: UnsafePointer<UnsafeMutablePointer<Float>>, _ frames: Int) {
    let start = written.load(ordering: .relaxed)
    let count = min(frames, capacity - (start - taken.load(ordering: .acquiring)))
    guard count > 0 else { return }
    let at = start % capacity, first = min(count, capacity - at)
    for channel in 0..<channels {
      (samples[channel] + at).update(from: source[channel], count: first)
      samples[channel].update(from: source[channel] + first, count: count - first)
    }
    written.store(start + count, ordering: .releasing)
    wake.add(data: 1)
  }
  func flush() { queue.sync { drain() } }
  private func drain() {
    guard let output = chunk.floatChannelData else { return }
    while true {
      let start = taken.load(ordering: .relaxed)
      let count = min(written.load(ordering: .acquiring) - start, Int(chunk.frameCapacity))
      guard count > 0 else { return }
      let at = start % capacity, first = min(count, capacity - at)
      for channel in 0..<channels {
        output[channel].update(from: samples[channel] + at, count: first)
        (output[channel] + first).update(from: samples[channel], count: count - first)
      }
      taken.store(start + count, ordering: .releasing)
      chunk.frameLength = AVAudioFrameCount(count)
      heard(chunk)
    }
  }
}
