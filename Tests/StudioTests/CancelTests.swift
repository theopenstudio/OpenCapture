import AVFoundation
import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

extension DesktopTests {
  /// Uses the two real models and the muted fixture player, like WidgetTests.
  @MainActor struct CancelTests {
    /// A Bluetooth mode change stops the engine and can change the sample rate.
    @Test(.disabled(if: onGitHub, "Measures real time too closely for GitHub's virtual Mac"))
    func recordingContinuesWhenTheAudioRouteChanges() async throws {
      let audio = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Verification/Audio/dictation-2.wav")
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
        "OpenCapture-route-" + UUID().uuidString)
      try Files.dir(folder)
      defer { try? Files.fm.removeItem(at: folder) }
      let other = folder.appendingPathComponent("other.wav")
      let convert = Process()
      convert.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
      convert.arguments = ["-f", "WAVE", "-d", "LEI16@44100", audio.path, other.path]
      try convert.run()
      convert.waitUntilExit()
      let recorder = Recorder(), take = folder.appendingPathComponent("take.wav")
      var failures = 0
      recorder.onFailure = { _ in failures += 1 }
      recorder.fixtureInput = audio
      recorder.start(take) { #expect($0 == nil) }
      func breakRoute() throws {
        let engine = try #require(recorder.engine)
        engine.stop()
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
      }
      try await Task.sleep(nanoseconds: 1_000_000_000)
      let before = recorder.elapsed
      #expect(before > 0.5)
      recorder.fixtureInput = other
      try breakRoute()
      try await Task.sleep(nanoseconds: 1_500_000_000)
      let after = recorder.elapsed
      #expect(after > before + 0.9 && after < before + 1.8 && failures == 0)

      // The input can be missing for a moment while the device switches.
      recorder.fixtureInput = folder.appendingPathComponent("missing.wav")
      try breakRoute()
      try await Task.sleep(nanoseconds: 500_000_000)
      #expect(failures == 0)
      recorder.fixtureInput = other
      try await Task.sleep(nanoseconds: 900_000_000)
      #expect(recorder.elapsed > after + 0.3 && failures == 0)
      let total = recorder.elapsed
      recorder.stop()
      let file = try AVAudioFile(forReading: take)
      #expect(abs(Double(file.length) / file.processingFormat.sampleRate - total) < 0.05)

      // A microphone that never comes back is reported once.
      recorder.start(take) { #expect($0 == nil) }
      try await Task.sleep(nanoseconds: 400_000_000)
      recorder.fixtureInput = folder.appendingPathComponent("missing.wav")
      try breakRoute()
      try await Task.sleep(nanoseconds: 4_000_000_000)
      #expect(failures == 1)
      recorder.stop()
    }
    /// Core Audio can take forever while a device changes. The app must keep working.
    @Test(.disabled(if: onGitHub, "Measures real time too closely for GitHub's virtual Mac"))
    func aStuckMicrophoneNeverFreezesTheApp() async throws {
      let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
        "OpenCapture-stuck-" + UUID().uuidString)
      try Files.dir(folder)
      defer { try? Files.fm.removeItem(at: folder) }
      let recorder = Recorder(), take = folder.appendingPathComponent("take.wav")
      recorder.fixtureInput = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Verification/Audio/dictation-2.wav")
      let driver = DispatchSemaphore(value: 0)
      recorder.beforeOpening = { driver.wait() }
      recorder.openLimit = 1.2
      var results = [Error?]()
      let started = ProcessInfo.processInfo.systemUptime
      recorder.start(take) { results.append($0) }
      #expect(ProcessInfo.processInfo.systemUptime - started < 0.1 && recorder.opening)
      try await Task.sleep(nanoseconds: 1_500_000_000)
      #expect(results.count == 1 && results[0] is MicrophoneStuck && !recorder.opening)

      // The next take does not wait behind the stuck one, and the stuck one
      // cannot write into it when it finally returns.
      recorder.beforeOpening = {}
      let second = folder.appendingPathComponent("second.wav")
      recorder.start(second) { results.append($0) }
      try await Task.sleep(nanoseconds: 300_000_000)
      driver.signal()
      try await Task.sleep(nanoseconds: 700_000_000)
      #expect(results.count == 2 && results[1] == nil && recorder.elapsed > 0.3)
      #expect(recorder.elapsed < 1.1 && recorder.peak > -50)
      #expect(!Files.fm.fileExists(atPath: take.path))

      // The audio thread that reports a change must not wait for the main thread,
      // which may be waiting for audio.
      let engine = try #require(recorder.engine), posted = DispatchSemaphore(value: 0)
      Thread.detachNewThread {
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
        posted.signal()
      }
      func block() -> Bool { posted.wait(timeout: .now() + 1) == .success }
      #expect(block())
      recorder.stop()
    }
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_TEST_APP"] != nil))
    func cancelledTakeCanBeKeptUntilTheCountdownEnds() async throws {
      _ = NSApplication.shared
      let bundle = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OPENCAPTURE_TEST_APP"]!)
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "OpenCapture-cancel-test-" + UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: directory) }
      let s = Studio(
        root: directory, resources: bundle.appendingPathComponent("Contents/Resources"))
      let delegate = AppDelegate(studio: s)
      delegate.hud = DockPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
      delegate.hud.isReleasedWhenClosed = false
      delegate.hud.isOpaque = false
      delegate.hud.backgroundColor = .clear
      delegate.hud.alphaValue = 0  // Keep the test widget off the user's screen.
      delegate.hud.contentView = WidgetHost(rootView: Indicator(s: s))
      s.onHUD = { delegate.presentHUD($0) }
      s.destinationProvider = { nil }
      let board = NSPasteboard(name: .init("OpenCapture-cancel-" + UUID().uuidString))
      s.clipboard = Clipboard(board)
      defer {
        board.releaseGlobally()
        delegate.hud.close()
      }
      s.launch(interactive: false)
      func waitFor(_ seconds: Double = 15, _ predicate: () -> Bool) async throws {
        let until = s.uptime + seconds
        while !predicate() {
          if s.uptime > until { throw Issue("Cancel test timed out. " + s.message) }
          try await Task.sleep(nanoseconds: 30_000_000)
        }
      }
      func pause(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
      }
      func snapshot(_ name: String) {
        guard let path = ProcessInfo.processInfo.environment["OPENCAPTURE_WIDGET_CAPTURES"],
          let v = delegate.hud.contentView,
          let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)
        else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
      }
      func clickKeep() {
        // The first button, right after the question.
        let view = delegate.hud.contentView!
        let point = NSPoint(x: view.bounds.width * 0.4, y: view.bounds.midY)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
          delegate.hud.sendEvent(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: s.uptime,
            windowNumber: delegate.hud.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 1)!)
        }
      }
      func temporary() throws -> [String] {
        try Files.fm.contentsOfDirectory(atPath: directory.appendingPathComponent("Temporary").path)
      }
      try await waitFor(120) { s.ready }
      let audio = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Verification/Audio")
      let long = audio.appendingPathComponent("dictation-2.wav")
      s.recorder.fixtureInput = long

      // Hold, cancel with the button while still holding, release, then keep.
      s.gesture(.start)
      try await waitFor { s.elapsed > 3.1 }
      s.act(.cancel)
      #expect(s.cancelling && s.phase == .recording && s.keys.phase() == .idle)
      s.gesture(.finish)
      #expect(s.cancelling && s.phase == .recording)
      let frozen = s.recorder.elapsed
      try await pause(2.5)
      #expect(s.recorder.elapsed == frozen && s.cancelFraction > 0.4 && s.cancelFraction < 0.7)
      snapshot("cancelling")
      clickKeep()
      try await waitFor(1) { !s.cancelling }
      #expect(s.phase == .recording && s.recordingLocked)
      try await waitFor { s.recorder.elapsed > frozen + 0.3 }

      // Cancel during processing, let the models finish, and nothing is delivered until kept.
      s.act(.toggle)
      s.act(.cancel)
      #expect(s.cancelling)
      try await pause(3)
      #expect(s.library.entries.isEmpty && s.cancelling)
      s.keep()
      try await waitFor { s.phase == .idle }
      #expect(s.library.entries.count == 1 && !s.previewText.isEmpty)
      s.dismissReceipt()

      // Left alone, the take is a draft after five seconds.
      s.gesture(.start)
      try await waitFor { s.elapsed > 3.1 }
      let asked = s.uptime
      s.act(.cancel)
      try await waitFor(7) { s.phase == .idle }
      #expect(s.uptime - asked > 4.9 && s.uptime - asked < 5.6)
      #expect(s.receipt == Studio.drafted && !s.cancelling && s.drafts.drafts.count == 1)
      #expect(try temporary().isEmpty && s.library.entries.count == 1)

      // An interrupted microphone cannot resume, so keeping transcribes the capture.
      s.gesture(.start)
      try await waitFor { s.elapsed > 3.1 }
      s.failRecording("Test interruption")
      #expect(s.cancelling)
      s.keep()
      #expect(s.phase == .transcribing)
      try await waitFor { s.phase == .idle }
      #expect(s.library.entries.count == 2)

      // A failed transcription keeps its audio and can be retried.
      let broken = directory.appendingPathComponent("broken.wav")
      try Data("not audio".utf8).write(to: broken)
      try s.runFixture(broken, duration: 3)
      try await waitFor { s.cancelling }
      let owned = directory.appendingPathComponent("Temporary/" + (try #require(temporary().first)))
      try Data(contentsOf: long).write(to: owned)
      s.keep()
      try await waitFor { s.phase == .idle }
      #expect(s.library.entries.count == 3)

      // A retry that fails again goes to Drafts instead of asking again.
      try s.runFixture(broken, duration: 3)
      try await waitFor { s.cancelling }
      s.keep()
      try await waitFor { s.phase == .idle }
      #expect(!s.cancelling && s.receipt == "Couldn't transcribe this recording")
      #expect(s.drafts.drafts.first?.reason == .failed)
      #expect(try temporary().isEmpty && s.library.entries.count == 3)

      // A silent take has nothing to go on with, so it skips the question.
      let silent = directory.appendingPathComponent("silent.wav")
      let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
      let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000))
      buffer.frameLength = 48_000
      try AVAudioFile(forWriting: silent, settings: format.settings).write(from: buffer)
      try s.runFixture(silent, duration: 3)
      try await waitFor { s.phase == .idle }
      #expect(!s.cancelling && s.receipt == "No speech heard" && s.drafts.drafts.count == 3)
      #expect(try temporary().isEmpty && s.library.entries.count == 3)

      // The dictation shortcut during the question saves the take as a draft and starts a new one.
      for (paused, handsFree) in [(false, false), (true, false), (false, true)] {
        let count = s.library.entries.count, drafts = s.drafts.drafts.count
        s.gesture(.start)
        try await waitFor { s.elapsed > 3.1 }
        if paused { s.act(.pause) }
        s.act(.cancel)
        #expect(s.cancelling)
        if handsFree { s.act(.toggle) } else { s.gesture(.start) }
        #expect(s.phase == .recording && !s.cancelling && s.library.entries.count == count)
        #expect(s.drafts.drafts.count == drafts + 1)
        #expect(s.recordingLocked == handsFree && s.elapsed < 0.5)
        try await waitFor { !s.openingMicrophone }
        #expect(try temporary().count == 1)
        try await waitFor { s.elapsed > 1 }
        if handsFree { s.act(.toggle) } else { s.gesture(.finish) }
        try await waitFor { s.phase == .idle }
        #expect(s.library.entries.count == count + 1 && !s.previewText.isEmpty)
      }

      // A misfire skips the countdown.
      s.gesture(.start)
      s.act(.cancel)
      #expect(s.phase == .idle && !s.cancelling)
      #expect(try temporary().isEmpty && s.library.entries.count == 6)
      s.onHUD = { _ in }
      await s.shutdown()
    }
  }
}
