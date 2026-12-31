import Foundation
import Testing

@testable import Studio

@Suite(.serialized) @MainActor struct CommandStreamTests {
  @Test func streamingRequiresCommandModeAndABooleanOptIn() async throws {
    let root = temporaryFolder()
    defer { try? Files.fm.removeItem(at: root) }
    for (i, flags) in [(false, true as Any), (true, 1 as Any), (true, true as Any)].enumerated() {
      let app = try AddOnTests.bundle("Helper\(i)", in: root, changes: [
        "OpenCaptureAddOn": 2, "OpenCaptureCommandMode": flags.0, "OpenCaptureCommandStream": flags.1,
      ])
      #expect(AddOn.read(app)?.commandStream == (i == 2))
    }
  }

  @Test func aSlowLaunchGetsOnlyTheLatestWordsAndNeverACancelledTurn() async throws {
    let a = try await AddOnBench(command: true, preview: true, stream: true)
    defer { a.end() }
    let host = a.addOns!, helper = a.helper
    a.system.holds = true
    host.beginCommand(helper, turn: 1)
    host.partial("old", helper, turn: 1)
    host.cancelStream(helper, turn: 1)
    host.beginCommand(helper, turn: 2)
    host.partial("first guess", helper, turn: 2)
    host.partial("Open\nNotes", helper, turn: 2)
    a.system.holds = false
    try await a.until { a.heard == ["stream 2", "stream-part 2 Open Notes"] }
    #expect(await host.job("old", helper, turn: 1) == .unreachable)
    #expect(await host.job("Open Notes", helper, turn: 2) == .sent)
    #expect(await host.job("again", helper, turn: 2) == .unreachable)
    try await a.until { a.heard.count == 3 }
    #expect(a.heard.last == "stream-final 2 Open Notes")
  }

  @Test func longWordsAreNeverSentAsATailAndDisconnectCannotReplay() async throws {
    let a = try await AddOnBench(command: true, stream: true)
    defer { a.end() }
    let host = a.addOns!, helper = a.helper
    host.beginCommand(helper, turn: 1)
    try await a.until { a.heard == ["stream 1"] }
    let long = String(repeating: "é", count: 2000) + " open Notes"
    host.partial(long, helper, turn: 1)
    #expect(await host.job(long, helper, turn: 1) == .tooLong)
    host.beginCommand(helper, turn: 2)
    try await a.until { a.heard == ["stream 1", "stream-cancel 1", "stream 2"] }
    a.client.close()
    try await a.until { !host.streaming(helper) }
    #expect(await host.job("Open Notes", helper, turn: 2) == .unreachable)
    #expect(a.system.opened.count == 1)
  }

  @Test func anEmptyResultCancelsOnlyItsOwnTurn() async throws {
    let a = try await AddOnBench(command: true, stream: true)
    defer { a.end() }
    let b = try TakeBench(), s = b.s
    s.addOns = a.addOns
    let helper = a.helper
    a.addOns.beginCommand(helper, turn: 1)
    a.addOns.beginCommand(helper, turn: 2)
    try await a.until { a.heard == ["stream 1", "stream 2"] }
    s.unheard(Listened(helper: helper, turn: 1))
    s.unheard(Listened(helper: helper, turn: 1))
    #expect(await a.addOns.job("Open Notes", helper, turn: 2) == .sent)
    try await a.until { a.heard.count == 4 }
    #expect(a.heard == ["stream 1", "stream 2", "stream-cancel 1", "stream-final 2 Open Notes"])
    await b.end()
  }

  @Test func fixtureSpeechStreamsBeforeReleaseAndEscapeInvalidatesPendingFinal() async throws {
    let a = try await AddOnBench(command: true, preview: true, stream: true)
    defer { a.end() }
    let b = try TakeBench(), s = b.s
    s.addOns = a.addOns
    let recorder = Recorder()
    recorder.fixtureInput = DraftTests.speech
    s.ear.mic = recorder
    defer { recorder.stop() }
    s.hearPart = { _ in ("Open Notes", []) }
    s.toggleJobs(heldKey: true)
    try await a.until {
      s.hearJobs()
      return a.heard == ["stream 1", "stream-part 1 Open Notes"]
    }
    #expect(s.jobsOn != nil && s.library.entries.isEmpty)
    s.releaseCommand()
    try await a.until { b.heard == 1 }
    #expect(s.escapeStopsJobs)
    s.act(.cancel)
    b.answers = [.success("Open Notes")]
    try await a.until { s.jobs.isEmpty && a.heard.last == "stop" }
    await s.ear.sending?.value
    #expect(a.heard == ["stream 1", "stream-part 1 Open Notes", "stream-cancel 1", "stop"])
    #expect(s.library.entries.count == 1 && !s.escapeStopsJobs)
    await b.end()
  }
}
