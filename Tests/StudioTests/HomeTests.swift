import DictationCore
import Foundation
import Testing

@testable import Studio

struct HomeTests {
  private var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
  }
  private func at(_ hour: Int, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 12, day: 7, hour: hour, minute: minute))!
  }
  private func corrected(_ clean: String, _ right: String) -> Entry {
    var e = Entry(
      raw: clean, clean: clean, model: "", mode: .light, profile: .standard, application: "Mail",
      seconds: 1, asrSeconds: 0, cleanSeconds: 0, dictionary: [], instruction: "")
    e.correction = right
    return e
  }

  @Test func greetingFollowsTheClock() {
    #expect(HomeFacts.greeting(at(4, 59), calendar: utc) == "Good evening.")
    #expect(HomeFacts.greeting(at(5), calendar: utc) == "Good morning.")
    #expect(HomeFacts.greeting(at(12), calendar: utc) == "Good afternoon.")
    #expect(HomeFacts.greeting(at(18), calendar: utc) == "Good evening.")
  }
  @Test func whatStopsTheAppComesFirst() {
    let draft = Draft(kind: .speech, reason: .cancelled, made: at(9), seconds: 20)
    let held = Shelf(text: "Move this", shots: []), term = Term("clod", "Claude")
    let all = HomeFacts.needs(
      mic: false, access: false, keys: false, model: true, drafts: [draft], held: held, suggestions: [term])
    // Without Accessibility the keyboard cannot be asked for yet.
    #expect(all.map(\.id) == [
      "Microphone", "Accessibility", "model", draft.id.uuidString, held.id.uuidString, HomeFacts.key(term),
    ])
    let keys = HomeFacts.needs(
      mic: true, access: true, keys: false, model: false, drafts: [], held: Shelf(text: "", shots: []),
      suggestions: [])
    #expect(keys.map(\.id) == ["Keyboard"])
    #expect(HomeFacts.needs(
      mic: true, access: true, keys: true, model: false, drafts: [], held: nil, suggestions: []).isEmpty)
  }
  @Test func aWordThatWasTurnedDownOrAddedIsNotSuggestedAgain() throws {
    var library = Library()
    library.terms = []
    library.entries = [corrected("ask clod now", "ask Claude now"), corrected("tell clod this", "tell Claude this")]
    let term = try #require(HomeFacts.suggestions(library).first)
    #expect(term.written == "Claude")
    var turnedDown = library
    turnedDown.preferences.ignoredTerms = [HomeFacts.key(term)]
    #expect(HomeFacts.suggestions(turnedDown).isEmpty)
    library.terms = [Term(term.spoken.uppercased(), "Claude")]
    #expect(HomeFacts.suggestions(library).isEmpty)
  }
  @Test func theDayIsAsLongAsItNeedsToBe() {
    #expect(DayPlan.hour(at(9, 30), calendar: utc) == 9.5)
    #expect(DayPlan.span([], now: at(12), calendar: utc) == 8...18)
    #expect(DayPlan.span([at(6, 50)], now: at(21, 5), calendar: utc) == 6...22)
    #expect(DayPlan.span([at(0, 5)], now: at(23, 59), calendar: utc) == 0...24)
    #expect(DayPlan.labels(8...18, room: 1000) == Array(8..<18))
    #expect(DayPlan.labels(0...24, room: 480) == [0, 3, 6, 9, 12, 15, 18, 21])
  }
  @Test func capturesThatWouldLieOnEachOtherShareAPlace() {
    let items = [9, 9, 12].map { hour -> Capture in
      var e = corrected("a", "b")
      e.date = at(hour)
      return .words(e)
    }
    let groups = DayPlan.groups(
      items, x: { CGFloat(DayPlan.hour($0.made, calendar: utc)) * 20 }, width: { CGFloat($0.count) * 30 })
    #expect(groups.map(\.items.count) == [2, 1] || groups.map(\.items.count) == [3])
    #expect(groups.flatMap(\.items).map(\.id) == items.map(\.id))
    let wide = DayPlan.groups(
      items, x: { CGFloat(DayPlan.hour($0.made, calendar: utc)) * 100 }, width: { CGFloat($0.count) * 30 })
    #expect(wide.map(\.items.count) == [2, 1])
    #expect(wide.map(\.x) == [900, 1200])
    // The newest ends at now. When that pushes it onto the one before, they share a place.
    let late = DayPlan.groups(
      items, x: { CGFloat(DayPlan.hour($0.made, calendar: utc)) * 100 }, width: { CGFloat($0.count) * 30 },
      from: 74, to: 1205)
    #expect(late.map(\.x) == [900, 1175])
    let tight = DayPlan.groups(
      items, x: { CGFloat(DayPlan.hour($0.made, calendar: utc)) * 10 }, width: { CGFloat($0.count) * 30 },
      from: 74, to: 125)
    #expect(tight.map(\.items.count) == [3] && tight.map(\.x) == [74])
  }
  /// Settings saved by an older version have no look in them. They have to load, and the window is dark.
  @Test func olderSettingsStillLoad() throws {
    var json = try #require(
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(Preferences())) as? [String: Any])
    json["appearance"] = nil
    json["ignoredTerms"] = nil
    let old = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(old.appearance == nil && old.ignoredTerms == nil)
    var new = old
    new.appearance = .mac
    #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(new)).appearance == .mac)
  }
}

