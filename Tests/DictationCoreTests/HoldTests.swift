import Foundation
import Testing

@testable import DictationCore

struct HoldTests {
  struct Driver {
    var r = HoldShortcut()
    var phase = Phase.idle, locked = false
    var start = BindingKey(10)
    var cancel = BindingKey.escape
    mutating func event(_ e: KeyEvent) -> (HoldEffect?, Bool) {
      r.handle(
        e, phase: phase, locked: locked, start: start, lock: .init(10, 49), cancel: cancel)
    }
  }
  @Test func releaseEitherModifierFinishesOnce() {
    for remaining in [2, 8, 0] {
      var d = Driver()
      _ = d.event(.flags(2))
      let armed = d.event(.flags(10))
      #expect(armed.0 == .arm)
      let active = d.r.fire()
      #expect(active == .start)
      d.phase = .recording
      let released = d.event(.flags(remaining))
      #expect(released.0 == .finish)
      let rest = d.event(.flags(0))
      #expect(rest.0 == nil)
    }
  }
  @Test func lockWorksBeforeAndAfterMicStarts() {
    for quick in [true, false] {
      var d = Driver()
      _ = d.event(.flags(10))
      if !quick {
        _ = d.r.fire()
        d.phase = .recording
      }
      let lock = d.event(.down(49, 10, false))
      #expect(lock.0 == .lock)
      #expect(lock.1)
      d.phase = .recording
      d.locked = true
      let repeated = d.event(.down(49, 10, true))
      #expect(repeated.0 == nil && repeated.1)
      _ = d.event(.up(49))
      let release = d.event(.flags(0))
      #expect(release.0 == nil)
      let arm = d.event(.flags(10))
      #expect(arm.0 == nil)
      let end = d.event(.flags(2))
      #expect(end.0 == .finish)
    }
  }
  @Test func unrelatedChordDisarmsPendingButDoesNotCancelRunningCapture() {
    for late in [true, false] {
      var d = Driver()
      _ = d.event(.flags(2))
      _ = d.event(.flags(10))
      if late {
        _ = d.r.fire()
        d.phase = .recording
      }
      let out = d.event(.down(8, 10, false))
      #expect(out.0 == (late ? nil : .disarm))
      #expect(!out.1)
      _ = d.event(.up(8))
      let release = d.event(.flags(0))
      #expect(release.0 == (late ? .finish : nil))
      let obsolete = d.r.fire()
      #expect(obsolete == nil)
    }
  }
  @Test func extraModifierAndPointerDoNotInterruptRunningCapture() {
    var d = Driver()
    _ = d.event(.flags(10))
    _ = d.r.fire()
    d.phase = .recording
    let pointer = d.event(.pointer)
    #expect(pointer.0 == nil && !pointer.1)
    let modifier = d.event(.flags(14))
    #expect(modifier.0 == nil && !modifier.1)
    let typed = d.event(.down(36, 14, false))
    #expect(typed.0 == nil && !typed.1)
    #expect(d.event(.flags(6)).0 == .finish)
  }
  @Test func releasedBeforeArmingDoesNotStartLater() {
    var d = Driver()
    _ = d.event(.flags(10))
    let release = d.event(.flags(0))
    #expect(release.0 == .disarm)
    let late = d.r.fire()
    #expect(late == nil)
  }
  @Test func escapeDiscardsHoldAndLockedTakeWithoutFinishingOnRelease() {
    for phase in [Phase.recording, .paused] {
      var d = Driver()
      d.cancel = .init(8, 51)
      d.phase = phase
      d.locked = true
      _ = d.event(.flags(10))
      let cancelled = d.event(.down(53, 10, false))
      #expect(cancelled.0 == .cancel && cancelled.1)
      d.phase = .idle
      #expect(d.event(.up(53)).1)
      #expect(d.event(.flags(0)).0 == nil)
    }
    var d = Driver()
    _ = d.event(.flags(10))
    _ = d.r.fire()
    d.phase = .recording
    let cancelled = d.event(.down(53, 10, false))
    #expect(cancelled.0 == .cancel && cancelled.1)
    #expect(d.event(.flags(0)).0 == nil)
  }
  @Test func secureInputRegistersOnlyTheKeysTheTapCannotSee() {
    let custom: [Action: BindingKey] = [
      .toggle: .init(3), .lock: .init(3, 49), .cancel: .escape, .recall: .init(9, 9),
    ]
    func chords(_ phase: Phase, holding: Bool = true) -> [BindingKey] {
      SecureInputChords.needed(phase: phase, holding: holding, bindings: custom)
    }
    #expect(chords(.idle) == [.init(3, 49), .init(9, 9)])
    #expect(chords(.recording) == [.init(3, 49), .escape, .init(3, 53)])
    // Hands-free works while the last take is being worked on.
    #expect(chords(.cleaning) == [.init(3, 49), .escape, .init(3, 53)])
    #expect(
      SecureInputChords.needed(
        phase: .idle, holding: false, bindings: [.toggle: .init(2, 49), .lock: .init(16, 49)])
        == [.init(2, 49)])
  }
  @Test func registeredSpaceLocksAHoldAndReleaseDoesNotFinish() {
    // Under Secure Input the modifiers come from the tap and Space from the system.
    var d = Driver()
    _ = d.event(.flags(10))
    _ = d.r.fire()
    d.phase = .recording
    #expect(d.event(.down(49, 10, false)).0 == .lock)
    _ = d.event(.up(49))
    d.locked = true
    #expect(d.event(.flags(0)).0 == nil)
  }
  @Test func lockWithAllKeysReportedTogether() {
    var d = Driver()
    let combo = d.event(.down(49, 10, false))
    #expect(combo.0 == .lock && combo.1)
  }
  @Test func customNonModifierPushToTalk() {
    var d = Driver()
    d.start = .init(2, 49)
    _ = d.event(.flags(2))
    let press = d.event(.down(49, 2, false))
    #expect(press.0 == .arm && press.1)
    _ = d.r.fire()
    let up = d.event(.up(49))
    #expect(up.0 == .finish && up.1)
  }
  @Test func extraModifierAndClickDisarm() {
    for input in [KeyEvent.flags(14), .pointer] {
      var d = Driver()
      _ = d.event(.flags(10))
      let cancelled = d.event(input)
      #expect(cancelled.0 == .disarm && !cancelled.1)
      let released = d.event(.flags(0))
      #expect(released.0 == nil)
    }
  }
}

