import AppKit
import DictationCore
import Testing

@testable import Studio

private let day = HoldRule.day
private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let longAgo = now.addingTimeInterval(-400 * day)

private func item(
  _ id: String, days: Double, pinned: Bool = false, protected: Bool = false, exempt: Bool = false
) -> HoldRule.Item {
  .init(id: id, made: now.addingTimeInterval(-days * day), pinned: pinned, protected: protected, exempt: exempt)
}
private func judge(
  _ items: [HoldRule.Item], count: Int? = 50, days: Int? = 7, since: Date? = longAgo
) -> HoldRule.Verdict {
  HoldRule.judge(items, limits: .init(count: count, days: days), since: since, now: now)
}

struct HoldRuleTests {
  @Test func theOldestBeyondTheCountLeave() {
    let verdict = judge((1...5).map { item("\($0)", days: Double($0) / 10) }, count: 3, days: nil)
    #expect(verdict.leaves == ["5", "4"] && verdict.held == 5 && verdict.until.isEmpty)
  }
  @Test func whatIsOlderThanTheDaysLeaves() {
    let verdict = judge([item("new", days: 6.9), item("old", days: 7), item("older", days: 30)], count: nil)
    #expect(verdict.leaves == ["older", "old"])
    #expect(verdict.until["new"] == now.addingTimeInterval(0.1 * day) || abs(verdict.until["new"]!.timeIntervalSince(now) - 0.1 * day) < 1)
  }
  @Test func bothLimitsAtOnceAndNoneAtAll() {
    let items = [item("a", days: 1), item("b", days: 2), item("c", days: 3), item("d", days: 9)]
    #expect(judge(items, count: 2).leaves == ["d", "c"])
    #expect(judge(items, count: 50).leaves == ["d"])
    #expect(judge(items, count: nil, days: nil).leaves.isEmpty)
  }
  @Test func pinnedOnesStayAndDoNotCount() {
    let items = [item("p", days: 0.1, pinned: true), item("a", days: 1), item("b", days: 2), item("q", days: 90, pinned: true)]
    let verdict = judge(items, count: 2)
    #expect(verdict.leaves.isEmpty && verdict.held == 2 && verdict.until["p"] == nil)
  }
  @Test func whatIsInUseOrWasPutBackNeverLeaves() {
    let items = [item("new", days: 0.1), item("used", days: 90, protected: true), item("back", days: 90, exempt: true)]
    let verdict = judge(items, count: 1)
    #expect(verdict.leaves.isEmpty && verdict.held == 2)
  }
  @Test func capturesFromBeforeGetTheirDaysFirst() {
    let old = (0..<60).map { item("\($0)", days: 30 + Double($0)) }
    let began = now.addingTimeInterval(-6 * day)
    #expect(judge(old, since: began).leaves.isEmpty)
    #expect(judge(old, since: now.addingTimeInterval(-7 * day)).leaves.count == 60)
    // With no day limit the count waits the same 7 days, then keeps the newest.
    #expect(judge(old, days: nil, since: began).leaves.isEmpty)
    #expect(judge(old, days: nil, since: now.addingTimeInterval(-7 * day)).leaves.count == 10)
    // New ones push each other out meanwhile, never the older ones.
    let new = (0..<3).map { item("new\($0)", days: Double($0)) }
    #expect(judge(old + new, count: 2, since: began).leaves == ["new2"])
  }
  @Test func unknownAndFutureDatesStayAndTakeNoPlace() {
    let items = [
      HoldRule.Item(id: "unknown", made: .distantPast), item("future", days: -3), item("a", days: 1),
    ]
    let verdict = judge(items, count: 1)
    #expect(verdict.leaves.isEmpty && verdict.held == 1 && Set(verdict.until.keys) == ["a"])
  }
  @Test func aDateThatCannotBeTrustedStartsAgain() {
    let old = [item("old", days: 300)]
    for since in [nil, now.addingTimeInterval(day), .distantPast] {
      let verdict = judge(old, count: 0, days: 1, since: since)
      #expect(verdict.leaves.isEmpty && verdict.until["old"] == now.addingTimeInterval(day))
    }
  }
  @Test func theWordsUnderACard() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    let noon = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!
    func left(_ hours: Double) -> String { HoldWords.left(noon.addingTimeInterval(hours * 3600), now: noon, calendar: calendar) }
    #expect(left(7 * 24) == "7 days left" && left(20) == "1 day left" && left(2) == "Goes today" && left(-90) == "Goes today")
    #expect(HoldWords.next(noon.addingTimeInterval(3600), now: noon, calendar: calendar) == "Oldest goes today")
    #expect(HoldWords.next(noon.addingTimeInterval(20 * 3600), now: noon, calendar: calendar) == "Oldest goes tomorrow")
    #expect(HoldWords.next(noon.addingTimeInterval(25 * 3600), now: noon, calendar: calendar) == nil)
    #expect(HoldWords.holding(38, of: 50) == "Holding 38 of 50" && HoldWords.holding(38, of: nil) == "Holding 38")
    #expect(HoldWords.holding(80, of: 50) == "Holding 80, limit 50")
    #expect(HoldWords.question(1) == "Move 1 capture to the Trash?" && HoldWords.question(25) == "Move 25 captures to the Trash?")
  }
  @Test func noLimitIsNotTheStandard() {
    var preferences = Preferences()
    #expect(preferences.holds == .standard)
    preferences.holds = .init(count: nil, days: 30)
    #expect(preferences.holdCount == 0 && preferences.holdDays == 30)
    #expect(preferences.holds == .init(count: nil, days: 30))
    preferences.holds = .standard
    #expect(preferences.holdCount == nil && preferences.holdDays == nil)
  }
}

