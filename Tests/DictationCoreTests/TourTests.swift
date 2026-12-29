import CoreGraphics
import Testing

@testable import DictationCore

private let everything = TourFacts()
private func tour(_ facts: TourFacts = everything, from: TourStep? = nil) -> Tour {
  Tour(facts, at: 0, from: from)
}
/// The event that finishes a step.
private func finisher(_ step: TourStep) -> TourEvent? {
  switch step {
  case .talk: .spoke(handsFree: false, pictures: 0)
  case .bar: .spoke(handsFree: true, pictures: 0)
  case .snap: .snapped
  case .show: .spoke(handsFree: false, pictures: 1)
  case .paste: .pasted
  case .ready: nil
  }
}

struct TourStepTests {
  @Test func everyStepIsThereWithAllShortcuts() {
    #expect(tour().steps == [.talk, .bar, .snap, .show, .paste, .ready])
    #expect(tour().step == .talk && tour().place == 0)
  }
  @Test func aStepWhoseShortcutIsEmptyIsLeftOut() {
    #expect(tour(TourFacts(highlightKey: false)).steps == [.talk, .bar, .snap, .paste, .ready])
    #expect(tour(TourFacts(snapKey: false)).steps == [.talk, .bar, .show, .paste, .ready])
    #expect(tour(TourFacts(pasteKey: false)).steps == [.talk, .bar, .snap, .show, .ready])
    #expect(
      tour(TourFacts(highlightKey: false, snapKey: false, pasteKey: false)).steps
        == [.talk, .bar, .ready])
  }
  @Test func aMissingPermissionIsAskedForByTheStepThatNeedsIt() {
    let none = TourFacts(microphone: false, accessibility: false, screen: false)
    #expect(tour(none).steps.count == 6)
    #expect(TourStep.talk.need(none) == .microphone)
    #expect(TourStep.talk.need(TourFacts(accessibility: false)) == .accessibility)
    #expect(TourStep.bar.need(TourFacts(microphone: false)) == .microphone)
    #expect(TourStep.snap.need(none) == .accessibility)
    #expect(TourStep.snap.need(TourFacts(screen: false)) == .screen)
    #expect(TourStep.snap.need(TourFacts(microphone: false)) == nil)
    #expect(TourStep.show.need(TourFacts(screen: false)) == .screen)
    #expect(TourStep.paste.need(TourFacts(accessibility: false)) == .accessibility)
    #expect(TourStep.ready.need(none) == nil)
    for step in TourStep.allCases { #expect(step.need(everything) == nil) }
    for need in [TourNeed.microphone, .accessibility, .screen] { #expect(!need.reason.isEmpty) }
  }
  @Test func eachStepIsFinishedOnlyByDoingIt() {
    let events: [TourEvent] = [
      .spoke(handsFree: false, pictures: 0), .spoke(handsFree: true, pictures: 0), .snapped,
      .spoke(handsFree: false, pictures: 2), .pasted,
    ]
    let finishes: [TourStep: [Int]] = [
      .talk: [0, 1, 3], .bar: [1], .snap: [2], .show: [3], .paste: [4], .ready: [],
    ]
    for step in TourStep.allCases {
      for (index, event) in events.enumerated() {
        var t = tour(from: step)
        let got1 = t.handle(event, at: 1)
        #expect(got1 == finishes[step]!.contains(index), "\(step) \(event)")
      }
    }
  }
  @Test func itMovesOnByItselfAboutASecondAfterItWorked() {
    var t = tour()
    let did1 = t.handle(finisher(.talk)!, at: 10)
    #expect(did1)
    #expect(t.worked && t.step == .talk)
    // Doing it again changes nothing.
    let did2 = t.handle(finisher(.talk)!, at: 10.5)
    #expect(!did2)
    let got2 = t.tick(at: 11, busy: false)
    #expect(got2 == nil)
    let got3 = t.tick(at: 11.2, busy: false)
    #expect(got3 == .moved(.bar))
    #expect(!t.worked && t.step == .bar && t.place == 1)
  }
  @Test func theResultOfASnapStaysALittleLonger() {
    var t = tour(from: .snap)
    let did3 = t.handle(.snapped, at: 10)
    #expect(did3)
    let got4 = t.tick(at: 11.5, busy: false)
    #expect(got4 == nil)
    let got5 = t.tick(at: 12.6, busy: false)
    #expect(got5 == .moved(.show))
  }
  @Test func itWaitsWhileSomethingIsStillGoingOn() {
    var t = tour()
    _ = t.handle(finisher(.talk)!, at: 1)
    let got6 = t.tick(at: 30, busy: true)
    #expect(got6 == nil && t.step == .talk)
    let got7 = t.tick(at: 30.1, busy: false)
    #expect(got7 == .moved(.bar))
  }
  @Test func afterAMinuteWithNothingHappeningSkipIsOfferedMoreClearly() {
    var t = tour()
    let got8 = t.tick(at: 59, busy: false)
    #expect(got8 == nil && !t.offersSkip)
    let got9 = t.tick(at: 60, busy: false)
    #expect(got9 == nil && t.offersSkip)
    t.activity(at: 61)
    #expect(!t.offersSkip)
    let got10 = t.tick(at: 120, busy: false)
    #expect(got10 == nil && !t.offersSkip)
    let got11 = t.tick(at: 121, busy: false)
    #expect(got11 == nil && t.offersSkip)
  }
  @Test func afterThreeMinutesItEndsItself() {
    var t = tour()
    let got12 = t.tick(at: 179, busy: false)
    #expect(got12 == nil)
    let got13 = t.tick(at: 180, busy: false)
    #expect(got13 == .ended)
    // A long recording is something happening.
    var u = tour()
    let got14 = u.tick(at: 200, busy: true)
    #expect(got14 == nil)
    let got15 = u.tick(at: 379, busy: false)
    #expect(got15 == nil)
    let got16 = u.tick(at: 380, busy: false)
    #expect(got16 == .ended)
  }
  @Test func skipGoesOnAndTheLastOneEnds() {
    var t = tour(TourFacts(snapKey: false))
    let got17 = t.skip(at: 1)
    #expect(got17 == .moved(.bar))
    let got18 = t.skip(at: 2)
    #expect(got18 == .moved(.show))
    let got19 = t.skip(at: 3)
    #expect(got19 == .moved(.paste))
    let got20 = t.skip(at: 4)
    #expect(got20 == .moved(.ready))
    let got21 = t.skip(at: 5)
    #expect(got21 == .ended)
  }
  @Test func theLastCardClosesItself() {
    var t = tour(from: .paste)
    _ = t.handle(.pasted, at: 10)
    let got22 = t.tick(at: 11.2, busy: false)
    #expect(got22 == .moved(.ready))
    let got23 = t.tick(at: 19, busy: false)
    #expect(got23 == nil)
    let got24 = t.tick(at: 19.2, busy: false)
    #expect(got24 == .ended)
  }
  @Test func itComesBackToTheSameStep() {
    #expect(tour(from: .show).step == .show)
    // That step is gone meanwhile, so the next one that is there.
    #expect(tour(TourFacts(highlightKey: false), from: .show).step == .paste)
    #expect(tour(TourFacts(snapKey: false), from: .snap).step == .show)
  }
  @Test func theSpotlightFollowsWhatMattersNow() {
    #expect(tour().target == .textBox)
    #expect(tour(from: .bar).target == .bar)
    var snap = tour(from: .snap)
    #expect(snap.target == .picture)
    _ = snap.handle(.snapped, at: 1)
    #expect(snap.target == .bar)
    #expect(tour(from: .show).target == .picture)
    #expect(tour(from: .paste).target == .textBox)
    #expect(tour(from: .ready).target == .menuIcon)
  }
}

struct TourLaunchTests {
  private func launch(
    returning: Bool = true, setupDone: Bool = false, setup: String? = nil, done: Bool = false,
    step: String? = nil
  ) -> TourLaunch {
    .decide(
      returning: returning, setupDone: setupDone, savedSetup: setup, tourDone: done, savedStep: step)
  }
  @Test func aNewPersonStartsWithThePermissions() {
    #expect(launch(returning: false) == .permissions)
    // macOS reopened the app after an approval.
    #expect(launch(setup: "permissions") == .permissions)
  }
  @Test func someoneWhoAlreadyUsesItIsAskedOnce() {
    #expect(launch(setupDone: true) == .ask)
    #expect(launch() == .ask)
    // Saved by a version whose practice pages are gone.
    #expect(launch(setup: "agent") == .ask)
    #expect(launch(setupDone: true, done: true) == .nothing)
    #expect(launch(returning: false, done: true) == .nothing)
  }
  @Test func aTourThatWasRunningGoesOnAtItsStep() {
    #expect(launch(setupDone: true, step: "show") == .resume(.show))
    #expect(launch(setupDone: true, step: "nonsense") == .ask)
    // Started again from Settings by someone who had finished it before.
    #expect(launch(setupDone: true, done: true, step: "snap") == .resume(.snap))
  }
}

struct TourPlaceTests {
  private let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
  private let card = CGSize(width: 320, height: 200)
  private func check(_ frame: CGRect, hole: CGRect, avoid: [CGRect], _ at: SourceLocation = #_sourceLocation) {
    #expect(screen.contains(frame), "\(frame) is off the screen", sourceLocation: at)
    for other in avoid + [hole] {
      #expect(!frame.intersects(other), "\(frame) covers \(other)", sourceLocation: at)
    }
  }
  @Test func itGoesAboveTheBar() {
    let bar = CGRect(x: 690, y: 5, width: 60, height: 40)
    let window = CGRect(x: 460, y: 300, width: 520, height: 400)
    let frame = TourPlace.card(card, hole: bar, avoid: [window], screen: screen)
    check(frame, hole: bar, avoid: [window])
    #expect(frame.minY == bar.maxY + TourPlace.gap && frame.midX == bar.midX)
  }
  @Test func itGoesBesideAHoleInTheWindow() {
    let window = CGRect(x: 460, y: 300, width: 520, height: 400)
    let picture = CGRect(x: 480, y: 460, width: 480, height: 180)
    let frame = TourPlace.card(card, hole: picture, avoid: [window], screen: screen)
    check(frame, hole: picture, avoid: [window])
    #expect(frame.minX == window.maxX + TourPlace.gap)
  }
  @Test func itStaysOnASmallScreen() {
    let icon = CGRect(x: 1400, y: 850, width: 30, height: 24)
    let frame = TourPlace.card(card, hole: icon, avoid: [], screen: screen)
    check(frame, hole: icon, avoid: [])
    let small = CGRect(x: 0, y: 0, width: 700, height: 500)
    let all = CGRect(x: 0, y: 0, width: 700, height: 500)
    #expect(small.contains(TourPlace.card(card, hole: all, avoid: [all], screen: small)))
    #expect(TourPlace.card(card, hole: nil, avoid: [], screen: screen).midX == screen.midX)
  }
  @Test func thePracticeWindowFitsAndItsPartsAreInIt() {
    let frame = TourWindow.frame(in: screen)
    #expect(screen.contains(frame))
    for part in [TourWindow.picture, TourWindow.textBox] {
      #expect(frame.contains(TourWindow.place(part, in: frame)))
    }
    // Parts are measured from the top, the screen from the bottom.
    #expect(TourWindow.place(TourWindow.picture, in: frame).midY > TourWindow.place(TourWindow.textBox, in: frame).midY)
  }
}

struct TourDemoTests {
  @Test func everyStepShowsItsKeysThenItsResult() {
    for step in TourStep.allCases where step != .ready {
      let length = TourDemo.length(step)
      #expect(length > 2 && length < 8, "\(step)")
      let start = TourDemo.frame(step, at: 0), end = TourDemo.frame(step, at: length)
      #expect(!start.result && end.result, "\(step)")
      let frames = stride(from: 0, through: length, by: 0.1).map { TourDemo.frame(step, at: $0) }
      if step != .bar { #expect(frames.contains { $0.keys }, "\(step)") }
    }
    #expect(TourDemo.frame(.snap, at: TourDemo.length(.snap)).drag == 1)
    #expect(TourDemo.frame(.show, at: TourDemo.length(.show)).circle == 1)
    #expect(TourDemo.frame(.bar, at: 1.6).click)
  }
  @Test func withReduceMotionThereAreOnlyAFewStillPictures() {
    for step in TourStep.allCases where step != .ready {
      let shown = stride(from: 0, through: TourDemo.length(step), by: 0.05)
        .map { TourDemo.still(step, at: $0) }
      var changes = 0
      for (a, b) in zip(shown, shown.dropFirst()) where a != b { changes += 1 }
      #expect(changes <= 2, "\(step) changes \(changes) times")
      #expect(shown.last?.result == true)
    }
  }
}
