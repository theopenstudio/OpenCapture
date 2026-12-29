import AppKit
import DictationCore
import SwiftUI
import Testing

@testable import Studio

/// The guided tour in the app: nothing of it leaves it, nothing is lost, and it stays out of the way.
@MainActor @Suite(.serialized) struct GuidedTourTests {
  private func allow(_ s: Studio) {
    (s.mic, s.access, s.keysReady, s.screen) = (true, true, true, true)
  }

  @Test func aPracticeTakeIsNotPastedIntoAnotherApp() async throws {
    let b = try TakeBench()
    allow(b.s)
    b.s.startTour()
    #expect(b.s.tour?.step == .talk)
    b.answers = [.success("Hello there."), .success("For real.")]
    try b.take()
    try await b.until { b.s.phase == .idle && b.s.jobs.isEmpty }
    #expect(b.box.text == "" && b.s.practice.text == "Hello there.")
    #expect(b.s.tour?.worked == true)
    // Afterwards a take goes where it always went.
    b.s.endTour()
    try b.take()
    try await b.until { b.s.phase == .idle && !b.box.text.isEmpty }
    #expect(b.box.text == "For real.")
    await b.end()
  }

  /// The tour can end while the words are still being written.
  @Test func aTakeBegunInTheTourStaysPracticeAfterItEnds() async throws {
    let b = try TakeBench()
    allow(b.s)
    b.s.startTour()
    try b.take()
    b.s.endTour()
    b.answers = [.success("Still practice.")]
    try await b.until { b.s.phase == .idle && b.s.jobs.isEmpty }
    #expect(b.box.text == "")
    await b.end()
  }

  @Test func pasteBackGoesIntoThePracticeBox() async throws {
    let b = try TakeBench()
    allow(b.s)
    b.s.startTour(from: .paste)
    b.s.act(.recall)
    #expect(b.s.practice.text == Studio.tourSample && b.box.text == "")
    #expect(b.s.tour?.worked == true)
    await b.end()
  }

  @Test func aPracticeSnapIsShownAndNotPasted() async throws {
    let b = SnapBench()
    defer { b.end() }
    let target = FakeTarget(nil, b.board)
    b.s.promptTarget = { target }
    b.s.library.preferences.snapPaste = .snap
    allow(b.s)
    b.s.startTour(from: .snap)
    _ = try await b.snapPicture()
    try await Task.sleep(nanoseconds: 300_000_000)
    #expect(target.got.isEmpty && b.s.practice.pictures.count == 1)
    #expect(b.s.tour?.worked == true)
    b.s.endTour()
  }

  /// The keys of the step once opened on Video, which filmed the screen and left the tour waiting.
  @Test func aVideoInThePictureStepSaysSoAndAPictureDuringItCounts() async throws {
    let b = SnapBench()
    defer { b.end() }
    allow(b.s)
    b.s.startTour(from: .snap)
    b.s.snap()
    #expect(b.picker.offered?.video == false)
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    #expect(b.s.tourHint.contains("records a video") && b.s.tour?.worked == false)
    b.s.snap()
    try await b.until { b.s.tour?.worked == true }
    #expect(b.s.tourHint.isEmpty && b.s.practice.pictures.count == 1)
    // The step is done, so the video ends by itself and the tour is not left waiting for it.
    try await b.until { b.s.snapState == .off }
    #expect(b.s.tour?.step == .snap)
    b.s.endTour()
  }

  @Test func aVideoInAnotherStepSaysSoAndSkipFinishesIt() async throws {
    let b = SnapBench()
    defer { b.end() }
    allow(b.s)
    b.s.startTour(from: .bar)
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    #expect(b.s.tourHint.contains("records a video") && b.s.tourHint.contains("to finish it"))
    b.s.skipTourStep()
    try await b.until { b.s.snapState == .off }
    // The video of the step before is no picture for this one.
    #expect(b.s.tour?.step == .snap && b.s.tour?.worked == false)
    b.s.endTour()
  }

  @Test func aVideoStillRunningWhenTheTourEndsIsKeptAndNotPasted() async throws {
    let b = SnapBench()
    defer { b.end() }
    let target = FakeTarget(nil, b.board)
    b.s.promptTarget = { target }
    b.s.library.preferences.snapPaste = .snap
    allow(b.s)
    b.s.startTour(from: .snap)
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    b.s.endTour()
    try await b.until { b.s.snapState == .off }
    try await Task.sleep(nanoseconds: 300_000_000)
    #expect(target.got.isEmpty && b.s.snaps.snaps.count == 1)
  }

  @Test func aTakeWithNoWordsSaysWhatToDo() async throws {
    let b = try TakeBench()
    allow(b.s)
    b.s.startTour()
    b.answers = [.failure(NoSpeech())]
    try b.take()
    try await b.until { b.s.phase == .idle && b.s.jobs.isEmpty }
    #expect(b.s.tourHint.contains("didn’t hear anything") && b.s.tour?.worked == false)
    b.s.endTour()
    await b.end()
  }