@MainActor struct WindowSearchTests {
  @Test func workOverTheLibraryIsDoneOncePerChange() {
    let b = SnapBench(), s = b.s, memo = Memo<Int, Int>()
    defer { b.end() }
    var made = 0
    func count() -> Int {
      memo(s.libraryVersion) {
        made += 1
        return s.library.entries.count
      }
    }
    #expect(count() == 0 && count() == 0 && made == 1)
    s.library.entries.append(WindowScene.entry("Hello", "Mail", 1, Date()))
    #expect(count() == 1 && count() == 1 && made == 2)
  }
  @Test func theDraftCardSaysWhichMicrophoneOrHowLong() {
    let now = Date(), new = Draft(kind: .speech, reason: .noWords, made: now, seconds: 12)
    let silent = SlimBox.drafted(Studio.unheard("MacBook Pro Microphone"), new, now: now)
    #expect(silent.title == "No speech heard" && silent.detail == "MacBook Pro Microphone")
    #expect(SlimBox.drafted(Studio.drafted, new, now: now).detail == "12 s of speech")
    let old = Draft(kind: .speech, reason: .cancelled, made: now.addingTimeInterval(-900), seconds: 99)
    #expect(SlimBox.drafted("Couldn't transcribe this recording", old, now: now).detail.isEmpty)
  }
  @Test func findsCapturesSettingsFeaturesAndPages() throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    try WindowScene.fill(s)
    #expect(WindowSearch.find("  ", in: s).map(\.name) == ["Go to"])
    #expect(WindowSearch.find("", in: s)[0].findings.map(\.title).contains("Drafts"))
    let map = WindowSearch.find("printer", in: s)
    #expect(map.first { $0.name == "Captures" }?.findings.count == 1)
    let look = WindowSearch.find("appearance", in: s).first { $0.name == "Settings" }
    #expect(look?.findings.first?.target == .setting(.general, "Appearance"))
    #expect(WindowSearch.find("rename", in: s).contains { $0.name == "Features" })
    #expect(WindowSearch.find("hist", in: s).first?.findings.first?.target == .page(.history))
    #expect(WindowSearch.find("zzqqy", in: s).isEmpty)
    #expect(WindowSearch.find("the", in: s).allSatisfy { $0.findings.count <= WindowSearch.most })
  }
  @Test func openingAResultGoesThere() throws {
    let b = SnapBench(), s = b.s
    defer { b.end() }
    try WindowScene.fill(s)
    s.open(.setting(.snap, "Save pictures in"))
    #expect(s.page == .settings && s.openSection == "Screen Snap" && s.openSetting == "Save pictures in")
    s.open(.capture("x"))
    #expect(s.page == .drive && s.driveItem == "x")
    s.open(.page(.dictionary))
    #expect(s.page == .dictionary)
    s.open(.feature("drive"))
    #expect(s.page == .features)
  }
}
