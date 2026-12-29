import AppKit
import DictationCore
import Foundation
import Testing

@testable import Studio

/// A text box that can take its time. It is filled away from the main thread.
final class SlowBox: ReturnAccess, @unchecked Sendable {
  private let lock = NSLock()
  private var value = "", caret = NSRange(location: 0, length: 0), returned = [String]()
  /// What it waits for before it takes words.
  var gate: DispatchSemaphore?
  private var asked = false
  var text: String { lock.withLock { value } }
  /// What was in it at every Return.
  var returns: [String] { lock.withLock { returned } }
  /// Words are on their way in.
  var filling: Bool { lock.withLock { asked } }
  func read() -> FieldState? { lock.withLock { FieldState(value, caret) } }
  func select(_ range: NSRange) -> Bool {
    lock.withLock { caret = range }
    return true
  }
  func replaceSelected(_ words: String) -> Bool {
    lock.withLock { asked = true }
    _ = gate?.wait(timeout: .now() + 10)
    lock.withLock {
      asked = false
      value = (value as NSString).replacingCharacters(in: caret, with: words)
      caret = NSRange(location: caret.location + (words as NSString).length, length: 0)
    }
    return true
  }
  func isPasteTargetCurrent() -> Bool { true }
  func pressReturn() -> Bool {
    lock.withLock { returned.append(value) }
    return true
  }
}
struct NoBoard: ClipboardSink {
  func put(_ text: String) -> Bool { false }
}

/// A Studio with stand-ins for the microphone, the speech model and the text box, so a take can
/// be held at any point on its way.
@MainActor final class TakeBench {
  let folder = FileManager.default.temporaryDirectory
    .appendingPathComponent("OpenCapture-takes-" + UUID().uuidString)
  let s: Studio, box = SlowBox()
  /// Takes are heard in the order they were finished. One without an answer yet waits for it.
  var answers = [Result<String, Error>](), heard = 0
  private let microphone = DispatchSemaphore(value: 0)
  init(model: Bool = false) throws {
    let resources = folder.appendingPathComponent("Resources")
    try Files.dir(resources.appendingPathComponent("Models"))
    let file = "Qwen3.5-2B-Q4_K_M.gguf", runtime = resources.appendingPathComponent("fake-model")
    if model {
      try Data().write(to: resources.appendingPathComponent("Models/" + file))
      try Data(fakeModel.utf8).write(to: runtime)
      try Files.fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: runtime.path)
    }
    try Data(
      "[{\"name\":\"Fake\",\"file\":\"\(file)\",\"bytes\":0,\"sha256\":\"\",\"url\":\"file:///none\"}]"
        .utf8
    ).write(to: resources.appendingPathComponent("Models.json"))
    try Data(file.utf8).write(to: resources.appendingPathComponent("DefaultModel.txt"))
    s = Studio(root: folder.appendingPathComponent("Library"), resources: resources, runtime: runtime)
    s.defaults = UserDefaults(suiteName: folder.lastPathComponent)!
    s.clipboard = NoBoard()
    s.keysReleased = {}
    s.promptTarget = { nil }
    s.shelfFolder.root = folder.appendingPathComponent("shelf")
    // The microphone never opens, so nothing real is recorded or played.
    s.recorder.fixtureInput = folder.appendingPathComponent("none.wav")
    s.recorder.openLimit = 600
    s.recorder.beforeOpening = { [microphone] in microphone.wait() }
    s.warming = true  // No speech model is wanted here.
    s.launch(interactive: false)
    s.warming = false
    s.ready = true
    s.library.preferences.mode = model ? .polished : .verbatim
    let box = box
    s.destinationProvider = { Destination(box) }
    s.listen = { [weak self] _ in
      guard let self else { throw CancellationError() }
      let mine = self.heard
      self.heard += 1
      while self.answers.count <= mine { try await Task.sleep(nanoseconds: 5_000_000) }
      return (try self.answers[mine].get(), [])
    }
  }
  func end() async {
    box.gate = nil
    s.writer.beforeWriting = {}
    await s.shutdown()
    for _ in 0..<50 { microphone.signal() }
    UserDefaults.standard.removePersistentDomain(forName: folder.lastPathComponent)
    try? Files.fm.removeItem(at: folder)
  }
  func until(_ what: () -> Bool, _ line: Int = #line) async throws {
    for _ in 0..<800 where !what() { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(what(), "line \(line)")
  }
  /// Ends the take that is recording, with four seconds of sound.
  func finish(sending: Bool = false) throws {
    let file = try #require(s.file)
    try? Files.fm.removeItem(at: file)
    try Files.fm.copyItem(at: DraftTests.speech, to: file)
    s.elapsed = 4
    s.finish(fixture: true, returnTo: sending ? s.destinationProvider() : nil)
  }
  /// Draws a circle around something, as the pointer would.
  @discardableResult func circle() throws -> Int? {
    s.screenAllowed = { true }
    s.takePicture = { _ in snapImage() }
    var finder = LoopFinder()
    let loop = try #require((0...40).compactMap { i -> LoopFinder.Loop? in
      let angle = Double(i) / 40 * 2.1 * .pi
      return finder.add(
        CGPoint(x: 300 + 70 * cos(angle), y: 300 + 45 * sin(angle)), at: Double(i) * 0.02)
    }.first)
    return s.circled(loop, screen: CGRect(x: 0, y: 0, width: 800, height: 600), display: 1, scale: 1)
  }
  func take() throws {
    s.act(.toggle)
    #expect(s.phase == .recording)
    try finish()
    #expect(s.phase == .transcribing)
  }
  func flag(_ name: String) throws {
    try Data().write(to: folder.appendingPathComponent("Resources/" + name))
  }
  var saved: [String] {
    let url = s.writer.url
    return ((try? JSONDecoder().decode(Library.self, from: Data(contentsOf: url)))?.entries ?? [])
      .map(\.text)
  }
  var temporary: [String] {
    (try? Files.fm.contentsOfDirectory(atPath: s.root.appendingPathComponent("Temporary").path)) ?? []
  }
}

