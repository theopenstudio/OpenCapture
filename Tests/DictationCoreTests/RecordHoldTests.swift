import Foundation
import Testing

@testable import DictationCore

struct RecordHoldTests {
  private let record = BindingKey(10, 19), face = BindingKey(14, 19)
  private func held(_ chord: BindingKey) -> RecordHold {
    var hold = RecordHold()
    hold.press(chord, at: 100)
    return hold
  }
  @Test func aTapLeavesItRunningAndAHoldEndsIt() {
    for chord in [record, face] {
      for (time, effect) in [(100.05, nil), (100.34, nil), (100.36, .finish), (130, .finish)]
        as [(Double, RecordHold.Effect?)]
      {
        var hold = held(chord)
        let up = hold.handle(.up(19), at: time)
        // The record key is swallowed by whoever saw it go down.
        #expect(up.0 == effect && !up.1, "\(time)")
        #expect(hold.held == nil)
        let late = hold.handle(.flags(0), at: 200)
        #expect(late.0 == nil && !late.1)
      }
    }
  }
  @Test func anyOfItsModifiersComingUpLetsGo() {
    for (chord, left) in [(record, 2), (record, 8), (record, 0), (face, 10), (face, 12), (face, 6)] {
      var hold = held(chord)
      #expect(hold.handle(.flags(left), at: 101).0 == .finish, "\(left)")
      // The key itself comes up after that. It ends nothing a second time.
      #expect(hold.handle(.up(19), at: 101.1).0 == nil)
      var tap = held(chord)
      #expect(tap.handle(.flags(left), at: 100.1).0 == nil)
      #expect(tap.handle(.up(19), at: 104).0 == nil)
    }
  }
  @Test func moreModifiersOtherKeysAndClicksDoNotEndIt() {
    var hold = held(record)
    for event in [
      KeyEvent.flags(14), .flags(10), .down(19, 10, true), .down(0, 10, false), .up(0), .pointer,
    ] {
      let (effect, ours) = hold.handle(event, at: 105)
      #expect(effect == nil && !ours, "\(event)")
    }
    #expect(hold.handle(.up(19), at: 106).0 == .finish)
  }
  @Test func spaceLocksOnceAndNeverReachesTheAppInFront() {
    for time in [100.1, 104] {
      var hold = held(record)
      let space = hold.handle(.down(49, 10, false), at: time)
      #expect(space.0 == .lock && space.1)
      let again = hold.handle(.down(49, 10, true), at: time + 0.6)
      #expect(again.0 == nil && again.1)
      #expect(hold.handle(.up(19), at: time + 1).0 == nil)
      // Its repeats and release stay ours after the record keys are up.
      #expect(hold.handle(.down(49, 0, true), at: time + 1.1).1)
      #expect(hold.handle(.up(49), at: time + 1.2).1)
      // The next one is typed text.
      #expect(!hold.handle(.down(49, 0, false), at: time + 2).1 && !hold.handle(.up(49), at: time + 2).1)
    }
  }
  @Test func escapeCancelsAndIsSwallowed() {
    var hold = held(face)
    // ⌥⌘Esc would open Force Quit.
    let escape = hold.handle(.down(53, 14, false), at: 103)
    #expect(escape.0 == .cancel && escape.1)
    #expect(hold.handle(.up(53), at: 103.1).1 && hold.handle(.up(19), at: 103.2).0 == nil)
    var other = held(record)
    let own = other.handle(.down(7, 11, false), at: 103, cancel: .init(1, 7))
    #expect(own.0 == .cancel && own.1)
  }
  @Test func withoutAHoldNothingIsOurs() {
    var hold = RecordHold()
    for event in [KeyEvent.down(49, 0, false), .up(49), .down(53, 0, false), .flags(10), .up(19)] {
      let (effect, ours) = hold.handle(event, at: 5)
      #expect(effect == nil && !ours)
    }
  }
  /// Some keyboards lose a release. The next press of Space must not be swallowed for it.
  @Test func aLostReleaseOfSpaceIsForgotten() {
    var hold = held(record)
    _ = hold.handle(.down(49, 10, false), at: 101)
    #expect(!hold.handle(.down(49, 0, false), at: 110).1 && !hold.handle(.up(49), at: 110.1).1)
  }
  @Test func anotherRecordKeyTakesTheHoldOver() {
    var hold = held(record)
    hold.press(.init(9, 20), at: 102)
    #expect(hold.handle(.up(19), at: 103).0 == nil && hold.handle(.up(20), at: 103).0 == .finish)
  }
}
