import CoreGraphics
import Foundation
import Testing

@testable import DictationCore

struct AgentTests {
  // MARK: Shortcuts
  /// Both holds see every event, as they do behind the event tap.
  private struct Pair {
    var dictate = HoldShortcut(), agent = HoldShortcut()
    let dictateKey: BindingKey, agentKey: BindingKey
    mutating func flags(_ mods: Int) -> (HoldEffect?, HoldEffect?) {
      func run(_ hold: inout HoldShortcut, _ key: BindingKey) -> HoldEffect? {
        hold.handle(
          .flags(mods), phase: .idle, locked: false, start: key, lock: .init(key.mods, 49),
          cancel: .escape
        ).0
      }
      return (run(&dictate, dictateKey), run(&agent, agentKey))
    }
  }
  @Test func eachHoldStartsOnlyItsOwnMode() {
    for (first, second) in [(3, 10), (10, 3)] {
      for path in [[1, 3], [2, 3], [3], [2, 10], [8, 10], [10]] {
        var pair = Pair(dictateKey: .init(first), agentKey: .init(second))
        var dictate = [HoldEffect](), agent = [HoldEffect]()
        for mods in path {
          let (a, b) = pair.flags(mods)
          if let a { dictate.append(a) }
          if let b { agent.append(b) }
        }
        #expect(dictate == (path.last == first ? [.arm] : []))
        #expect(agent == (path.last == second ? [.arm] : []))
      }
    }
  }
  @Test func slidingFromOneHoldToTheOtherStartsNothingNew() {
    var pair = Pair(dictateKey: .init(3), agentKey: .init(10))
    #expect(pair.flags(3).0 == .arm)
    #expect(pair.flags(11).0 == .disarm)
    let slid = pair.flags(10)
    #expect(slid.0 == nil && slid.1 == nil)
    _ = pair.flags(0)
    #expect(pair.flags(10).1 == .arm)
  }
  @Test func agentShortcutAvoidsDictation() {
    #expect(AgentShortcut.standard(beside: BindingKey.defaults) == BindingKey(3))
    var mine = BindingKey.defaults
    mine[.toggle] = .init(3)
    mine[.lock] = .init(3, 49)
    #expect(AgentShortcut.standard(beside: mine) == BindingKey(10))
    #expect(AgentShortcut.lock(for: .init(10), mine) == BindingKey(10, 49))
    // Dictation keeps ⌥⌘Space when it already has it.
    mine[.lock] = .init(10, 49)
    #expect(AgentShortcut.lock(for: .init(10), mine) == BindingKey(0))
    // ⌥ alone would start dictation on the way to either chord.
    mine[.toggle] = .init(2)
    #expect(AgentShortcut.standard(beside: mine) == nil)
  }