  @Test func endingDuringATakeKeepsItInDrafts() async throws {
    let b = SnapBench()
    defer { b.end() }
    try Files.dir(b.folder.appendingPathComponent("Temporary"))
    b.s.recorder.fixtureInput = DraftTests.speech
    b.s.ready = true
    allow(b.s)
    b.s.startTour()
    b.s.act(.lock)
    let end = b.s.uptime + 12
    while b.s.elapsed <= 3.2, b.s.uptime < end {
      b.s.tick(interactive: false)
      try await Task.sleep(nanoseconds: 30_000_000)
    }
    // Esc means Cancel while something is recorded.
    b.s.tourEscape()
    #expect(b.s.tour != nil && b.s.phase == .recording)
    b.s.endTour()
    try await b.until { b.s.drafts.drafts.count == 1 }
    #expect(b.s.tour == nil && b.s.phase == .idle)
    await b.s.shutdown()
  }

  /// "Show what you mean" draws the key somebody really holds, and names it when they missed it.
  @Test func theHighlightStepShowsShiftOrTheKeyThePersonChose() async throws {
    let b = try TakeBench()
    allow(b.s)
    b.s.startTour(from: .show)
    let talk = try #require(b.s.keys.bindings[.toggle])
    #expect(b.s.tourChords(.show) == [talk, BindingKey(4)])
    // Words with nothing circled.
    b.answers = [.success("Look at this.")]
    try b.take()
    try await b.until { b.s.phase == .idle && b.s.jobs.isEmpty }
    #expect(b.s.tourHint.contains("Hold ⇧ too"))
    b.s.library.preferences.highlightBinding = BindingKey(1)
    #expect(b.s.tourChords(.show) == [talk, BindingKey(1)])
    b.s.endTour()
    await b.end()
  }

  @Test func escapeEndsItWhenNothingIsRecorded() {
    let b = SnapBench()
    defer { b.end() }
    allow(b.s)
    b.s.startTour()
    b.s.tourEscape()
    #expect(b.s.tour == nil && b.s.defaults.bool(forKey: Studio.tourDone))
    #expect(b.s.keys.onModifiers == nil && b.s.keys.onKey == nil)
  }

  @Test func someoneWhoUsesTheAppIsAskedOnce() {
    let b = SnapBench()
    defer { b.end() }
    allow(b.s)
    b.s.startSetup(returning: true)
    #expect(b.s.tourAsking && b.s.tour == nil && b.s.setup == nil)
    b.s.declineTour()
    b.s.startSetup(returning: true)
    #expect(!b.s.touring)
    // Settings starts it whenever wanted.
    b.s.replaySetup()
    #expect(b.s.tour?.step == .talk)
    b.s.endTour()
  }

  @Test func theStepIsSavedForWhenMacOSReopensTheApp() {
    let b = SnapBench()
    defer { b.end() }
    allow(b.s)
    b.s.startTour()
    b.s.skipTourStep()
    b.s.skipTourStep()
    #expect(b.s.defaults.string(forKey: Studio.tourStepKey) == "snap")
    b.s.endTour(.interrupted)
    b.s.startSetup(returning: true)
    #expect(b.s.tour?.step == .snap)
    b.s.endTour()
    #expect(b.s.defaults.string(forKey: Studio.tourStepKey) == nil)
  }

  @Test func anUpdateAndClearingWaitForIt() {
    let b = SnapBench()
    defer { b.end() }
    allow(b.s)
    b.s.startTour()
    #expect(b.s.holdsWork && !b.s.mayClear)
    b.s.endTour()
    b.s.startSetup(returning: false)
  }

  /// Without this the dim layer is in every picture taken during the tour.
  @Test func theDimLayerAndTheCardAreLeftOutOfSnaps() {
    let b = SnapBench()
    defer { b.end() }
    allow(b.s)
    let layer = TourLayer(b.s, bar: { nil }, unseen: true)
    b.s.startTour()
    b.s.showTourDemo()
    layer.follow()
    let windows = [layer.dim, layer.card, layer.demo].compactMap { $0?.captureID }
    #expect(windows.count == 3)
    #expect(windows.allSatisfy(b.s.ownWindows().contains))
    // The picture to snap is in the practice window.
    #expect(!b.s.ownWindows().contains(layer.practice?.captureID ?? 0))
    b.s.endTour()
    #expect(layer.dim == nil && layer.card == nil && layer.practice == nil && layer.demo == nil)
    #expect(layer.hidden.isEmpty)
  }

  // MARK: Pictures

  private static let screens = [("13in", CGSize(width: 1440, height: 900)), ("large", CGSize(width: 2560, height: 1440))]

