import AppKit
import DictationCore
import Testing

@testable import Studio

@MainActor struct AreaSwitchTests {
  private final class Film: SnapFilming {
    var hidden = [Bool]()
    var replacements = [SnapTarget]()
    var excluded = [CGWindowID]()
    var starts = 0, stops = 0
    var waits = false, fails = false
    var url: URL?
    func start(
      _ target: SnapTarget, to url: URL, sound: Bool, hidden: [CGWindowID],
      level: @escaping @MainActor (Double) -> Void, failed: @escaping @MainActor (Error) -> Void
    ) async throws {
      starts += 1
      self.url = url
    }
    func stop() async throws {
      stops += 1
      if let url { try Data("video".utf8).write(to: url) }
    }
    func hideSource(_ hidden: Bool) { self.hidden.append(hidden) }
    func replaceSource(with target: SnapTarget, hidden: [CGWindowID]) async throws {
      replacements.append(target)
      excluded = hidden
      while waits { try await Task.sleep(for: .milliseconds(5)) }
      if fails { throw Issue("Window closed") }
    }
  }

  @MainActor private final class Bench {
    let b = SnapBench(), film = Film(), layer = AreaLayer(unseen: true), control = AreaSwitch(unseen: true)
    let left = PretendScreen(71, CGRect(x: 0, y: 0, width: 1500, height: 900))
    let right = PretendScreen(72, CGRect(x: 1500, y: -100, width: 1000, height: 1200))
    let area = CGRect(x: 100, y: 100, width: 650, height: 450)
    var s: Studio { b.s }

    init() {
      _ = NSApplication.shared
      s.snapFilm = film
      s.screens = { [left, right] in [left, right] }
      s.areaLayer = layer
      s.onAreaSwitch = { [control] in control.show($0) }
      control.onSwitch = { [weak s = b.s] in s?.switchArea() }
      s.ownWindows = { [control, layer] in control.windows + layer.windows }
      s.keys.hidesKeys = { false }
      // SnapBench does not start global shortcuts. Connect the picker as Studio.start does.
      s.keys.choosing = { [weak s = b.s] in s?.asksArea ?? false }
      s.keys.choiceOnlyEscape = { [weak s = b.s] in s?.replacingArea ?? false }
      s.keys.onChoosing = { [weak s = b.s] in s?.endArea() }
      s.library.preferences.filmGlow = false
    }

    func start() async throws {
      s.film(.area(area, left))
      try await b.until { s.snapFilmRunning && s.areaSwitchFrame != nil }
    }

    func switchSource() throws -> AreaView {
      let button = try #require(control.panel?.contentView as? NSButton)
      button.performClick(nil)
      #expect(layer.panels.count == 2)
      return try #require(layer.panels.last?.contentView as? AreaView)
    }
  }

  @Test func controlIsOnTheEdgeEvenWithoutGlowAndEscapeRestoresTheSource() async throws {
    let t = Bench()
    defer { t.b.end() }
    try await t.start()
    let frame = try #require(t.s.areaSwitchFrame)
    #expect(frame.midY == t.area.maxY && frame.maxX <= t.area.maxX)
    #expect(t.s.glow == nil)
    let panel = try #require(t.control.panel)
    #expect(!panel.canBecomeKey && !panel.canBecomeMain && panel.styleMask.contains(.nonactivatingPanel))
    let id = try #require(panel.captureID)
    #expect(t.s.hiddenInFilm.contains(id))

    let view = try t.switchSource()
    #expect(t.film.hidden == [true] && t.s.areaSwitchFrame == nil)
    t.s.areaUntil = t.s.uptime - 10
    t.s.followArea()
    let desktop = CGPoint(x: 2100, y: 200)
    t.layer.list = { [] }
    view.press(at: desktop)
    view.letGo(at: desktop)
    #expect(t.s.asksArea && t.layer.panels.count == 2 && t.film.replacements.isEmpty)
    #expect(!t.s.keys.route(.down(0, 0, false)))
    #expect(t.s.keys.route(.down(53, 0, false)))
    #expect(t.s.keys.route(.up(53)))
    try await t.b.until { !t.s.asksArea }
    #expect(t.film.hidden == [true, false] && t.layer.panels.isEmpty)
    #expect(t.s.areaSwitchFrame == frame && t.s.snapState == .filming && t.film.starts == 1)
    t.s.finishSnap()
    try await t.b.until { t.s.snapState == .off }
    #expect(t.s.areaSwitchFrame == nil && t.film.stops == 1)
  }

  @Test func savingWithoutANewSelectionClosesThePicker() async throws {
    let t = Bench()
    defer { t.b.end() }
    try await t.start()
    _ = try t.switchSource()
    t.s.finishSnap()
    #expect(t.layer.panels.isEmpty && !t.s.asksArea)
    try await t.b.until { t.s.snapState == .off }
    #expect(t.film.hidden == [true] && t.film.replacements.isEmpty && t.film.stops == 1)
    #expect(t.s.shownSnap != nil)
  }

  @Test func failedWindowPickResumesAndSavingWaitsForAnotherDisplay() async throws {
    let t = Bench()
    defer { t.b.end() }
    try await t.start()
    let file = try #require(t.s.snapFile), original = t.s.areaSwitchFrame
    let view = try t.switchSource()
    let window = SnapWindow(id: 77, rect: CGRect(x: 1600, y: 100, width: 500, height: 500))
    t.layer.list = { [window] }
    t.film.fails = true
    let center = CGPoint(x: window.rect.midX, y: window.rect.midY)
    view.press(at: center)
    view.letGo(at: center)
    try await t.b.until { t.s.narrowing == nil }
    #expect(t.s.areaSwitchFrame == original && t.film.hidden == [true, false])
    if case .window(77, let screen) = t.film.replacements.first { #expect(screen === t.right) }
    else { Issue.record("Expected the window on the other display") }

    t.film.fails = false
    let other = try t.switchSource()
    t.film.waits = true
    other.press(at: CGPoint(x: 1750, y: 150))
    other.letGo(at: CGPoint(x: 2300, y: 450))
    t.s.finishSnap()
    try await t.b.until { t.film.replacements.count == 2 }
    #expect(t.s.snapState == .saving && t.film.stops == 0 && t.s.snapFile == file)
    #expect(t.film.excluded == t.control.windows && t.layer.panels.isEmpty)
    if case .area(let rect, let screen) = t.film.replacements.last {
      #expect(screen === t.right && rect == CGRect(x: 1750, y: 150, width: 550, height: 300))
    } else { Issue.record("Expected an area on the other display") }
    t.film.waits = false
    try await t.b.until { t.s.snapState == .off }
    #expect(t.film.starts == 1 && t.film.stops == 1 && t.film.url == file)
    #expect(t.film.hidden == [true, false, true, false] && t.s.shownSnap != nil)
  }
}