  // MARK: Circles
  private func circle(
    _ finder: inout LoopFinder, _ center: CGPoint, _ rx: Double, _ ry: Double, turns: Double = 1.05,
    start: Double = 0, seconds: Double = 0.9
  ) -> [LoopFinder.Loop] {
    (0...60).compactMap { i in
      let part = Double(i) / 60, angle = part * turns * 2 * .pi
      return finder.add(
        CGPoint(x: center.x + rx * cos(angle), y: center.y + ry * sin(angle)),
        at: start + part * seconds)
    }
  }
  @Test func theSessionKeysAreTheirOwn() {
    #expect(SessionShortcut.all.count == 6)
        for key in SessionShortcut.all {
      // Nothing of ours by default, and none of macOS's own picture keys, ⇧⌘3 to 6.
      #expect(!BindingKey.defaults.values.contains(key) && key != SnapShortcut.standard)
      #expect(!(18...23).contains(key.key ?? 0) && key.mods & 5 == 5)
    }
    let window = SessionShortcut.match(.init(13, 13), taken: [])
    #expect(window?.pick == .window && window?.video == true)
    #expect(SessionShortcut.match(.init(5, 0), taken: [])?.pick == .area)
    #expect(SessionShortcut.match(.init(4, 0), taken: []) == nil)
    // What the person chose themselves goes first.
    #expect(SessionShortcut.match(.init(5, 1), taken: [.init(5, 1)]) == nil)
    let locked = SecureInputChords.needed(
      phase: .recording, holding: true, bindings: BindingKey.defaults, session: true)
    #expect(SessionShortcut.all.allSatisfy(locked.contains))
    let usual = SecureInputChords.needed(phase: .recording, holding: true, bindings: BindingKey.defaults)
    #expect(!SessionShortcut.all.contains(where: usual.contains))
  }
  @Test func circlesAreFoundAtManySizes() {
    for (rx, ry) in [(25.0, 18.0), (80, 40), (300, 60), (500, 350)] {
      var finder = LoopFinder()
      let loops = circle(&finder, CGPoint(x: 700, y: 500), rx, ry)
      #expect(loops.count == 1)
      let box = loops[0].bounds
      #expect(box.width > rx * 1.7 && box.height > ry * 1.7)
    }
  }
  /// The loop is found before the pointer is back, so the last part has to be drawn round.
  @Test func aCircleIsRoundWhereItCloses() throws {
    for (rx, ry) in [(30.0, 30.0), (100, 100), (160, 70), (70, 160), (400, 300)] {
      for from in stride(from: 0.0, to: 360, by: 30) {
        for way in [1.0, -1] {
          var finder = LoopFinder(), found: LoopFinder.Loop?
          for i in 0...60 where found == nil {
            let angle = from * .pi / 180 + way * Double(i) / 60 * 2.1 * .pi
            // Whole points, as the pointer gives them.
            found = finder.add(
              CGPoint(x: (700 + rx * cos(angle)).rounded(), y: (500 + ry * sin(angle)).rounded()),
              at: Double(i) / 60)
          }
          let points = try #require(found).points
          // How far the drawn line, straight between its points, is from the real circle.
          var worst = 0.0
          for (a, b) in zip(points, points.dropFirst() + points.prefix(1)) {
            let x = ((a.x + b.x) / 2 - 700) / rx, y = ((a.y + b.y) / 2 - 500) / ry
            worst = max(worst, abs(hypot(x, y) - 1) * min(rx, ry))
          }
          // A long oval may give way a little at its tip. A straight side is off by 3 to 13.
          #expect(worst <= (rx == ry ? 1.2 : 3), "\(rx) by \(ry) from \(from), off by \(worst)")
        }
      }
    }
  }
  /// Ending a little inside or outside the start must not leave a notch.
  @Test func aCircleThatEndsBesideItsStartHasNoNotch() throws {
    for drift in [-0.12, -0.06, 0.06, 0.12] {
      for from in stride(from: 0.0, to: 360, by: 30) {
        var finder = LoopFinder(), found: LoopFinder.Loop?
        for i in 0...70 where found == nil {
          let part = Double(i) / 60, angle = from * .pi / 180 + part * 2 * .pi, r = 100 * (1 + drift * part)
          found = finder.add(CGPoint(x: 700 + r * cos(angle), y: 500 + r * sin(angle)), at: part)
        }
        let p = try #require(found).points
        for i in p.indices {
          let a = p[i], b = p[(i + 1) % p.count], c = p[(i + 2) % p.count]
          // Below zero, the line turns away from the inside.
          let turn = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
          #expect(turn > -0.5, "\(drift) from \(from), at \(b)")
        }
      }
    }
  }
  /// A hand is not a compass, and a box is not a circle. Closing never adds a spike.
  @Test func closingStaysNearWhatWasDrawn() throws {
    var sides = [CGPoint]()
    for i in 0..<20 { sides.append(CGPoint(x: 10 * i, y: 0)) }
    for i in 0..<20 { sides.append(CGPoint(x: 200, y: 6 * i)) }
    for i in 0..<20 { sides.append(CGPoint(x: 200 - 10 * i, y: 120)) }
    for i in 0..<20 { sides.append(CGPoint(x: 0, y: 120 - 6 * i)) }
    for shift in [0, 10, 19] {
      var finder = LoopFinder(), found: LoopFinder.Loop?
      let path = sides[shift...] + sides + sides
      for (i, p) in path.enumerated() where found == nil {
        found = finder.add(CGPoint(x: p.x + Double(i % 3), y: p.y + Double(i % 2)), at: Double(i) / 60)
      }
      let box = try #require(found).bounds
      #expect(CGRect(x: -14, y: -14, width: 230, height: 150).contains(box), "\(box)")
    }
  }
  @Test func goingAroundTwiceIsOnePictureAndTwoPlacesAreTwo() {
    var finder = LoopFinder()
    #expect(circle(&finder, CGPoint(x: 400, y: 400), 90, 60, turns: 2.1, seconds: 1.8).count == 1)
    var other = LoopFinder()
    let first = circle(&other, CGPoint(x: 200, y: 200), 60, 40)
    let second = circle(&other, CGPoint(x: 900, y: 300), 90, 60, start: 1.4)
    #expect(first.count == 1 && second.count == 1)
  }
  @Test func ordinaryMovementIsNotACircle() {
    var finder = LoopFinder()
    var found = 0
    func move(_ x: Double, _ y: Double, _ t: Double) {
      if finder.add(CGPoint(x: x, y: y), at: t) != nil { found += 1 }
    }
    for i in 0..<120 { move(Double(i) * 9, 300 + 40 * sin(Double(i) / 12), Double(i) / 60) }
    // Back and forth along a line of text.
    for i in 0..<240 { move(500 + 200 * sin(Double(i) / 15), 600 + Double(i % 9), 3 + Double(i) / 60) }
    // A corner and back.
    for i in 0..<60 { move(100 + Double(i) * 5, 100, 9 + Double(i) / 60) }
    for i in 0..<60 { move(395, 100 + Double(i) * 5, 10 + Double(i) / 60) }
    #expect(found == 0)
    // A small wiggle while resting on something.
    var small = LoopFinder()
    #expect(circle(&small, CGPoint(x: 500, y: 500), 19, 12).isEmpty)
    // A very slow drift around the screen.
    var slow = LoopFinder()
    #expect(circle(&slow, CGPoint(x: 500, y: 500), 300, 200, seconds: 12).isEmpty)
  }