@Test func theCancelKeysAreHeardWhileWordsAreChanging() {
  let own = BindingKey(1, 47)
  let bindings: [Action: BindingKey] = [.cancel: own, .toggle: .init(10)]
  for key in [BindingKey.escape, own] {
    var router = ShortcutRouter()
    let press = KeyEvent.down(key.key!, key.mods, false)
    #expect(router.handle(press, time: 0, phase: .idle, bindings: bindings).1 == false)
    _ = router.handle(.up(key.key!), time: 0, phase: .idle, bindings: bindings)
    #expect(
      router.handle(press, time: 1, phase: .idle, bindings: bindings, changing: true)
        == (.cancel, true))
  }
  let held = SecureInputChords.needed(phase: .idle, holding: true, bindings: bindings)
  #expect(!held.contains(.escape) && !held.contains(own))
  let changing = SecureInputChords.needed(
    phase: .idle, holding: true, bindings: bindings, changing: true)
  #expect(changing.contains(.escape) && changing.contains(own))
}

/// The highlight key: held along with a recording, and never in the way of anything else.
struct HighlightKeyTests {
  private final class Keys {
    var hold = HighlightHold(), recording = true, key: BindingKey? = BindingKey(1)
    var change: Bool?
    func on(_ event: KeyEvent, keeps: Bool = false) -> Bool {
      change = hold.handle(event, key: key, beside: 10, recording: recording, keeps: keeps)
      return hold.isOn
    }
    func reset() -> Bool { hold.reset() }
  }
  @Test func itIsOnWhileItIsHeldAloneOrWithTheKeysToTalk() {
    for beside in [0, 10] {
      let k = Keys()
      #expect(!k.on(.flags(beside)))
      #expect(k.on(.flags(beside | 1)))
      #expect(k.change == true)
      #expect(k.on(.flags(beside | 1)) && k.change == nil)
      #expect(!k.on(.flags(beside)))
      #expect(k.on(.flags(beside | 1)))
    }
  }
  @Test func outsideARecordingItIsNothing() {
    let k = Keys()
    k.recording = false
    #expect(!k.on(.flags(1)))
    // Down before the recording began, as in ⌃⌥⌘D. It counts from the next press.
    k.recording = true
    #expect(!k.on(.flags(11)) && !k.on(.flags(10)) && k.on(.flags(11)))
    k.key = nil
    #expect(!k.on(.flags(1)))
  }
  @Test func otherShortcutsWithTheSameModifierStopIt() {
    // ⌃C and ⌃⇧A. After those the key has to come up first.
    for event in [KeyEvent.down(8, 1, false)] {
      let k = Keys()
      #expect(k.on(.flags(1)) && !k.on(event) && !k.on(.up(8)) && !k.on(.flags(1)))
      #expect(!k.on(.flags(0)) && k.on(.flags(1)))
    }
    var k = Keys()
    #expect(k.on(.flags(1)) && !k.on(.flags(5)) && !k.on(.down(0, 5, false)) && !k.on(.flags(1)))
    // Space that goes hands-free is part of the recording.
    k = Keys()
    #expect(k.on(.flags(11)) && k.on(.down(49, 11, false), keeps: true) && k.on(.flags(1)))
    #expect(k.reset() && !k.hold.isOn && !k.reset())
  }
  /// ⇧ is the key, so it is pressed all the time for something else.
  @Test func typingWithShiftNeverHighlights() {
    #expect(HighlightShortcut.standard == BindingKey(4))
    for beside in [0, 10] {
      // A capital letter and an arrow that selects: it goes at once and stays away until ⇧ comes
      // up, also for the letters that follow.
      for event in [KeyEvent.down(0, beside | 4, false), .down(123, beside | 4, false)] {
        let k = Keys()
        k.key = .init(4)
        _ = k.on(.flags(beside))
        #expect(k.on(.flags(beside | 4)) && !k.on(event) && k.change == false)
        #expect(!k.on(event) && !k.on(.up(0)) && !k.on(.flags(beside | 4)))
        #expect(!k.on(.flags(beside)))
      }
    }
    // ⇧⌘2 and ⌥⇧⌘2 take and film. ⌃⇧A is for a session.
    for chord in [[4, 12], [8, 12], [4, 6, 14], [10, 14], [4, 5], [1, 5]] {
      let k = Keys()
      k.key = .init(4)
      for mods in chord { _ = k.on(.flags(mods)) }
      #expect(!k.on(.down(19, chord.last!, false)), "\(chord)")
      for mods in chord.reversed() { #expect(!k.on(.flags(mods)), "\(chord)") }
    }
    // A key that was already down and repeats is typing too.
    let k = Keys()
    k.key = .init(4)
    #expect(k.on(.flags(4)) && !k.on(.down(0, 4, true)))
  }
  /// People click while they show something, so a click or a scroll ends nothing.
  @Test func aClickWhileRecordingKeepsItOn() {
    let k = Keys()
    k.key = .init(4)
    #expect(k.on(.flags(4)))
    #expect(k.on(.pointer) && k.change == nil && k.on(.pointer))
    #expect(!k.on(.down(0, 4, false)) && !k.on(.pointer))
    // Before a recording, ⇧click is another app's, and ⇧ has to come up.
    let early = Keys()
    early.key = .init(4)
    early.recording = false
    _ = early.on(.flags(4))
    _ = early.on(.pointer)
    early.recording = true
    #expect(!early.on(.flags(4)) && !early.hold.isOn)
    let began = early.hold.began(key: .init(4), beside: 10)
    #expect(!began)
  }
  /// ⌥⌘ and ⇧ together start a recording that highlights, and they are also the start of ⌥⇧⌘2.
  @Test func shiftHeldWithTheKeysToTalkStillGivesWayToAShortcut() {
    var hold = HighlightHold()
    _ = hold.handle(.flags(14), key: .init(4), beside: 10, recording: false)
    #expect(hold.began(key: .init(4), beside: 10) && hold.isOn)
    #expect(hold.handle(.down(19, 14, false), key: .init(4), beside: 10, recording: true) == false)
    #expect(!hold.began(key: .init(4), beside: 10) && !hold.isOn)
  }
  @Test func aKeyOfTheRecordingItselfIsRefused() {
    let usual = BindingKey.defaults
    #expect(HighlightShortcut.isFree(BindingKey(1), usual) && HighlightShortcut.isFree(BindingKey(5), usual))
    for taken in [BindingKey(2), BindingKey(8), BindingKey(3), BindingKey(1, 8), BindingKey(0)] {
      #expect(!HighlightShortcut.isFree(taken, usual))
    }
    #expect(HighlightShortcut.resolve(chosen: nil, bindings: usual) == BindingKey(4))
    // A key somebody chose stays, also the ⌃ that was the usual one before.
    #expect(HighlightShortcut.resolve(chosen: BindingKey(1), bindings: usual) == BindingKey(1))
    // ⇧ is part of the recording keys: ⌃, then ⌥.
    let shift: [Action: BindingKey] = [.toggle: .init(12), .lock: .init(12, 49)]
    #expect(HighlightShortcut.resolve(chosen: nil, bindings: shift) == BindingKey(1))
    #expect(HighlightShortcut.resolve(chosen: BindingKey(4), bindings: shift) == BindingKey(1))
    let both: [Action: BindingKey] = [.toggle: .init(5), .lock: .init(5, 49)]
    #expect(HighlightShortcut.resolve(chosen: nil, bindings: both) == BindingKey(2))
  }
  /// The hold to talk, with the highlight key pressed in the middle of it.
  @Test func addingItChangesNothingAboutTheHold() {
    var hold = HoldShortcut()
    func pass(_ event: KeyEvent, _ phase: Phase, locked: Bool = false) -> (HoldEffect?, Bool) {
      hold.handle(
        event, phase: phase, locked: locked, start: .init(10), lock: .init(10, 49), cancel: .escape,
        beside: 1)
    }
    func fire() -> HoldEffect? { hold.fire() }
    func begin() {
      hold = HoldShortcut()
      #expect(pass(.flags(10), .idle).0 == .arm && fire() == .start)
      #expect(pass(.flags(11), .recording) == (nil, false))
    }
    // Let go in any order: it finishes once.
    for rest in [[10, 2, 0], [3, 1, 0], [9, 8, 0]] {
      begin()
      #expect(rest.map { pass(.flags($0), .recording).0 }.compactMap { $0 } == [.finish])
    }
    // Space goes hands-free and Escape cancels, with ⌃ still down.
    begin()
    #expect(pass(.down(49, 11, false), .recording) == (.lock, true))
    begin()
    #expect(pass(.down(53, 11, false), .recording) == (.cancel, true))
    // Hands-free, a tap of the keys to talk finishes while ⌃ is held.
    hold = HoldShortcut()
    _ = pass(.flags(1), .recording, locked: true)
    _ = pass(.flags(11), .recording, locked: true)
    #expect(pass(.flags(1), .recording, locked: true).0 == .finish)
    // Before a recording ⌃ is the start of another shortcut, such as ⌃⌥⌘D.
    hold = HoldShortcut()
    #expect(pass(.flags(10), .idle).0 == .arm && pass(.flags(11), .idle).0 == nil)
    #expect(pass(.down(2, 11, false), .idle).0 == .disarm && fire() == nil)
    // On its own it starts one, in any order.
    for order in [[11], [1, 11], [2, 3, 11]] {
      hold = HoldShortcut()
      #expect(order.compactMap { pass(.flags($0), .idle).0 } == [.arm] && fire() == .start)
    }
  }
}

struct HighlightNoteTests {
  @Test func itComesWhenThePointerGoesSomewhereAndLeavesWhenItRests() {
    var note = HighlightNote()
    func see(_ x: CGFloat, _ time: Double, _ wanted: Bool = true) -> Bool {
      note.see(CGPoint(x: x, y: 0), at: time, wanted: wanted)
    }
    #expect(!see(0, 0) && !see(30, 0.2) && !see(10, 0.3) && see(41, 0.5))
    // Still there for a moment, and a hand that trembles does not keep it.
    #expect(see(41, 1.9) && !see(42, 2.0) && !see(60, 2.2) && see(90, 2.4))
    // Highlighting: gone at once, and it starts from nothing afterwards.
    #expect(!see(95, 2.5, false) && !see(95, 2.6) && !see(120, 2.7) && see(140, 2.8))
  }
  @Test func aSlowDriftIsNotAMove() {
    var note = HighlightNote(), shown = false
    for step in 0..<40 {
      shown = note.see(CGPoint(x: Double(step) * 5, y: 0), at: Double(step) * 1.6, wanted: true) || shown
    }
    #expect(!shown)
  }
  @Test func itStaysWholeOnTheDisplayOfThePointer() {
    let size = CGSize(width: 140, height: 24)
    for screen in [CGRect(x: 0, y: 0, width: 1440, height: 900), CGRect(x: -1920, y: -400, width: 1920, height: 1080)] {
      let middle = CGPoint(x: screen.midX, y: screen.midY)
      let usual = HighlightNote.place(size, pointer: middle, screen: screen)
      // Close to the pointer, below and to the right, clear of the arrow.
      #expect((8...16).contains(usual.minX - middle.x) && (14...22).contains(middle.y - usual.maxY))
      // At the right and the foot of the display it goes to the other side.
      let corner = CGPoint(x: screen.maxX - 30, y: screen.minY + 20)
      let flipped = HighlightNote.place(size, pointer: corner, screen: screen)
      #expect(flipped.maxX < corner.x && flipped.minY > corner.y)
      for x in [screen.minX, screen.midX, screen.maxX - 1] {
        for y in [screen.minY, screen.minY + 60, screen.midY, screen.maxY - 1] {
          let place = HighlightNote.place(size, pointer: CGPoint(x: x, y: y), screen: screen)
          #expect(screen.contains(place) && !place.contains(CGPoint(x: x, y: y)))
        }
      }
    }
  }
}

/// Two quick taps of the highlight key ask for a picture.
struct HighlightTapsTests {
  private let shift = BindingKey(4)
  private func fired(_ events: [(Double, KeyEvent)], beside: Int = 10, recording: Bool = true) -> Int {
    var taps = HighlightTaps()
    return events.filter {
      taps.handle($0.1, at: $0.0, key: shift, beside: beside, recording: recording)
    }.count
  }
  private func tap(_ at: Double, held: Int = 0, for length: Double = 0.1) -> [(Double, KeyEvent)] {
    [(at, .flags(held | 4)), (at + length, .flags(held))]
  }