  /// One window's content as a picture, the way the screen would put it together.
  private func drawn(_ view: some View, _ size: CGSize, dark: Bool) throws -> NSImage {
    let host = NSHostingView(rootView: view.environment(\.controlActiveState, .key))
    let window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: -9000, y: -9000), size: size),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.isOpaque = false
    window.backgroundColor = .clear
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = host
    window.orderBack(nil)
    defer { window.close() }
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: image)
    let picture = NSImage(size: size)
    picture.addRepresentation(image)
    return picture
  }

  /// A display with the menu bar and the Dock, and the tour over it, as the windows are stacked.
  private func scene(_ s: Studio, _ screen: CGSize, dark: Bool, demoTime: Double?) throws
    -> (some View, TourLayout)
  {
    let frame = CGRect(origin: .zero, size: screen)
    let visible = CGRect(x: 0, y: 70, width: screen.width, height: screen.height - 95)
    let barSize = WidgetSize.of(s)
    let bar = WidgetPlace.frame(barSize, screen: frame, visible: visible, dock: nil)
    let icon = CGRect(x: screen.width - 260, y: screen.height - 24, width: 26, height: 22)
    let card = NSHostingView(rootView: TourCardView(s: s, demoTime: demoTime)).fittingSize
    let layout = TourLayout.make(
      target: s.tour?.target ?? .textBox, screen: frame, visible: visible, bar: bar, icon: icon,
      card: card)
    let stage = TourStage()
    stage.reducesMotion = true
    let hole = layout.hole.map { TourLayout.inView($0, screen: frame) } ?? .zero
    stage.hole = hole
    let asking = s.tourAsking
    func at<V: View>(_ view: V, _ rect: CGRect) -> some View {
      let r = TourLayout.inView(rect, screen: frame)
      return view.frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
    }
    let ask = TourPlace.card(
      NSHostingView(rootView: TourAskView(s: s)).fittingSize, hole: nil, avoid: [], screen: visible)
    // The bar is always dark, in a window of its own.
    let barPicture = try drawn(Indicator(s: s), bar.size, dark: true)
    let view = ZStack(alignment: .topLeading) {
      // Stands for whatever the person has open.
      LinearGradient(colors: [Color(white: 0.78), Color(white: 0.55)], startPoint: .top, endPoint: .bottom)
      Color(white: 0.9).frame(height: 25)
      at(Image(systemName: "waveform").foregroundStyle(.black), icon)
      if !asking {
        TourDimView(stage: stage)
        at(TourPracticeView(s: s), layout.practice)
      }
      at(Image(nsImage: barPicture), bar)
      if asking {
        at(TourAskView(s: s), ask)
      } else {
        at(TourCardView(s: s, demoTime: demoTime), layout.card)
        if demoTime != nil {
          TourDemoView(
            s: s, target: hole,
            textBox: TourLayout.inView(
              TourWindow.place(TourWindow.textBox, in: layout.practice), screen: frame),
            demoTime: demoTime)
        }
      }
    }.frame(width: screen.width, height: screen.height, alignment: .topLeading)
    return (view, layout)
  }

  private func save(_ s: Studio, _ name: String, demoTime: Double? = nil) throws {
    let folder = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"]
    for (size, screen) in Self.screens {
      for dark in [true, false] {
        s.library.preferences.appearance = dark ? .dark : .light
        let (view, layout) = try scene(s, screen, dark: dark, demoTime: demoTime)
        // Every card is on the screen and over neither what it explains nor the practice window.
        if s.tour != nil {
          let whole = CGRect(origin: .zero, size: screen)
          #expect(whole.contains(layout.card), "\(name) \(size)")
          #expect(!layout.card.intersects(layout.practice), "\(name) \(size)")
          if let hole = layout.hole { #expect(!layout.card.intersects(hole), "\(name) \(size)") }
        }
        guard let folder else { continue }
        let picture = try drawn(view, screen, dark: dark)
        let data = try #require((picture.representations.first as? NSBitmapImageRep)?
          .representation(using: .png, properties: [:]))
        try Files.dir(URL(fileURLWithPath: folder))
        try data.write(
          to: URL(fileURLWithPath: folder)
            .appendingPathComponent("tour-\(name)-\(size)-\(dark ? "dark" : "light").png"))
      }
    }
  }

  @Test func everyStepFitsAndCanBeLookedAt() throws {
    let b = SnapBench()
    defer { b.end() }
    let s = b.s
    allow(s)
    s.ready = true
    s.askForTour()
    try save(s, "0-ask")
    s.startTour()
    for (index, step) in TourStep.allCases.enumerated() {
      #expect(s.tour?.step == step)
      s.heldModifiers = 0
      try save(s, "\(index + 1)-\(step.rawValue)")
      if step != .ready {
        s.showTourDemo()
        try save(s, "\(index + 1)-\(step.rawValue)-showme", demoTime: TourDemo.length(step) * 0.55)
        try save(s, "\(index + 1)-\(step.rawValue)-showme-end", demoTime: TourDemo.length(step))
        s.demoStarted = nil
        s.skipTourStep()
      }
    }
    s.endTour()
    // The bar open under the pointer.
    s.startTour(from: .bar)
    s.widgetHovered = true
    try save(s, "7-bar-open")
    s.widgetHovered = false
    s.endTour()
    // With a permission missing the card asks for it, and what worked says so.
    s.screen = false
    s.startTour(from: .snap)
    try save(s, "7-snap-not-allowed")
    s.screen = true
    s.endTour()
    s.startTour()
    s.heldModifiers = s.keys.bindings[.toggle]?.mods ?? 0
    s.practiceSpoke("Hello, this is my first dictation.", shots: [], handsFree: false)
    try save(s, "7-talk-worked")
    s.endTour()
  }
}