  /// A made-up pointer path through these corners, a point every few units.
  private func finds(_ corners: [(Double, Double)], bow: Double = 0) -> Int {
    var finder = LoopFinder(), found = 0, time = 0.0
    for (a, b) in zip(corners, corners.dropFirst()) {
      let dx = b.0 - a.0, dy = b.1 - a.1, length = max(hypot(dx, dy), 1)
      for i in 0..<20 {
        let t = Double(i) / 20, out = bow * sin(t * .pi)
        time += 0.008
        let point = CGPoint(x: a.0 + dx * t + dy / length * out, y: a.1 + dy * t - dx / length * out)
        if finder.add(point, at: time) != nil { found += 1 }
      }
    }
    return found
  }
  private func traced(_ count: Int = 60, _ point: (Double) -> (Double, Double)) -> Int {
    var finder = LoopFinder()
    return (0...count).count {
      let p = point(Double($0) / Double(count))
      return finder.add(CGPoint(x: p.0.rounded(), y: p.1.rounded()), at: Double($0) / Double(count)) != nil
    }
  }
  @Test func whatAPointerLeavesByMovingAroundIsNotACircle() {
    // A zigzag back to where it began.
    #expect(finds([(100, 100), (150, 220), (200, 120), (250, 220), (300, 100), (200, 85), (100, 100)]) == 0)
    // An arrow: along the shaft, around the head, and back.
    #expect(finds([(100, 200), (300, 190), (280, 140), (380, 205), (280, 270), (300, 215), (100, 205)]) == 0)
    // Thin wedges, wide and at an angle.
    #expect(finds([(420, 170), (420, 240), (100, 200), (420, 170)]) == 0)
    #expect(finds([(100, 100), (330, 270), (290, 310), (100, 100)]) == 0)
    // Two arcs that meet in points, drawn from the middle, and two lines crossing.
    #expect(finds([(100, 160), (400, 240), (400, 160), (100, 240), (100, 160)]) == 0)
    // A scribble through itself.
    #expect(finds([(100, 100), (300, 220), (300, 100), (180, 230), (150, 90), (320, 170), (100, 105)]) == 0)
  }
  @Test func sloppyCirclesOvalsAndBoxesStillCount() {
    // A lumpy circle, and one that is more of an egg.
    #expect(traced { t in
      let a = t * 2.05 * .pi, r = 90 * (1 + 0.09 * sin(3 * a) + 0.03 * sin(11 * a))
      return (500 + r * cos(a), 400 + r * sin(a) * 0.8)
    } == 1)
    // Around one line of text, about 8 to 1.
    for (rx, ry) in [(200.0, 25.0), (320, 40), (100, 14)] {
      #expect(traced { t in (600 + rx * cos(t * 2.05 * .pi), 300 + ry * sin(t * 2.05 * .pi)) } == 1, "\(rx)")
    }
    // A rounded rectangle and a plain one.
    #expect(traced(90) { t in
      let a = t * 2.05 * .pi, x = cos(a), y = sin(a)
      return (500 + 180 * pow(abs(x), 0.35) * (x < 0 ? -1 : 1), 400 + 70 * pow(abs(y), 0.35) * (y < 0 ? -1 : 1))
    } == 1)
    #expect(finds([(100, 100), (420, 104), (416, 220), (104, 216), (101, 108)]) == 1)
  }
  @Test func circlesAroundAboutTheSameThingAreTheSameSpot() {
    let first = CGRect(x: 100, y: 100, width: 200, height: 120)
    #expect(SameSpot.about(first, first.offsetBy(dx: 25, dy: 15)))
    #expect(SameSpot.about(first, first.insetBy(dx: -20, dy: -15)))
    // The same thing again by a hand in a hurry: further left, lower and narrower.
    let hasty = CGRect(x: 60, y: 130, width: 190, height: 110)
    #expect(SameSpot.about(first, hasty))
    #expect(SameSpot.shows(first.insetBy(dx: -48, dy: -48), hasty))
    #expect(!SameSpot.shows(first, first.offsetBy(dx: 60, dy: 0)))
    // The button next to it.
    #expect(!SameSpot.about(first, first.offsetBy(dx: 110, dy: 0)))
    // Something small inside it, and something beside it.
    #expect(!SameSpot.about(first, CGRect(x: 140, y: 130, width: 60, height: 40)))
    #expect(!SameSpot.about(first, first.offsetBy(dx: 150, dy: 0)))
    // Two small ones around the same middle, of unlike size.
    let small = CGRect(x: 400, y: 400, width: 50, height: 34)
    #expect(SameSpot.about(small, small.insetBy(dx: -28, dy: -20)))
    #expect(!SameSpot.about(small, small.offsetBy(dx: 70, dy: 0)))
  }
  @Test func theSameThingTwiceWithNoWordsBetweenIsSaidOnce() {
    let spoken = words("Make this red and then this too")
    #expect(
      PromptText.place("Make this red and then this too", words: spoken, circles: [(1, 0.3, 0.6), (1, 2.0, 2.3)])
        == "Make this [image 1] red and then this [image 1] too")
    // Both after the last word said before them, so one mark.
    #expect(
      PromptText.place("Look at it", words: words("Look at it"), circles: [(1, 3, 3.5), (1, 4, 4.5)])
        == "Look at it [image 1]")
    #expect(PromptText.place("", words: [], circles: [(1, 0, 1), (1, 1, 2), (2, 2, 3)]) == "[image 1] [image 2]")
  }

  // MARK: Placing pictures
  private func words(_ text: String, every: Double = 0.4) -> [SpokenWord] {
    text.split(separator: " ").enumerated().map {
      SpokenWord(String($1), Double($0) * every, Double($0) * every + 0.3)
    }
  }
  @Test func picturesLandAfterTheWordThatPointsAtThem() {
    let spoken = words("Can you make this red and make this picture bigger")
    // Drawn while saying "this red" and "this picture".
    let text = PromptText.place(
      "Can you make this red, and make this picture bigger?", words: spoken,
      circles: [(1, 1.2, 2.0), (2, 2.7, 3.6)])
    #expect(text == "Can you make this [image 1] red, and make this [image 2] picture bigger?")
  }
  @Test func placesSurviveCleanupAndPunctuation() {
    let spoken = words("um so can you uh move this over to the left")
    #expect(
      PromptText.place("Can you move this, over to the left?", words: spoken, circles: [(1, 2.3, 3)])
        == "Can you move this [image 1], over to the left?")
    // The pointing word itself was rewritten.
    #expect(
      PromptText.place("Can you move that left?", words: spoken, circles: [(1, 2.3, 3)])
        == "Can you move [image 1] that left?")
  }
  @Test func placesWithoutAPointingWord() {
    let spoken = words("the header looks wrong")
    #expect(
      PromptText.place("The header looks wrong.", words: spoken, circles: [(3, 0.2, 0.6)])
        == "The header [image 3] looks wrong.")
    #expect(PromptText.place("", words: [], circles: [(1, 0, 1), (2, 1, 2)]) == "[image 1] [image 2]")
    // Two circles never share one "this" while another word is free.
    let anchors = PromptText.anchors(words("compare this with this"), circles: [(0.3, 0.9), (0.9, 1.5)])
    #expect(anchors == [1, 3])
  }
  @Test func removingAPictureRemovesItsMarker() {
    #expect(PromptText.remove(1, from: "Make this [image 1] red") == "Make this red")
    #expect(PromptText.remove(2, from: "[image 2] is off") == "is off")
    #expect(PromptText.remove(1, from: "Keep [image 12]") == "Keep [image 12]")
  }

  @Test func markersStayOutOfTheWordsPeopleEdit() {
    func shown(_ text: String) -> String { PromptText.words(text, pictures: [1, 2]) }
    func edit(_ text: String, _ words: String) -> String {
      let next = PromptText.edit(text, to: words, pictures: [1, 2])
      // The field must show exactly what was typed, or the cursor jumps.
      #expect(shown(next) == words)
      return next
    }
    #expect(shown("[image 1] [image 2]") == "" && shown("[image 1] is off") == "is off")
    let text = "Make this [image 1] red, and that [image 2] big."
    #expect(shown(text) == "Make this red, and that big.")
    // A number without a picture is ordinary text.
    #expect(shown("See [image 9]") == "See [image 9]")
    #expect(edit(text, "Please make this red, and that big.") == "Please make this [image 1] red, and that [image 2] big.")
    #expect(edit(text, "Make this red, and that huge.") == "Make this [image 1] red, and that [image 2] huge.")
    #expect(edit(text, "Make this blue, and that big.") == "Make this [image 1] blue, and that [image 2] big.")
    // Typing on at the end of a pointed word never splits it.
    #expect(edit("Fix this [image 1]", "Fix thisone") == "Fix thisone [image 1]")
    #expect(edit("Fix this [image 1]", "Fix this ") == "Fix this [image 1] ")
    #expect(edit("[image 1] [image 2]", "Both") == "[image 1] [image 2] Both")
    #expect(edit(text, "") == "[image 1] [image 2] ")
    #expect(edit("Look 😀 [image 1] here", "Look 😁 here") == "Look 😁 [image 1] here")
    // Every keystroke, including spaces at the ends.
    var typed = "[image 1] [image 2]", so = ""
    for letter in " Make  this\nred " {
      so.append(letter)
      typed = edit(typed, so)
    }
    #expect(PromptText.markers(in: typed).map(\.number) == [1, 2])
  }

  // MARK: Pasting
  private let files = [(1, "/a/1.png"), (2, "/a/2.png")].map { (number: $0.0, path: $0.1) }
  @Test func eachKindOfAppGetsItsOwnSteps() {
    let text = "Make this [image 1] red\nand this [image 2] big."
    #expect(PasteStyle.of("com.anthropic.claudefordesktop").steps(text, files: files) == [
      .text(text), .picture(1), .picture(2),
    ])
    #expect(PasteStyle.of("com.apple.Terminal").steps(text, files: files) == [
      .text("Make this "), .path(1), .text(" red and this "), .path(2), .text(" big."),
    ])
    let linked = text + "\n\n[image 1] /a/1.png\n[image 2] /a/2.png"
    #expect(PasteStyle.of("com.example.unknown").steps(text, files: files) == [
      .text(linked), .picture(1), .picture(2),
    ])
    #expect(PasteStyle.of("com.microsoft.VSCode").steps(text, files: files) == [.text(linked)])
  }
  @Test func everyAppIsInItsGroup() {
    for app in [
      "com.anthropic.claudefordesktop", "com.openai.codex", "com.openai.chat", "com.t3tools.t3code",
      "com.tinyspeck.slackmacgap",
    ] { #expect(PasteStyle.of(app) == .pictures, "\(app)") }
    for app in [
      "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
      "dev.warp.Warp-Stable", "net.kovidgoyal.kitty", "org.alacritty", "com.github.wez.wezterm",
    ] {
      #expect(PasteStyle.of(app) == .paths, "\(app)")
      #expect(PasteStyle.of(app, linksOnly: true) == .paths, "\(app)")
    }
    for app in [
      "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92",
      "com.exafunction.windsurf", "dev.zed.Zed", "com.apple.dt.Xcode", "com.jetbrains.intellij",
      "com.jetbrains.pycharm.ce", "com.google.android.studio", "com.sublimetext.4",
    ] { #expect(PasteStyle.of(app) == .links, "\(app)") }
    // A browser depends on the website, so it gets both.
    for app in [
      "com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "company.thebrowser.Browser",
      "com.apple.Notes",
    ] { #expect(PasteStyle.of(app) == .linkedPictures, "\(app)") }
    #expect(PasteStyle.of(nil) == .linkedPictures)
    // Links chosen in Settings: no app but a terminal gets anything else.
    for app in ["com.anthropic.claudefordesktop", "com.apple.Safari", nil] {
      #expect(PasteStyle.of(app, linksOnly: true) == .links)
    }
  }
  @Test func aVideoOnlyGoesAsAFileToAnAppThatTakesIt() {
    let files = [(number: 1, path: "/a/1.png"), (number: 2, path: "/a/2.mp4")]
    #expect(PasteStyle.pictures.steps("", files: files) == [.picture(1), .picture(2)])
    #expect(PasteStyle.linkedPictures.steps("", files: files) == [
      .text("[image 1] /a/1.png\n[image 2] /a/2.mp4"), .picture(1),
    ])
  }
  @Test func chosenFilesGoByThemselves() {
    let paths = ["/a/1.png", "/a/2.mp4"]
    #expect(PasteStyle.pictures.steps(files: paths) == [.picture(0), .picture(1)])
    #expect(PasteStyle.linkedPictures.steps(files: paths) == [.picture(0), .picture(1)])
    #expect(PasteStyle.paths.steps(files: paths) == [.path(0), .text(" "), .path(1)])
    #expect(PasteStyle.links.steps(files: paths) == [.text("/a/1.png\n/a/2.mp4")])
    #expect(PasteStyle.links.steps(files: []) == [])
  }
  @Test func picturesWithoutWordsOrMarkersStillPaste() {
    #expect(PasteStyle.pictures.steps("", files: files) == [.picture(1), .picture(2)])
    // Nothing was said, so there is nothing for the markers to point into.
    let silent = "[image 1] [image 2]"
    #expect(PasteStyle.pictures.steps(silent, files: files) == [.picture(1), .picture(2)])
    #expect(PasteStyle.paths.steps(silent, files: files) == [.path(1), .text(" "), .path(2)])
    #expect(PasteStyle.links.steps(silent, files: files) == [.text("[image 1] /a/1.png\n[image 2] /a/2.png")])
    #expect(PasteStyle.paths.steps("Look", files: files) == [
      .text("Look"), .text(" "), .path(1), .text(" "), .path(2),
    ])
    #expect(PasteStyle.links.steps("Look", files: []) == [.text("Look")])
    #expect(PasteStyle.linkedPictures.steps("Look", files: []) == [.text("Look")])
    #expect(PasteStyle.linkedPictures.steps("", files: []) == [])
    // A number that is not on the shelf is ordinary text.
    #expect(PasteStyle.paths.steps("See [image 9]", files: []) == [.text("See [image 9]")])
  }
  @Test func terminalPastesNeverContainLineBreaks() {
    for case .text(let words) in PasteStyle.paths.steps("rm\n\r\nls\u{2028}x [image 1]\n", files: files)
    {
      let broken = words.contains { $0.isNewline }
      #expect(!broken)
    }
  }
}
