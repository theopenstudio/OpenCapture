import Foundation
import Testing

@testable import DictationCore

struct FilmNotesTests {
  let desk = FilmNotes.Display(id: 1, name: "Desk", width: 1920, height: 1080)
  let side = FilmNotes.Display(id: 2, name: "Side", width: 1080, height: 1920)

  @Test func itKeepsWhereThePointerWentAndNothingWhileItRests() {
    var log = PointerLog()
    log.films(desk, CGRect(x: 0, y: 0, width: 1, height: 1), at: 9.9)
    // Before the first picture: only the last one counts, as where it started.
    log.see(desk, x: 0.9, y: 0.9, at: 9.5)
    log.see(desk, x: 0.1, y: 0.2, at: 9.8)
    for step in 0..<50 { log.see(desk, x: 0.1, y: 0.2, at: 10 + Double(step) / 10) }
    // Faster than ten a second.
    for step in 0..<100 { log.see(desk, x: 0.2 + Double(step) / 1000, y: 0.2, at: 15 + Double(step) / 100) }
    log.see(side, x: 0.5, y: 0.5, at: 17)
    log.films(side, CGRect(x: 0, y: 0, width: 1, height: 1), at: 17.5)
    let notes = log.notes(from: 10)
    #expect(notes.displays == [desk, side])
    #expect(notes.pointer.first == .init(at: 0, display: 0, x: 0.1, y: 0.2))
    #expect(notes.pointer.last == .init(at: 7, display: 1, x: 0.5, y: 0.5))
    #expect((10...15).contains(notes.pointer.count))
    #expect(notes.pointer(at: 4)?.x == 0.1 && notes.pointer(at: 99)?.display == 1)
    #expect(notes.filmed.map(\.display) == [0, 1] && notes.filmed.map(\.at) == [0, 7.5])
  }
  @Test func aClickIsAlwaysKeptAndOneBeforeTheStartIsNot() {
    var log = PointerLog()
    log.click(desk, x: 0.5, y: 0.5, button: 0, at: 9)
    log.click(desk, x: 0.25, y: 0.75, button: 0, at: 11)
    log.click(desk, x: 0.25, y: 0.75, button: 0, at: 11.01)
    let notes = log.notes(from: 10)
    #expect(notes.clicked.map(\.at) == [1, 1.01] && notes.clicked[0].y == 0.75)
    #expect(PointerLog().notes(from: 0).pointer(at: 1) == nil)
  }
  @Test func linesEndWithASentenceOrALongBreath() {
    let speech = FilmSpeech([
      .init("Look", 0.2, 0.4), .init("here.", 0.5, 0.8), .init("This", 1, 1.2), .init("button", 1.3, 1.6),
      .init("goes", 4, 4.3), .init("away", 65.4, 65.9),
    ])
    #expect(speech.text == "Look here. This button goes away")
    #expect(speech.lines.map(\.text) == ["Look here.", "This button", "goes", "away"])
    #expect(speech.words[1] == .init("here.", 0.5, 0.8))
    var log = PointerLog()
    log.see(desk, x: 0.42, y: 0.31, at: 0)
    log.see(side, x: 0.5, y: 0.5, at: 3)
    log.click(desk, x: 0.42, y: 0.31, button: 0, at: 1.5)
    #expect(
      speech.timed(log.notes(from: 0)) == """
        [0:00] Look here. (pointer on Desk, 42% from the left, 31% from the top)
        [0:01] This button (pointer on Desk, 42% from the left, 31% from the top, 1 click)
        [0:04] goes (pointer on Side, 50% from the left, 50% from the top)
        [1:05] away (pointer on Side, 50% from the left, 50% from the top)
        """)
    #expect(speech.timed(nil).hasPrefix("[0:00] Look here.\n[0:01] This"))
    #expect(FilmSpeech().lines.isEmpty && FilmSpeech().text.isEmpty)
  }
  @Test func itReadsBackWhatItWrote() throws {
    var log = PointerLog()
    log.films(desk, CGRect(x: 0.25, y: 0, width: 0.5, height: 1), at: 0)
    log.see(desk, x: 0.123, y: 0.5, at: 0.5)
    let notes = log.notes(from: 0), speech = FilmSpeech([.init("Hi", 0, 0.3)])
    #expect(try JSONDecoder().decode(FilmNotes.self, from: JSONEncoder().encode(notes)) == notes)
    #expect(notes.filmed[0].part == CGRect(x: 0.25, y: 0, width: 0.5, height: 1))
    #expect(try JSONDecoder().decode(FilmSpeech.self, from: JSONEncoder().encode(speech)) == speech)
  }
}