@Suite(.serialized) @MainActor struct BackToBackTests {
  @Test func aPressWhileTranscribingStartsAtOnceAndTheWordsArriveInOrder() async throws {
    let b = try TakeBench(), s = b.s
    try b.take()
    s.act(.toggle)
    #expect(s.phase == .recording && WidgetSize.shows(s) != .cancelling && s.elapsed == 0)
    try b.finish()
    // And a third on top of the two.
    s.act(.toggle)
    #expect(s.phase == .recording)
    // The second is not even looked at before the first is done.
    try await Task.sleep(nanoseconds: 100_000_000)
    #expect(b.heard == 1 && b.box.text.isEmpty)
    b.answers = [.success("One."), .success("Two.")]
    try await b.until { b.box.text == "One.Two." }
    // Neither touched the take that records.
    #expect(s.phase == .recording && s.receipt.isEmpty)
    try b.finish()
    b.answers.append(.success("Three."))
    try await b.until { s.phase == .idle }
    #expect(b.box.text == "One.Two.Three." && s.receipt == "Pasted")
    #expect(s.library.entries.map(\.text) == ["Three.", "Two.", "One."])
    s.writer.flush()
    #expect(b.saved == ["Three.", "Two.", "One."] && b.temporary.isEmpty && s.jobs.isEmpty)
    #expect(s.drafts.drafts.isEmpty)
    await b.end()
  }
  @Test func aPressDuringCleanupStartsAtOnce() async throws {
    let b = try TakeBench(model: true), s = b.s
    b.answers = [.success("um so these are the words as they were spoken"), .success("the second one")]
    try b.take()
    try await b.until { s.phase == .cleaning }
    s.act(.toggle)
    #expect(s.phase == .recording)
    try b.finish()
    #expect(b.box.text.isEmpty)
    try b.flag("answer")
    try await b.until { s.phase == .idle && s.jobs.isEmpty }
    #expect(s.library.entries.count == 2 && s.library.entries.last?.raw.hasPrefix("um so") == true)
    #expect(b.box.text == s.library.entries.reversed().map(\.text).joined())
    await b.end()
  }
  @Test func aPressWhileTheWordsGoInStartsAtOnce() async throws {
    let b = try TakeBench(), s = b.s
    b.box.gate = DispatchSemaphore(value: 0)
    b.answers = [.success("One."), .success("Two.")]
    try b.take()
    try await b.until { b.box.filling }
    // The text box is still busy, and the main thread is not. Esc is too late for these words.
    s.act(.cancel)
    #expect(s.phase == .cleaning && !s.cancelling && b.box.filling)
    s.act(.toggle)
    #expect(s.phase == .recording && b.box.filling)
    try b.finish()
    b.box.gate?.signal()
    b.box.gate?.signal()
    try await b.until { s.phase == .idle }
    #expect(b.box.text == "One.Two." && s.library.entries.count == 2)
    await b.end()
  }
  @Test func everyWayToStartWorksWhileTheLastTakeIsWorkedOn() async throws {
    let b = try TakeBench(), s = b.s
    try b.take()
    s.gesture(.start)
    #expect(s.phase == .recording && !s.recordingLocked)
    try b.finish()
    s.act(.lock)
    #expect(s.phase == .recording && s.recordingLocked)
    try b.finish()
    s.talkAndSend()
    #expect(s.phase == .recording && s.recordingLocked)
    try b.finish()
    // The keys themselves, which used to see a busy app.
    _ = s.keys.route(.flags(2))
    _ = s.keys.route(.flags(10))
    try await b.until { s.phase == .recording }
    #expect(!s.recordingLocked && !s.agentTake)
    try b.finish()
    _ = s.keys.route(.flags(0))
    try await Task.sleep(nanoseconds: 50_000_000)
    // A Magic Capture can follow words as well.
    s.agentGesture(.start)
    #expect(s.phase == .recording && s.agentTake)
    b.answers = (1...4).map { .success("\($0)") }
    try await b.until { b.box.text == "1234" }
    #expect(s.phase == .recording && s.agentTake && s.shelf == nil)
    s.discard()
    await b.end()
  }
  @Test func aMouseButtonHeldWhileTheLastTakeIsWorkedOnIsAHold() async throws {
    let b = try TakeBench(), s = b.s
    let button = MouseButton(4, software: false)
    s.keys.sendButton = button
    var ups = [Bool]()
    s.keys.onSendUp = { ups.append($1) }
    try b.take()
    #expect(s.keys.mouseDown(button, at: 1))
    try await b.until { s.phase == .recording }
    #expect(s.keys.mouse(button, up: true, at: 3))
    try await b.until { !ups.isEmpty }
    #expect(ups == [true])
    s.discard()
    b.answers = [.success("One.")]
    try await b.until { b.box.text == "One." }
    await b.end()
  }
  @Test func anEarlierTakeThatFailsGoesToDraftsAndLeavesTheNewOneAlone() async throws {
    for empty in [false, true] {
      let b = try TakeBench(), s = b.s
      try b.take()
      s.act(.toggle)
      b.answers = [.failure(empty ? NoSpeech() : Issue("The model stopped."))]
      try await b.until { !s.drafts.drafts.isEmpty }
      let draft = try #require(s.drafts.drafts.first)
      #expect(draft.reason == (empty ? .noWords : .failed) && draft.seconds == 4)
      #expect(s.phase == .recording && !s.cancelling && s.receipt.isEmpty && !s.needsRetry)
      try b.finish()
      b.answers.append(.success("Two."))
      try await b.until { s.phase == .idle }
      #expect(b.box.text == "Two." && s.receipt == "Pasted")
      // It is said once the widget is free.
      try await b.until { s.offersDrafts }
      #expect(s.receipt == (empty ? "No speech heard" : "Couldn't transcribe this recording"))
      await b.end()
    }
  }
  @Test func aFailureWithNothingAfterItStillAsks() async throws {
    let b = try TakeBench(), s = b.s
    b.answers = [.failure(Issue("The model stopped."))]
    try b.take()
    try await b.until { s.cancelling }
    #expect(s.needsRetry && s.drafts.drafts.isEmpty)
    s.keep()
    b.answers.append(.success("After all."))
    try await b.until { s.phase == .idle }
    #expect(b.box.text == "After all." && s.drafts.drafts.isEmpty)
    await b.end()
  }
  @Test func wordsWithoutATextBoxAreShownAfterwards() async throws {
    let b = try TakeBench(), s = b.s
    s.destinationProvider = { nil }
    try b.take()
    s.act(.toggle)
    b.answers = [.success("Nowhere to go.")]
    try await b.until { s.library.entries.count == 1 }
    #expect(s.phase == .recording && s.previewText.isEmpty)
    s.discardSilently()
    try await b.until { s.previewText == "Nowhere to go." }
    #expect(s.receipt == "Saved in History")
    await b.end()
  }
  @Test func escActsOnTheTakeThatRecords() async throws {
    let b = try TakeBench(), s = b.s
    try b.take()
    s.act(.toggle)
    s.act(.cancel)
    #expect(s.phase == .idle && s.receipt == "Cancelled" && s.jobs.count == 1)
    b.answers = [.success("Still here.")]
    try await b.until { b.box.text == "Still here." }
    #expect(s.library.entries.count == 1 && s.drafts.drafts.isEmpty)
    await b.end()
  }
  @Test func returnIsPressedForItsOwnTakeOnly() async throws {
    let b = try TakeBench(), s = b.s
    s.act(.toggle)
    try b.finish(sending: true)
    s.act(.toggle)
    try b.finish()
    b.answers = [.success("Send this."), .success("Not this.")]
    try await b.until { s.phase == .idle && s.jobs.isEmpty }
    #expect(b.box.text == "Send this.Not this." && b.box.returns == ["Send this."])
    await b.end()
  }
  @Test func quittingLosesNoTakeThatIsStillWorkedOn() async throws {
    let b = try TakeBench(), s = b.s
    try b.take()
    s.act(.toggle)
    try b.finish()
    await s.shutdown()
    #expect(s.drafts.drafts.count == 2 && s.drafts.drafts.allSatisfy { $0.reason == .leftOpen })
    #expect(b.box.text.isEmpty)
    await b.end()

    // Words that are already going in arrive, and are in the history on disk.
    let c = try TakeBench()
    let gate = DispatchSemaphore(value: 0)
    c.box.gate = gate
    c.answers = [.success("One.")]
    try c.take()
    try await c.until { c.box.filling }
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { gate.signal() }
    await c.s.shutdown()
    #expect(c.box.text == "One." && c.saved == ["One."] && c.s.drafts.drafts.isEmpty)
    #expect(c.temporary.isEmpty)
    await c.end()
  }