  @Test func twoQuickTapsAreOnePicture() {
    #expect(fired(tap(0) + tap(0.3)) == 1)
    // Also while the keys to talk are down.
    #expect(fired(tap(0, held: 10) + tap(0.3, held: 10)) == 1)
    #expect(fired(tap(0, held: 2) + tap(0.3, held: 2)) == 1)
    // Four taps are two pictures, and three are one.
    #expect(fired(tap(0) + tap(0.2) + tap(0.4) + tap(0.6)) == 2)
    #expect(fired(tap(0) + tap(0.2) + tap(0.4)) == 1)
  }
  @Test func slowTapsAndHoldsAreNone() {
    #expect(fired(tap(0, for: 0.4) + tap(0.5)) == 0)
    #expect(fired(tap(0) + tap(0.3, for: 0.4)) == 0)
    // Too long between them. The second one starts again.
    #expect(fired(tap(0) + tap(0.6)) == 0)
    #expect(fired(tap(0) + tap(0.6) + tap(0.8)) == 1)
    #expect(fired(tap(0)) == 0)
  }
  @Test func typingClickingAndScrollingAreNone() {
    let capital: [(Double, KeyEvent)] = [(0, .flags(4)), (0.05, .down(0, 4, false)), (0.1, .up(0)), (0.15, .flags(0))]
    let twice = capital + capital.map { ($0.0 + 0.2, $0.1) }
    #expect(fired(twice) == 0)
    // A capital letter after one tap, and between two.
    #expect(fired(tap(0) + capital.map { ($0.0 + 0.2, $0.1) }) == 0)
    #expect(fired(tap(0) + [(0.15, .down(8, 0, false)), (0.18, .up(8))] + tap(0.25)) == 0)
    // ⇧ and an arrow, and a ⇧ click or a scroll.
    let arrow: [(Double, KeyEvent)] = [(0, .flags(4)), (0.05, .down(123, 4, false)), (0.1, .flags(0))]
    #expect(fired(arrow + arrow.map { ($0.0 + 0.2, $0.1) }) == 0)
    let click: [(Double, KeyEvent)] = [(0, .flags(4)), (0.05, .pointer), (0.1, .flags(0))]
    #expect(fired(click + click.map { ($0.0 + 0.2, $0.1) }) == 0)
    #expect(fired(tap(0) + [(0.15, .pointer)] + tap(0.25)) == 0)
  }
  @Test func anotherModifierMakesItAnotherShortcut() {
    #expect(fired(tap(0, held: 1) + tap(0.3, held: 1), beside: 0) == 0)
    #expect(fired(tap(0, held: 8) + tap(0.3), beside: 2) == 0)
    #expect(fired(tap(0) + [(0.15, .flags(8)), (0.18, .flags(0))] + tap(0.25), beside: 0) == 0)
  }
  @Test func outsideARecordingItIsNothing() {
    #expect(fired(tap(0) + tap(0.3), recording: false) == 0)
    // A first tap from before the recording does not count.
    var taps = HighlightTaps()
    var count = 0
    for (time, event) in tap(0) {
      if taps.handle(event, at: time, key: shift, beside: 0, recording: false) { count += 1 }
    }
    for (time, event) in tap(0.3) {
      if taps.handle(event, at: time, key: shift, beside: 0, recording: true) { count += 1 }
    }
    #expect(count == 0)
    // Without a key there is nothing to tap.
    var none = HighlightTaps()
    for (time, event) in tap(0) + tap(0.3) {
      let took = none.handle(event, at: time, key: nil, beside: 0, recording: true)
      #expect(!took)
    }
  }
}

/// The tray over the stack of captures.
struct TrayHoverTests {
  @Test func restingOpensItAndLeavingClosesItAfterAMoment() {
    var tray = TrayHover()
    tray.pointer(inside: true, at: 1)
    tray.look(at: 1.1, held: false)
    #expect(!tray.isOpen)
    tray.look(at: 1.15, held: false)
    #expect(tray.isOpen && tray.due == nil)
    tray.pointer(inside: false, at: 2)
    tray.look(at: 2.2, held: false)
    #expect(tray.isOpen)
    // Back within the moment, so it stays.
    tray.pointer(inside: true, at: 2.25)
    tray.look(at: 3, held: false)
    #expect(tray.isOpen)
    tray.pointer(inside: false, at: 3)
    tray.look(at: 3.3, held: false)
    #expect(!tray.isOpen)
  }
  @Test func passingOverItDoesNotOpenIt() {
    var tray = TrayHover()
    tray.pointer(inside: true, at: 1)
    tray.pointer(inside: false, at: 1.1)
    tray.look(at: 2, held: false)
    #expect(!tray.isOpen && tray.due == nil)
  }
  @Test func itStaysWhileSomethingIsDraggedOrChosen() {
    var tray = TrayHover()
    tray.pointer(inside: true, at: 0)
    tray.look(at: 0.2, held: false)
    tray.pointer(inside: false, at: 1)
    tray.look(at: 1.3, held: true)
    tray.look(at: 9, held: true)
    #expect(tray.isOpen)
    tray.look(at: 9.3, held: false)
    #expect(!tray.isOpen)
  }
  @Test func aClickKeepsItUntilTheNextClick() {
    var tray = TrayHover()
    tray.pointer(inside: true, at: 0)
    tray.click()
    #expect(tray.isOpen && tray.isPinned)
    tray.pointer(inside: false, at: 1)
    tray.look(at: 60, held: false)
    #expect(tray.isOpen)
    tray.pointer(inside: true, at: 61)
    tray.click()
    #expect(!tray.isOpen)
    // The pointer still rests there, and it stays closed until it comes back.
    tray.look(at: 70, held: false)
    #expect(!tray.isOpen)
    tray.pointer(inside: false, at: 71)
    tray.pointer(inside: true, at: 72)
    tray.look(at: 72.2, held: false)
    #expect(tray.isOpen && !tray.isPinned)
  }
}