/// A SnapBench where clearing began long ago and Magic Captures go to the same pretend Trash.
@MainActor private final class HoldBench {
  let b = SnapBench()
  var s: Studio { b.s }
  var bin: URL { b.folder.appendingPathComponent("Bin") }
  init(since: Double = 400) {
    s.prompts.trash = s.snaps.trash
    began(since)
  }
  func end() { b.end() }
  func began(_ days: Double) { s.holdLedger = HoldLedger(since: Date(timeIntervalSinceNow: -days * day)) }
  private func age(_ url: URL, _ days: Double) throws {
    try Files.fm.setAttributes([.creationDate: Date(timeIntervalSinceNow: -days * day)], ofItemAtPath: url.path)
  }
  @discardableResult func snap(days: Double = 0, in folder: URL? = nil) throws -> Snap {
    let url = try s.snaps.newFile(.picture, in: folder, now: Date(timeIntervalSinceNow: -days * day))
    try ScreenPicture.save(snapImage(), to: url)
    if folder != nil { try SnapStore.mark(url) }
    try age(url, days)
    s.snaps.reload()
    return try #require(s.snaps.snaps.first { $0.name == url.lastPathComponent })
  }
  /// A Magic Capture with one picture of its own, and the snaps it uses.
  @discardableResult func magic(_ words: String = "Look", days: Double = 0, uses: [Snap] = []) throws -> Shelf {
    let folder = try s.shelfFolder.make()
    let own = folder.appendingPathComponent("1.png")
    try ScreenPicture.save(snapImage(), to: own)
    let shots = [Shot(number: 1, url: own, start: 0, end: 1)]
      + uses.enumerated().map { Shot(number: $0.offset + 2, url: $0.element.url, start: 0, end: 1) }
    var shelf = Shelf(text: words, shots: shots)
    (shelf.made, shelf.folder) = (Date(timeIntervalSinceNow: -days * day), folder)
    try s.prompts.keep(shelf)
    return shelf
  }
  var snaps: Set<String> {
    s.snaps.reload()
    return Set(s.snaps.snaps.map(\.id))
  }
  var prompts: Set<UUID> {
    s.prompts.reload()
    return Set(s.prompts.prompts.map(\.id))
  }
}
private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

