import DictationCore
import Foundation
import Testing

@testable import Studio

@MainActor struct CommandShortcutTests {
  @Test func modifierCommandsReserveTheirLockAndRespectOtherHolds() {
    let chord = BindingKey(13)
    var bindings = BindingKey.defaults
    bindings[.toggle] = BindingKey(3)
    bindings[.lock] = BindingKey(3, 49)
    func resolve(_ choice: BindingKey, taken: [BindingKey] = []) -> BindingKey? {
      JobShortcut.resolve(chosen: choice, bindings: bindings, agent: BindingKey(10), taken: taken)
    }
    #expect(resolve(chord) == chord)
    #expect(resolve(chord, taken: [BindingKey(13, 49)]) == JobShortcut.standard)
    #expect(resolve(BindingKey(4)) == JobShortcut.standard)
    #expect(resolve(BindingKey(7)) == JobShortcut.standard)
    #expect(resolve(BindingKey(14)) == JobShortcut.standard)
    bindings[.pause] = BindingKey(13, 49)
    #expect(resolve(chord) == JobShortcut.standard)
  }

  @Test func aLongerShortcutDoesNotSubmitACommand() async throws {
    let keys = Keys()
    keys.jobKey = BindingKey(13)
    var events = [String]()
    keys.onJob = { events.append("start") }
    keys.onJobRelease = { events.append("release") }
    keys.onJobCancel = { events.append("cancel") }
    for wait in [false, true] {
      _ = keys.route(.flags(13))
      if wait { try await Task.sleep(for: .milliseconds(180)) }
      #expect(!keys.route(.down(21, 13, false)))
      #expect(!keys.route(.up(21)))
      _ = keys.route(.flags(0))
      try await Task.sleep(for: .milliseconds(120))
      #expect(events == (wait ? ["start", "cancel"] : []))
    }
  }

  @Test func modifierShortcutLocksAndOnlyACleanTapFinishes() async throws {
    let keys = Keys()
    keys.jobKey = BindingKey(13)
    var active = false, events = [String]()
    keys.recordingCommand = { active }
    keys.onJob = { active = true; events.append("start") }
    keys.onJobLock = { events.append("lock") }
    keys.onJobRelease = { active = false; events.append("release") }
    keys.onJobFinish = { active = false; events.append("finish") }
    keys.onAction = { if $0 == .cancel { active = false; events.append("cancel") } }
    for flags in [4, 5, 13] { _ = keys.route(.flags(flags)) }
    try await Task.sleep(for: .milliseconds(180))
    #expect(active)
    #expect(keys.route(.down(49, 13, false)))
    #expect(keys.route(.down(49, 13, true)))
    #expect(keys.route(.up(49)))
    _ = keys.route(.flags(0))
    try await Task.sleep(for: .milliseconds(20))
    #expect(active && events == ["start", "lock"])
    _ = keys.route(.flags(13))
    #expect(!keys.route(.down(21, 13, false)))
    #expect(!keys.route(.up(21)))
    _ = keys.route(.flags(0))
    _ = keys.route(.flags(13))
    _ = keys.route(.flags(0))
    try await Task.sleep(for: .milliseconds(20))
    #expect(!active && events == ["start", "lock", "finish"])
    _ = keys.route(.flags(13))
    try await Task.sleep(for: .milliseconds(180))
    #expect(keys.route(.down(53, 13, false)))
    #expect(keys.route(.up(53)))
    _ = keys.route(.flags(0))
    try await Task.sleep(for: .milliseconds(20))
    #expect(!active && events.suffix(2) == ["start", "cancel"])
  }

  @Test func defaultCommandLocksWithReturn() async throws {
    let keys = Keys()
    keys.jobKey = JobShortcut.standard
    keys.recordingCommand = { true }
    var events = [String]()
    keys.onJobLock = { events.append("lock") }
    keys.onJobRelease = { events.append("release") }
    #expect(keys.route(.down(49, 5, false)))
    #expect(keys.route(.down(36, 5, false)))
    #expect(keys.route(.up(36)))
    #expect(keys.route(.up(49)))
    _ = keys.route(.flags(0))
    try await Task.sleep(for: .milliseconds(20))
    #expect(events == ["lock"])
  }
}
