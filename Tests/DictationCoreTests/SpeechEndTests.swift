import Testing

@testable import DictationCore

/// Levels as a microphone gives them, ten a second.
private struct Room {
  var ear = SpeechEnd()
  var time = 0.0
  var heard = [SpeechEnd.Event]()
  mutating func play(_ seconds: Double, _ level: (Int) -> Double) {
    for i in 0..<Int((seconds * 10).rounded()) {
      time += 0.1
      if let event = ear.hear(level(i), at: time) { heard.append(event) }
    }
  }
  mutating func quiet(_ seconds: Double, at level: Double = -62) { play(seconds) { _ in level } }
  /// Loud and less loud, as syllables are.
  mutating func speak(_ seconds: Double, at level: Double = -24) {
    play(seconds) { [0, -3, -11, -1, -7][$0 % 5] + level }
  }
}

@Suite struct SpeechEndTests {
  @Test func aSentenceBeginsAndEndsAfterAPause() {
    var room = Room()
    room.quiet(2)
    room.speak(2)
    #expect(room.heard == [.began])
    room.quiet(0.6)
    #expect(room.heard == [.began])
    room.quiet(0.4)
    #expect(room.heard == [.began, .ended])
  }
  @Test func speakingRightAwayCounts() {
    var room = Room()
    room.speak(1)
    room.quiet(1.5)
    #expect(room.heard == [.began, .ended])
  }
  @Test func aShortPauseDoesNotEndIt() {
    var room = Room()
    room.quiet(1)
    room.speak(1)
    room.quiet(0.6)
    room.speak(1)
    #expect(room.heard == [.began])
  }
  @Test func itSaysHowLongTheSentenceHasBeenQuiet() {
    var room = Room()
    room.quiet(1)
    #expect(room.ear.quiet == 0)
    room.speak(1)
    #expect(room.ear.quiet < 0.2)
    room.quiet(0.5)
    #expect(room.ear.quiet >= 0.4 && room.ear.quiet < 0.8)
  }
  @Test func aClickOrAKeyPressIsNotSpeech() {
    var room = Room()
    for _ in 0..<10 {
      room.quiet(0.5)
      room.play(0.1) { _ in -15 }
    }
    #expect(room.heard.isEmpty)
  }
  @Test func aFanThatRunsIsNotSpeech() {
    var room = Room()
    room.quiet(20, at: -52)
    // It speeds up slowly.
    room.play(10) { -52 + Double($0) * 0.1 }
    #expect(room.heard.isEmpty)
  }
  @Test func aHumThatStartsAtOnceIsCalledNoiseAndThenIgnored() {
    var room = Room()
    room.quiet(2)
    room.quiet(20, at: -35)
    #expect(room.heard == [.began, .noise])
    // Speech over the hum still counts.
    room.speak(1, at: -12)
    room.quiet(1.5, at: -35)
    #expect(room.heard == [.began, .noise, .began, .ended])
  }
  @Test func theFloorFollowsAQuieterRoom() {
    var room = Room()
    room.quiet(2, at: -35)
    room.quiet(2, at: -70)
    room.speak(1, at: -40)
    room.quiet(1.5, at: -70)
    #expect(room.heard.suffix(2) == [.began, .ended])
  }
}