@MainActor struct HoldTests {
  @Test func oldOnesGoToTheTrashAndTheRestStay() async throws {
    let h = HoldBench()
    defer { h.end() }
    let new = try h.snap(days: 1), old = try h.snap(days: 8), pinned = try h.snap(days: 90)
    h.s.snaps.pin(pinned, true)
    let fresh = try h.magic(days: 2), stale = try h.magic(days: 9)
    #expect(await h.s.clearOld() == 2)
    #expect(h.snaps == [new.id, pinned.id] && h.prompts == [fresh.id])
    #expect(exists(h.bin.appendingPathComponent(old.name)))
    // The whole folder went, with its record and picture.
    let folder = h.bin.appendingPathComponent(stale.folder!.lastPathComponent)
    #expect(exists(folder.appendingPathComponent("1.png")) && exists(folder.appendingPathComponent("prompt.json")))
    let ledger = try #require(HoldLedger.read(h.s.holdFile))
    #expect(Set(ledger.cleared.keys) == [old.id, stale.id.uuidString])
    #expect(await h.s.clearOld() == 0)
  }
  @Test func theCountIsForAllTogether() async throws {
    let h = HoldBench()
    defer { h.end() }
    h.s.library.preferences.holds = .init(count: 2, days: nil)
    try h.snap(days: 3)
    let middle = try h.magic(days: 2), new = try h.snap(days: 1)
    #expect(await h.s.clearOld() == 1)
    #expect(h.snaps == [new.id] && h.prompts == [middle.id])
  }
  @Test func capturesFromBeforeTheUpdateStaySevenDays() async throws {
    let h = HoldBench()
    defer { h.end() }
    h.s.holdLedger = nil
    let snap = try h.snap(days: 100), magic = try h.magic(days: 100)
    #expect(h.s.holding().labels.values.sorted() == ["7 days left", "7 days left"])
    #expect(await h.s.clearOld() == 0 && h.s.holdLedger != nil)
    #expect(h.s.hasCapturesFromBefore)
    #expect(await h.s.clearOld(now: Date(timeIntervalSinceNow: 6.9 * day)) == 0)
    #expect(await h.s.clearOld(now: Date(timeIntervalSinceNow: 7.1 * day)) == 2)
    #expect(h.snaps.isEmpty && h.prompts.isEmpty && !exists(snap.url) && !exists(magic.folder!))
    #expect(!h.s.hasCapturesFromBefore)
  }
  @Test func theDateIsKeptAndABadOneStartsAgain() async throws {
    let b = SnapBench()
    defer { b.end() }
    b.s.beginClearing()
    let first = try #require(b.s.holdLedger)
    #expect(abs(first.since.timeIntervalSinceNow) < 5 && Studio(root: b.folder).holdLedger == first)
    try Data("broken".utf8).write(to: b.s.holdFile)
    let again = Studio(root: b.folder)
    #expect(again.holdLedger == nil)
    again.beginClearing()
    #expect(again.holdLedger != nil && HoldLedger.read(again.holdFile) == again.holdLedger)
    again.holdLedger = HoldLedger(since: Date(timeIntervalSinceNow: 90 * day), cleared: ["x": Date()])
    again.beginClearing()
    #expect(again.holdLedger!.since <= Date() && again.holdLedger!.cleared.keys.first == "x")
  }
  @Test func filesThatAreNotOursAreLeftAlone() async throws {
    let h = HoldBench()
    defer { h.end() }
    let root = h.s.snaps.root
    let renamed = try h.snap(days: 30)
    try FileManager.default.moveItem(at: renamed.url, to: root.appendingPathComponent("Holiday.png"))
    for name in ["Photo.png", "snap-20260101-101010 copy.png", "clip.mp4"] {
      let url = root.appendingPathComponent(name)
      try Data("mine".utf8).write(to: url)
      try FileManager.default.setAttributes([.creationDate: longAgo], ofItemAtPath: url.path)
    }
    h.s.library.preferences.holds = .init(count: 1, days: 1)
    let new = try h.snap()
    #expect(await h.s.clearOld() == 0)
    #expect(h.snaps.count == 5 && h.s.holding().held == 1)
    let holding = h.s.holding()
    #expect(holding.labels.filter { $0.key != new.id }.values.allSatisfy { $0 == "Stays" })
  }
  @Test func aChosenFolderClearsOnlyWhatCarriesTheMark() async throws {
    let h = HoldBench()
    defer { h.end() }
    let chosen = h.b.folder.appendingPathComponent("Chosen")
    try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
    try h.s.snaps.choose(chosen, for: .picture)
    let ours = try h.snap(days: 30, in: chosen)
    let other = chosen.appendingPathComponent("snap-20260101-101010.png")
    try Data("mine".utf8).write(to: other)
    try FileManager.default.setAttributes([.creationDate: longAgo], ofItemAtPath: other.path)
    #expect(await h.s.clearOld() == 1)
    #expect(exists(other) && !exists(ours.url))
  }
  @Test func whatSomethingUsesStays() async throws {
    let h = HoldBench()
    defer { h.end() }
    let kept = try h.snap(days: 30), drafted = try h.snap(days: 31), waiting = try h.snap(days: 32)
    let pasted = try h.snap(days: 33), shown = try h.snap(days: 34), free = try h.snap(days: 35)
    let young = try h.magic(days: 1, uses: [kept])
    let recording = h.b.folder.appendingPathComponent("a.wav")
    try Data("sound".utf8).write(to: recording)
    var draft = Draft(kind: .magic, reason: .cancelled, seconds: 5)
    draft.pictures = [.init(number: 1, start: 0, end: 0, file: drafted.url.path)]
    try h.s.drafts.add(draft, moving: recording)
    func shelf(_ snap: Snap) -> Shelf { Shelf(shots: [Shot(number: 1, url: snap.url, start: 0, end: 0)]) }
    h.s.library.preferences.forgetsPrompts = true
    h.s.shelf = shelf(waiting)
    h.s.pastedShelf = shelf(pasted)
    h.s.shownSnap = shown
    #expect(await h.s.clearOld() == 1)
    #expect(h.snaps == [kept.id, drafted.id, waiting.id, pasted.id, shown.id] && !exists(free.url))
    #expect(h.prompts == [young.id])
    #expect(h.s.holding().labels[kept.id] == "In use")
  }
  @Test func aPromptThatIsWaitingStays() async throws {
    let h = HoldBench()
    defer { h.end() }
    let one = try h.magic(days: 30), two = try h.magic(days: 31), three = try h.magic(days: 32)
    let four = try h.magic(days: 33)
    h.s.shelf = one
    h.s.pastedShelf = two
    h.s.waitingShelf = three
    h.s.takeFolder = four.folder
    #expect(await h.s.clearOld() == 0 && h.prompts.count == 4)
  }
  /// The snaps of a Magic Capture that leaves keep their own time.
  @Test func theSnapsOfAClearedPromptAreJudgedOnTheirOwn() async throws {
    let h = HoldBench()
    defer { h.end() }
    let young = try h.snap(days: 2), old = try h.snap(days: 20)
    let stale = try h.magic(days: 9, uses: [young, old])
    #expect(await h.s.clearOld() == 2)
    #expect(h.snaps == [young.id] && !h.prompts.contains(stale.id))
  }
  @Test func aRefusedTrashKeeps() async throws {
    let h = HoldBench()
    defer { h.end() }
    let snap = try h.snap(days: 30)
    let used = try h.snap(days: 30)
    let magic = try h.magic(days: 30, uses: [used])
    h.s.snaps.trash = { _ in throw Issue("No Trash here") }
    h.s.prompts.trash = h.s.snaps.trash
    #expect(await h.s.clearOld() == 0)
    #expect(h.snaps == [snap.id, used.id] && h.prompts == [magic.id])
    // None of them counts as cleared, so they are judged again next time.
    #expect(HoldLedger.read(h.s.holdFile)?.cleared.isEmpty == true)
    #expect(h.s.holding().labels[snap.id] == "Goes today")
  }
  @Test func whatWasPutBackStays() async throws {
    let h = HoldBench()
    defer { h.end() }
    let snap = try h.snap(days: 30), magic = try h.magic(days: 30)
    h.s.rename(.prompt(magic, held: false), to: "Keep my name")
    h.s.rename(.snap(snap), to: "My picture")
    #expect(await h.s.clearOld() == 2)
    try FileManager.default.moveItem(at: h.bin.appendingPathComponent(snap.name), to: snap.url)
    try FileManager.default.moveItem(at: h.bin.appendingPathComponent(magic.folder!.lastPathComponent), to: magic.folder!)
    #expect(await h.s.clearOld() == 0)
    #expect(h.snaps == [snap.id] && h.prompts == [magic.id])
    #expect(h.s.holding().labels == [snap.id: "Stays", magic.id.uuidString: "Stays"])
    #expect(h.s.holding().held == 0)
    #expect(h.s.names.givenName(.prompt(magic, held: false)) == "Keep my name")
    #expect(h.s.names.givenName(.snap(snap)) == "My picture")
    // It stays after another launch too.
    #expect(Studio(root: h.b.folder).holdLedger?.cleared.count == 2)
  }
  @Test func goneForAYearIsForgotten() async throws {
    let h = HoldBench()
    defer { h.end() }
    let magic = try h.magic(days: 30)
    h.s.rename(.prompt(magic, held: false), to: "Gone")
    #expect(await h.s.clearOld() == 1)
    #expect(await h.s.clearOld(now: Date(timeIntervalSinceNow: 364 * day)) == 0)
    #expect(h.s.holdLedger?.cleared.count == 1)
    #expect(await h.s.clearOld(now: Date(timeIntervalSinceNow: 366 * day)) == 0)
    #expect(h.s.holdLedger?.cleared.isEmpty == true)
    #expect(h.s.names.givenName(.prompt(magic, held: false)) == nil)
  }
  @Test func aRecordThatCannotBeSavedClearsNothing() async throws {
    let h = HoldBench()
    defer { h.end() }
    let snap = try h.snap(days: 30), magic = try h.magic(days: 30)
    // A folder where the file belongs, so it cannot be written.
    try FileManager.default.createDirectory(at: h.s.holdFile.appendingPathComponent("x"), withIntermediateDirectories: true)
    #expect(await h.s.clearOld() == 0)
    #expect(h.snaps == [snap.id] && h.prompts == [magic.id])
    h.s.holdLedger = nil
    #expect(await h.s.clearOld() == 0 && h.s.holdLedger == nil)
  }
  @Test func nothingIsClearedWhileSomethingRuns() async throws {
    let h = HoldBench()
    defer { h.end() }
    try h.snap(days: 30)
    let s = h.s
    for state in [SnapState.picking, .taking, .filming, .saving] {
      s.snapState = state
      #expect(await s.clearOld() == 0)
    }
    s.snapState = .off
    for phase in [Phase.recording, .paused, .transcribing] {
      s.phase = phase
      #expect(await s.clearOld() == 0)
    }
    s.phase = .idle
    s.pasting = true
    #expect(await s.clearOld() == 0)
    s.pasting = false
    s.quitting = true
    #expect(await s.clearOld() == 0)
    s.quitting = false
    s.updates.restarting = true
    #expect(await s.clearOld() == 0)
    s.updates.restarting = false
    #expect(h.snaps.count == 1)
    #expect(await s.clearOld() == 1)
  }
  @Test func itRunsByItselfOnlyInTheRunningApp() async throws {
    let h = HoldBench()
    defer { h.end() }
    try h.snap(days: 30)
    h.s.clearSoon(after: 0)
    h.s.tick(interactive: false)
    #expect(h.s.clearDue == nil && h.snaps.count == 1)
    h.s.beginClearing()
    h.s.tick(interactive: false)
    #expect(h.snaps.count == 1)
    h.s.clearSoon(after: 0)
    h.s.phase = .recording
    h.s.tick(interactive: false)
    h.s.phase = .idle
    #expect(h.snaps.count == 1 && h.s.clearDue != nil)
    h.s.clearSoon(after: 0)
    h.s.tick(interactive: false)
    try await h.b.until { h.s.snaps.snaps.isEmpty }
  }
  @Test func aPinnedMagicCaptureStays() async throws {
    let h = HoldBench()
    defer { h.end() }
    let magic = try h.magic("Keep this", days: 30)
    h.s.pinPrompt(magic.id, true)
    #expect(await h.s.clearOld() == 0)
    // Editing it, or another launch, does not take the pin away.
    var changed = magic
    changed.text = "Changed"
    try h.s.prompts.keep(changed)
    #expect(h.s.prompts.prompts[0].pinned && h.s.prompts.prompts[0].words == "Changed")
    let again = PromptStore(folder: h.s.shelfFolder)
    #expect(again.prompts[0].pinned)
    // The one that is waiting shows the pin too, and Pinned lists it.
    let list = CaptureList.make(entries: [], snaps: [], held: changed, last: nil, kept: again.prompts, filter: .pinned)
    #expect(list.map(\.id) == [magic.id.uuidString])
    h.s.pinPrompt(magic.id, false)
    #expect(await h.s.clearOld() == 1)
  }
  @Test func recordsFromBeforeStillOpen() throws {
    let old = #"{"id":"0E5E7A4E-5B0B-4C8E-9C59-0B1E6E1C9A11","made":0,"text":"Hi","pictures":[]}"#
    let kept = try JSONDecoder().decode(KeptPrompt.self, from: Data(old.utf8))
    #expect(kept.pinned == nil && kept.text == "Hi")
    let library = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(Preferences()))
    #expect(library.holds == .standard)
  }
  @Test func clearingAPromptKeepsItsDictation() async throws {
    let h = HoldBench()
    defer { h.end() }
    let entry = Entry(
      raw: "Look", clean: "Look", model: "", mode: .light, profile: .standard, application: "",
      seconds: 4, asrSeconds: 0, cleanSeconds: 0, dictionary: [], instruction: "")
    h.s.library.entries = [entry]
    var magic = try h.magic(days: 30)
    magic.take = entry.id
    try h.s.prompts.keep(magic)
    #expect(await h.s.clearOld() == 1)
    #expect(h.s.library.entries.map(\.id) == [entry.id])
  }
  @Test func aStricterLimitAsksFirst() async throws {
    let h = HoldBench()
    defer { h.end() }
    for days in 1...4 { try h.snap(days: Double(days)) }
    let strict = HoldRule.Limits(count: 25, days: 1)
    #expect(h.s.askHolds(strict) == 4)
    #expect(h.s.library.preferences.holds == .standard && h.snaps.count == 4)
    // One that takes nothing is saved at once, also no limit at all.
    #expect(h.s.askHolds(.init(count: 25, days: 30)) == nil)
    #expect(h.s.library.preferences.holdDays == 30 && h.s.library.preferences.holdCount == 25)
    #expect(h.s.askHolds(.init(count: nil, days: nil)) == nil)
    #expect(h.s.library.preferences.holds.isOff && h.s.holding().labels.isEmpty)
    try h.snap(days: 500)
    #expect(await h.s.clearOld() == 0)
    h.s.setHolds(.init(count: nil, days: 3))
    #expect(await h.s.clearOld() == 3)
  }
  @Test func yourOwnTossCanStillBeUndone() async throws {
    let h = HoldBench()
    defer { h.end() }
    let mine = try h.snap(days: 1)
    try h.snap(days: 30)
    h.s.tossSnap(mine)
    #expect(await h.s.clearOld() == 1)
    #expect(h.s.snaps.tossed?.snap.id == mine.id)
    h.s.undoToss()
    #expect(h.snaps == [mine.id])
  }
  @Test func aVideoSavedFromDraftsGetsItsDaysAgain() async throws {
    let h = HoldBench()
    defer { h.end() }
    let snap = try h.snap(days: 30)
    SnapStore.holdAgain(snap.url)
    #expect(await h.s.clearOld() == 0)
  }
  @Test func homeSaysItOnce() {
    let limits = HoldRule.Limits.standard
    let needs = HomeFacts.needs(
      mic: true, access: true, keys: true, model: false, drafts: [], held: nil, suggestions: [],
      clearing: limits)
    #expect(needs.map(\.id) == ["clearing"] && HoldWords.news(limits) == "Captures now clear after 7 days")
    let b = SnapBench()
    defer { b.end() }
    b.s.noticedClearing()
    #expect(b.s.library.preferences.holdNoticed == true)
  }
}