  // MARK: What has to wait

  @Test func aPressDuringAMagicCaptureIsRememberedUntilItIsDone() async throws {
    let b = try TakeBench(), s = b.s
    s.agentGesture(.lock)
    #expect(try b.circle() == 1)
    try b.finish()
    s.act(.toggle)
    #expect(s.phase == .transcribing && s.afterPaste == .speech)
    b.answers = [.success("Look at this.")]
    try await b.until { s.phase == .recording }
    #expect(!s.agentTake && s.shelf?.words == "Look at this." && s.afterPaste == nil)
    s.discard()

    // Keys that came up in the meantime start nothing, and neither does Esc.
    for end in [{ s.gesture(.finish) }, { s.act(.cancel) }] {
      s.agentGesture(.lock)
      #expect(try b.circle() == 1)
      try b.finish()
      s.gesture(.start)
      #expect(s.afterPaste == .speech)
      end()
      #expect(s.afterPaste == nil)
      s.discard()
    }
    await b.end()
  }
  @Test func aFailedMagicCaptureMakesRoomForThePressThatWaits() async throws {
    let b = try TakeBench(), s = b.s
    s.agentGesture(.lock)
    #expect(try b.circle() == 1)
    try b.finish()
    s.act(.toggle)
    b.answers = [.failure(Issue("The model stopped."))]
    try await b.until { s.phase == .recording }
    #expect(!s.cancelling && s.drafts.drafts.first?.kind == .magic)
    s.discardSilently()
    try await b.until { s.offersDrafts }
    await b.end()
  }
  /// Each take has its own circles, also when one is still being worked on.
  @Test func aPlainTakeOnItsWayGetsNoneOfTheCirclesOfTheNext() async throws {
    let b = try TakeBench(), s = b.s
    s.act(.lock)
    s.holdHighlight()
    try b.finish()
    // Highlighting was on, but nothing was circled, so the next one need not wait.
    #expect(s.jobs.first?.agent == false)
    s.act(.lock)
    s.holdHighlight()
    #expect(s.phase == .recording && s.highlightHeld)
    #expect(try b.circle() == 1 && s.agentTake && s.captured.count == 1)
    b.answers = [.success("Plain.")]
    try await b.until { s.jobs.isEmpty }
    #expect(b.box.text == "Plain." && s.shelf == nil && s.library.entries.count == 1)
    // The one that records kept what it has.
    #expect(s.phase == .recording && s.agentTake && s.captured.count == 1 && s.circles == 1)
    try b.finish()
    b.answers.append(.success("Circled."))
    try await b.until { s.shelf != nil && s.phase == .idle }
    #expect(s.shelf?.words == "Circled." && s.shelf?.shots.map(\.number) == [1])
    #expect(b.box.text == "Plain.")
    await b.end()
  }
  @Test func aTakeAfterACircledOneStartsWithoutItsCircles() async throws {
    let b = try TakeBench(), s = b.s
    s.act(.lock)
    s.holdHighlight()
    #expect(try b.circle() == 1 && b.circle() == 2)
    s.holdHighlight(false)
    try b.finish()
    #expect(s.jobs.first?.agent == true)
    s.act(.toggle)
    #expect(s.phase == .transcribing && s.afterPaste == .speech)
    b.answers = [.success("Circled.")]
    try await b.until { s.phase == .recording }
    #expect(s.shelf?.words == "Circled." && s.shelf?.shots.map(\.number) == [1, 2])
    // The key is up, and nothing in it yet.
    #expect(!s.highlightHeld && s.captured.isEmpty && s.circles == 0 && s.takeFolder == nil)
    try b.finish()
    #expect(s.jobs.first?.agent == false)
    b.answers.append(.success("Plain."))
    try await b.until { s.phase == .idle && s.jobs.isEmpty }
    #expect(b.box.text == "Plain." && s.shelf?.words == "Circled.")
    await b.end()
  }
  @Test func aPressWhileASnapIsSavedStartsAfterIt() async throws {
    let b = try TakeBench(), s = b.s
    for state in [SnapState.taking, .saving] {
      s.snapState = state
      s.act(.toggle)
      #expect(s.phase == .idle && s.afterPaste == .speech)
      s.snapState = .off
      try await b.until { s.phase == .recording }
      s.discard()
    }
    await b.end()
  }
  @Test func aTakeCanBeSpokenWhileTheModelsLoad() async throws {
    let b = try TakeBench(), s = b.s
    s.ready = false
    s.warming = true
    b.answers = [.success("Early.")]
    try b.take()
    try await Task.sleep(nanoseconds: 100_000_000)
    #expect(b.heard == 0 && s.phase == .transcribing)
    s.warming = false
    s.ready = true
    try await b.until { s.phase == .idle }
    #expect(b.box.text == "Early.")
    await b.end()
  }

  // MARK: The library on disk

  @Test func theRecordingStaysUntilTheWordsAreOnDisk() async throws {
    let b = try TakeBench(), s = b.s, disk = DispatchSemaphore(value: 0)
    s.writer.beforeWriting = { _ = disk.wait(timeout: .now() + 10) }
    b.answers = [.success("One.")]
    try b.take()
    try await b.until { s.phase == .idle }
    #expect(b.box.text == "One." && b.temporary.count == 1 && b.saved.isEmpty)
    // A slow disk does not hold up the next take.
    s.act(.toggle)
    #expect(s.phase == .recording)
    s.discard()
    disk.signal()
    try await b.until { b.temporary.isEmpty }
    #expect(b.saved == ["One."])
    s.writer.beforeWriting = {}
    await b.end()
  }
  @Test func quittingWaitsForTheLibrary() async throws {
    let b = try TakeBench(), s = b.s
    s.writer.beforeWriting = { Thread.sleep(forTimeInterval: 0.15) }
    b.answers = [.success("One."), .success("Two.")]
    try b.take()
    try await b.until { s.phase == .idle }
    try b.take()
    try await b.until { s.phase == .idle }
    s.library.preferences.undoSeconds = 3
    s.save()
    await s.shutdown()
    let saved = try JSONDecoder().decode(Library.self, from: Data(contentsOf: s.writer.url))
    #expect(saved.entries.map(\.text) == ["Two.", "One."] && saved.preferences.undoSeconds == 3)
    await b.end()
  }
  @Test func theNewestStateWinsAndAFailedWriteIsTriedAgain() async throws {
    let folder = temporaryFolder(), url = folder.appendingPathComponent("In/Library.json")
    defer { try? Files.fm.removeItem(at: folder) }
    let writer = LibraryWriter(url: url)
    func library(_ days: Int) -> Library {
      var library = Library()
      library.preferences.undoSeconds = days
      return library
    }
    func onDisk() throws -> Int {
      try JSONDecoder().decode(Library.self, from: Data(contentsOf: url)).preferences.undoSeconds
    }
    var results = [Bool](), done = [Int]()
    writer.onWrite = { results.append($0 == nil) }
    // The folder is missing, so nothing can be written.
    writer.write(library(1)) { done.append(1) }
    writer.flush()
    #expect(results.last == false && done.isEmpty)
    #expect(throws: (any Error).self) { try writer.writeNow(library(2)) }
    try Files.dir(url.deletingLastPathComponent())
    writer.flush()
    #expect(try onDisk() == 1 && done == [1])

    for days in 2...40 { writer.write(library(days)) { done.append(days) } }
    writer.flush()
    #expect(try onDisk() == 40 && done == Array(1...40))
    // One that waits for the disk is newer than all that were asked for before it.
    for days in 41...60 { writer.write(library(days)) }
    try writer.writeNow(library(61))
    try await Task.sleep(nanoseconds: 200_000_000)
    #expect(try onDisk() == 61 && results.last == true)
    let mode = try Files.fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
  }
}
