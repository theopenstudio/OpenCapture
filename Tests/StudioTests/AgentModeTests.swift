import AVFoundation
import AppKit
import DictationCore
import FluidAudio
import SwiftUI
import Testing

@testable import Studio

func temporaryFolder() -> URL {
  FileManager.default.temporaryDirectory.appendingPathComponent("OpenCapture-agent-" + UUID().uuidString)
}
private func picture(_ width: Int = 640, _ height: Int = 400) -> CGImage {
  let c = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.8, alpha: 1))
  c.fill(CGRect(x: 0, y: 0, width: width, height: height))
  return c.makeImage()!
}
@MainActor private final class Target: PromptTarget {
  var bundle: String?, current = true, got = [String](), leaveAfter = Int.max
  let board: NSPasteboard
  init(_ bundle: String?, _ board: NSPasteboard) {
    self.bundle = bundle
    self.board = board
  }
  func isCurrent() -> Bool { current && got.count < leaveAfter }
  func paste() {
    got.append(board.string(forType: .fileURL).map { "file " + URL(string: $0)!.lastPathComponent }
      ?? board.string(forType: .string) ?? "nothing")
  }
}

@MainActor struct AgentModeTests {
  private func board() -> NSPasteboard {
    NSPasteboard(name: .init("OpenCapture-agent-" + UUID().uuidString))
  }
  private func studio(_ folder: URL) -> Studio {
    let s = Studio(root: folder)
    s.shelfFolder.root = folder.appendingPathComponent("shelf")
    s.clipboard = MenuTests.Board()
    s.keysReleased = {}
    s.defaults = UserDefaults(suiteName: folder.lastPathComponent)!
    return s
  }
  private func shot(_ number: Int, in folder: URL) throws -> Shot {
    let url = folder.appendingPathComponent("\(number).png")
    try ScreenPicture.save(picture(), to: url)
    return Shot(number: number, url: url, start: 0, end: 1, thumbnail: NSImage())
  }

  @Test func tokensBecomeTimedWords() {
    let tokens = [("▁Make", 0.0), ("▁th", 0.4), ("is", 0.5), (",", 0.6), (" red", 0.9)].map {
      TokenTiming(token: $0.0, tokenId: 0, startTime: $0.1, endTime: $0.1 + 0.1, confidence: 1)
    }
    let words = SpeechEngine.words(tokens)
    #expect(words.map(\.text) == ["Make", "this,", "red"])
    #expect(words[1].start == 0.4 && abs(words[1].end - 0.7) < 0.001)
  }
  @Test func pictureAreaHasSurroundingsAndStaysOnItsScreen() {
    let second = CGRect(x: -1920, y: 200, width: 1920, height: 1080)
    let small = ScreenPicture.area(CGRect(x: -1910, y: 1260, width: 40, height: 20), in: second)
    #expect(small.width >= 320 && small.height >= 200 && second.contains(small))
    let large = ScreenPicture.area(second.insetBy(dx: 5, dy: 5), in: second)
    #expect(large == second)
  }
  @Test func circleIsDrawnWhereItWasMade() throws {
    let area = CGRect(x: 100, y: 100, width: 320, height: 200)
    let box = [CGPoint(x: 150, y: 150), CGPoint(x: 250, y: 150), CGPoint(x: 250, y: 250), CGPoint(x: 150, y: 250)]
    let marked = NSBitmapImageRep(cgImage: try #require(
      ScreenPicture.mark(picture(), circle: box, area: area)))
    func green(_ x: Int, _ y: Int) -> Bool {
      let c = marked.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
      return c.greenComponent > 0.6 && c.blueComponent < 0.5
    }
    // The left edge at x 150 is 100 pixels in; rows count from the top.
    #expect(green(100, 200) && green(300, 200) && !green(200, 200) && !green(20, 20))
  }
  private func drawn(_ rx: Double, _ ry: Double, from: Double, at center: CGPoint) throws -> LoopFinder.Loop {
    var finder = LoopFinder()
    return try #require((0...60).compactMap { i -> LoopFinder.Loop? in
      let a = from + Double(i) / 60 * 2 * .pi
      return finder.add(
        CGPoint(x: (center.x + rx * cos(a)).rounded(), y: (center.y + ry * sin(a)).rounded()), at: Double(i) / 60)
    }.first)
  }
  @Test func theSavedCircleIsRoundWhereItCloses() throws {
    let area = CGRect(x: 100, y: 100, width: 320, height: 200)
    for from in stride(from: 0.0, to: 6, by: 0.7) {
      let loop = try drawn(80, 80, from: from, at: CGPoint(x: 260, y: 200))
      let marked = NSBitmapImageRep(cgImage: try #require(
        ScreenPicture.mark(picture(), circle: loop.points, area: area)))
      let scale = Double(marked.pixelsWide) / 320
      // All the way around, the line is where a circle is. Half of the gap was 2.7 points inside it.
      for degree in 0..<360 {
        let a = Double(degree) * .pi / 180
        let x = Int((160 + 80 * cos(a)) * scale), y = marked.pixelsHigh - 1 - Int((100 + 80 * sin(a)) * scale)
        let c = try #require(marked.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
        #expect(c.greenComponent > 0.6 && c.blueComponent < 0.5, "\(degree) of a circle from \(from)")
      }
    }
  }
  @Test func theNumberSitsOnTheLine() throws {
    let screen = CGRect(x: -1600, y: 100, width: 1600, height: 1000)
    for (rx, ry) in [(30.0, 30.0), (120, 60), (60, 160), (300, 200)] {
      let loop = try drawn(rx, ry, from: 1, at: CGPoint(x: -800, y: 600))
      let spot = PointerTrail.badge(loop, in: screen)
      let near = try #require(loop.points.map { hypot($0.x - spot.x, $0.y - spot.y) }.min())
      #expect(near < 1 && spot.x > -800 && spot.y > 600)
    }
    // At the corner of the screen all of it stays on the screen.
    let corner = PointerTrail.badge(try drawn(60, 60, from: 1, at: CGPoint(x: -50, y: 1050)), in: screen)
    let half = PointerTrail.badgeSize / 2
    #expect(corner.x + half <= screen.maxX && corner.y + half <= screen.maxY)
    guard let folder = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] else { return }
    let c = try #require(CGContext(
      data: nil, width: 1600, height: 640, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    c.setFillColor(CGColor(gray: 0.96, alpha: 1))
    c.fill(CGRect(x: 0, y: 0, width: 1600, height: 640))
    c.scaleBy(x: 2, y: 2)
    let view = CGRect(x: 0, y: 0, width: 800, height: 320)
    for (i, size) in [(80.0, 80.0), (110, 50), (50, 110)].enumerated() {
      let loop = try drawn(size.0, size.1, from: Double(i) * 2, at: CGPoint(x: 140 + 260 * i, y: 160))
      PointerTrail.ring(loop, [1, 2, 12][i], in: view, scale: 2).render(in: c)
    }
    try ScreenPicture.save(try #require(c.makeImage()), to: URL(fileURLWithPath: folder + "/circles.png"))
  }
  /// A real screenshot. Runs only where the test runner may record the screen.
  @Test(.enabled(if: ScreenPicture.allowed))
  func realPictureShowsTheRightPlaceWithoutOurOwnWindows() async throws {
    _ = NSApplication.shared
    let screen = try #require(NSScreen.screens.first)
    let area = CGRect(x: screen.frame.minX + 40, y: screen.frame.minY + 300, width: 320, height: 200)
    func panel(_ rect: CGRect, _ color: NSColor) -> NSPanel {
      let p = NSPanel(
        contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
      p.isReleasedWhenClosed = false
      p.level = .statusBar
      p.ignoresMouseEvents = true
      p.backgroundColor = color
      p.orderFrontRegardless()
      return p
    }
    let shown = panel(CGRect(x: area.minX, y: area.minY, width: 60, height: 40), .red)
    let ours = panel(CGRect(x: area.maxX - 60, y: area.maxY - 40, width: 60, height: 40), .red)
    defer {
      shown.close()
      ours.close()
    }
    let display = try #require(
      screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID)
    let started = ProcessInfo.processInfo.systemUptime
    let scale = Int(screen.backingScaleFactor)
    var pixels: NSBitmapImageRep?
    func red(_ x: Int, _ y: Int) -> Bool {
      guard let c = pixels?.colorAt(x: x * scale, y: y * scale)?.usingColorSpace(.sRGB) else {
        return false
      }
      return c.redComponent > 0.8 && c.greenComponent < 0.4 && c.blueComponent < 0.4
    }
    // A busy Mac can take a moment to put the panels on screen.
    for _ in 0..<12 {
      try await Task.sleep(nanoseconds: 250_000_000)
      let image = try await ScreenPicture.take(
        .init(
          area: area, screen: screen.frame, display: display, scale: screen.backingScaleFactor,
          circle: [], hidden: [CGWindowID(ours.windowNumber)]))
      #expect(image.width == 320 * scale && image.height == 200 * scale)
      pixels = NSBitmapImageRep(cgImage: image)
      if red(30, 180) { break }
    }
    print("PICTURE", ProcessInfo.processInfo.systemUptime - started, "s")
    #expect(pixels != nil && red(30, 180))  // Bottom left, counted from the top.
    #expect(!red(290, 20))  // Our own window is left out.
  }
  @Test func onlyOurOldFoldersAreDeleted() throws {
    let root = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let shelf = ShelfFolder(root: root)
    let now = Date()
    let old = try shelf.make(now: now.addingTimeInterval(-90000)), kept = try shelf.make(now: now)
    let again = try shelf.make(now: now)
    #expect(again != kept && again.lastPathComponent.hasSuffix("-2"))
    let other = root.appendingPathComponent("notes"), outside = temporaryFolder()
    let link = root.appendingPathComponent("20200101-000000")
    for folder in [other, outside] {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    defer { try? FileManager.default.removeItem(at: outside) }
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
    for url in [old, other, outside] {
      try FileManager.default.setAttributes(
        [.modificationDate: now.addingTimeInterval(-90000)], ofItemAtPath: url.path)
    }
    shelf.removeOld(now: now)
    let left = try FileManager.default.contentsOfDirectory(atPath: root.path)
    #expect(Set(left) == [kept.lastPathComponent, again.lastPathComponent, "notes", "20200101-000000"])
    shelf.remove(link)
    shelf.remove(outside)
    #expect(FileManager.default.fileExists(atPath: outside.path))
    let mode = try FileManager.default.attributesOfItem(atPath: kept.path)[.posixPermissions] as? Int
    #expect(mode == 0o700)
  }

  // MARK: Pasting

  /// Keeps what was on the clipboard at each paste, and what a plain text box makes of it.
  private final class Reader: PromptTarget {
    let bundle: String?, board: NSPasteboard
    var types = [Set<String>](), typed = [String](), leaveAfter = Int.max
    var fileLists = [[String]]()
    var marked = [[Bool]]()
    init(_ bundle: String, _ board: NSPasteboard) {
      self.bundle = bundle
      self.board = board
    }
    func isCurrent() -> Bool { types.count < leaveAfter }
    func paste() {
      let own: [NSPasteboard.PasteboardType] = [.string, .fileURL, .png]
      let items = board.pasteboardItems ?? []
      let item = items.first
      types.append(Set(own.filter { item?.types.contains($0) == true }.map(\.rawValue)))
      fileLists.append(items.compactMap { $0.string(forType: .fileURL) })
      marked.append(items.map { item in ClipboardLoan.marks.allSatisfy(item.types.contains) })
      let box = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
      box.isRichText = false
      box.readSelection(from: board)
      typed.append(box.string)
    }
  }
  private let text = NSPasteboard.PasteboardType.string.rawValue
  private let file = NSPasteboard.PasteboardType.fileURL.rawValue
  private let png = NSPasteboard.PasteboardType.png.rawValue
  private func pasted(
    into bundle: String, _ board: NSPasteboard, folder: URL, linksOnly: Bool = false,
    leaveAfter: Int = .max
  ) async throws -> (Reader, Bool) {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let shots = try [shot(1, in: folder), shot(2, in: folder)]
    let style = PasteStyle.of(bundle, linksOnly: linksOnly)
    let target = Reader(bundle, board)
    target.leaveAfter = leaveAfter
    let done = await PromptPaste.run(
      style.steps(
        "Make [image 1] and [image 2] red",
        files: shots.map { (number: $0.number, path: $0.url.path) }),
      style: style, files: Dictionary(uniqueKeysWithValues: shots.map { ($0.number, $0.url) }),
      target: target, board: board, wait: { _ in })
    return (target, done)
  }
  @Test func eachKindOfAppGetsItsClipboardTypes() async throws {
    let root = temporaryFolder(), board = board()
    defer { try? FileManager.default.removeItem(at: root); board.releaseGlobally() }
    board.clearContents()
    board.setString("mine", forType: .string)
    let known = try await pasted(into: "com.t3tools.t3code", board, folder: root).0
    #expect(known.types == [[text], [file]])
    let browser = try await pasted(into: "com.google.Chrome", board, folder: root).0
    #expect(browser.types == [[text], [png], [png]])
    let editor = try await pasted(into: "com.microsoft.VSCode", board, folder: root).0
    #expect(editor.types == [[text]])
    let terminal = try await pasted(into: "com.apple.Terminal", board, folder: root).0
    #expect(terminal.types == Array(repeating: [text], count: 5))
    #expect(board.string(forType: .string) == "mine")
  }
  @Test func promptPasteSendsOrderedFileURLsTogetherToT3() async {
    let board = board()
    defer { board.releaseGlobally() }
    board.clearContents()
    board.setString("mine", forType: .string)
    let image = URL(fileURLWithPath: "/a/1.png")
    let video = URL(fileURLWithPath: "/a/2.mov")
    let target = Reader("com.t3tools.t3code", board)
    var pauses = [Double]()
    let done = await PromptPaste.run(
      [.text("Watch [image 2], then see [image 1]"), .picture(2), .picture(1)],
      style: .pictures, files: [1: image, 2: video], target: target, board: board,
      wait: { pauses.append($0) })
    #expect(done)
    #expect(target.typed.first == "Watch [image 2], then see [image 1]")
    #expect(target.types == [[text], [file]])
    #expect(target.fileLists == [[], [video.absoluteString, image.absoluteString]])
    #expect(target.marked == [[true], [true, true]])
    #expect(pauses == [0.5, 1.0])
    #expect(board.string(forType: .string) == "mine")
  }
  @Test(arguments: [2, 40]) func pasteAllUsesOneWaitForMixedT3Attachments(count: Int) async {
    let board = board()
    defer { board.releaseGlobally() }
    let files = (0..<count).map {
      URL(fileURLWithPath: "/a/\($0).\($0.isMultiple(of: 2) ? "png" : "mov")")
    }
    let target = Reader("com.t3tools.t3code", board)
    let style = PasteStyle.of(target.bundle)
    var pauses = [Double]()
    let done = await PromptPaste.run(
      style.steps(files: files.map(\.path)), style: style,
      files: Dictionary(uniqueKeysWithValues: files.enumerated().map { ($0, $1) }),
      target: target, board: board, wait: { pauses.append($0) })
    #expect(done)
    #expect(target.types == [[file]])
    #expect(target.fileLists == [files.map(\.absoluteString)])
    #expect(pauses == [1.0])
  }
  @Test(arguments: ["com.t3tools.t3code", "com.anthropic.claudefordesktop"])
  func manualPasteKeepsPngForASingleFile(bundle: String) async throws {
    let root = temporaryFolder(), board = board()
    defer { try? FileManager.default.removeItem(at: root); board.releaseGlobally() }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let image = try shot(1, in: root).url
    let target = Reader(bundle, board)
    let style = PasteStyle.of(target.bundle)
    let done = await PromptPaste.run(
      style.steps(files: [image.path]), style: style, files: [0: image], target: target,
      board: board, wait: { _ in })
    #expect(done)
    #expect(target.types == [[file, png]])
    #expect(target.fileLists == [[image.absoluteString]])
  }
  @Test func manualPasteKeepsSeparatePastesForOtherPictureDestinations() async {
    let board = board()
    defer { board.releaseGlobally() }
    let target = Reader("com.anthropic.claudefordesktop", board)
    let image = URL(fileURLWithPath: "/a/1.png"), video = URL(fileURLWithPath: "/a/2.mov")
    let done = await PromptPaste.run(
      [.picture(1), .picture(2)], style: .pictures, files: [1: image, 2: video],
      target: target, board: board, wait: { _ in })
    #expect(done)
    #expect(target.fileLists == [[image.absoluteString], [video.absoluteString]])
  }
  @Test func aTextBoxInAnUnknownAppGetsNothingFromThePictures() async throws {
    let root = temporaryFolder(), board = board()
    defer { try? FileManager.default.removeItem(at: root); board.releaseGlobally() }
    let (target, done) = try await pasted(into: "com.example.notes", board, folder: root)
    #expect(done && target.typed.count == 3)
    #expect(target.typed[0].hasPrefix("Make [image 1] and [image 2] red\n\n[image 1] "))
    #expect(Array(target.typed.dropFirst()) == ["", ""])
    // Why no file link goes there: the same box types its path.
    board.clearContents()
    board.writeObjects([root.appendingPathComponent("1.png") as NSURL])
    let box = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
    box.isRichText = false
    box.readSelection(from: board)
    #expect(box.string.hasSuffix("1.png"))
  }
  @Test func stoppingBetweenPicturesPutsTheClipboardBack() async throws {
    let root = temporaryFolder(), board = board()
    defer { try? FileManager.default.removeItem(at: root); board.releaseGlobally() }
    board.clearContents()
    board.setString("mine", forType: .string)
    let (target, done) = try await pasted(into: "com.apple.Safari", board, folder: root, leaveAfter: 2)
    #expect(!done && target.types == [[text], [png]])
    #expect(board.string(forType: .string) == "mine")
  }
  @Test func historyPastesPicturesWithoutReplacingWaitingPrompts() async throws {
    let root = temporaryFolder(), board = board()
    defer { try? FileManager.default.removeItem(at: root); board.releaseGlobally() }
    let s = studio(root)
    s.promptBoard = board
    let folder = try s.shelfFolder.make()
    let old = Shelf(text: "Move this [image 1] beside this [image 2]",
                    shots: try [shot(1, in: folder), shot(2, in: folder)])
    let copy = MenuTests.Board()
    s.clipboard = copy
    #expect(s.copyPrompt(old))
    #expect(copy.text == old.text + "\n\n[image 1] " + old.shots[0].url.path
      + "\n[image 2] " + old.shots[1].url.path)
    let waiting = Shelf(text: "Still editing"), previous = Shelf(text: "Previous")
    s.shelf = waiting
    s.pastedShelf = previous
    let target = Reader("com.t3tools.t3code", board)
    s.promptTarget = { target }
    s.pasteShelf(history: old)
    try await settle(s)
    #expect(target.typed.first == old.text)
    #expect(target.types == [[text], [file]])
    #expect(target.fileLists == [[], old.shots.map { $0.url.absoluteString }])
    #expect(s.shelf?.id == waiting.id && s.pastedShelf?.id == previous.id)
  }
  @Test func linksChosenInSettingsSendNoPicture() async throws {
    let root = temporaryFolder(), board = board()
    defer { try? FileManager.default.removeItem(at: root); board.releaseGlobally() }
    let s = studio(root)
    #expect(s.pasteStyle("com.anthropic.claudefordesktop") == .pictures)
    s.library.preferences.pictureArrival = .links
    #expect(s.pasteStyle("com.anthropic.claudefordesktop") == .links)
    #expect(s.pasteStyle("com.apple.Terminal") == .paths)
    let saved = try JSONDecoder().decode(
      Preferences.self, from: JSONEncoder().encode(s.library.preferences))
    #expect(saved.pictureArrival == .links)
    s.promptBoard = board
    let folder = try s.shelfFolder.make()
    s.takeFolder = folder
    s.putOnShelf("", words: [], shots: [try shot(1, in: folder)])
    let target = Reader("com.anthropic.claudefordesktop", board)
    s.promptTarget = { target }
    s.act(.recall)
    try await settle(s)
    #expect(target.types == [[text]] && s.receipt == Studio.promptPasted)
  }
  @Test func undoLastPasteIsNotOfferedAfterAPrompt() async throws {
    let root = temporaryFolder(), board = board()
    defer { try? FileManager.default.removeItem(at: root); board.releaseGlobally() }
    let s = studio(root)
    s.promptBoard = board
    let folder = try s.shelfFolder.make()
    s.takeFolder = folder
    s.putOnShelf("Red", words: [], shots: [try shot(1, in: folder)])
    let target = Reader("com.apple.Safari", board)
    s.promptTarget = { target }
    // A dictation was pasted a moment ago and could still be taken back.
    s.remaining = 5
    s.act(.recall)
    try await settle(s)
    #expect(s.remaining == 0 && s.receipt == Studio.promptPasted)
  }
  @Test func pasteSendsEachStepAndPutsTheClipboardBack() async {
    let board = board()
    defer { board.releaseGlobally() }
    board.clearContents()
    board.setString("mine", forType: .string)
    let target = Target("com.anthropic.claudefordesktop", board)
    let files = [1: URL(fileURLWithPath: "/a/1.png"), 2: URL(fileURLWithPath: "/a/2.png")]
    let done = await PromptPaste.run(
      [.text("Make this"), .picture(1), .picture(2)], style: .pictures, files: files, target: target,
      board: board, wait: { _ in })
    #expect(done && target.got == ["Make this", "file 1.png", "file 2.png"])
    #expect(board.string(forType: .string) == "mine")
  }
  @Test func pasteStopsWhenTheWindowOrClipboardChanges() async {
    let board = board()
    defer { board.releaseGlobally() }
    board.clearContents()
    board.setString("mine", forType: .string)
    let target = Target(nil, board)
    target.leaveAfter = 1
    let steps: [PasteStyle.Step] = [.text("one"), .path(1), .text("two")]
    let files = [1: URL(fileURLWithPath: "/a/1.png")]
    #expect(await !PromptPaste.run(steps, style: .paths, files: files, target: target, board: board, wait: { _ in }))
    #expect(target.got == ["one"] && board.string(forType: .string) == "mine")
    let second = Target(nil, board)
    let done = await PromptPaste.run(
      steps, style: .paths, files: files, target: second, board: board,
      wait: { _ in
        board.clearContents()
        board.setString("newer", forType: .string)
      })
    #expect(!done && second.got == ["one"] && board.string(forType: .string) == "newer")
  }
  private func settle(_ s: Studio) async throws {
    for _ in 0..<400 where s.pasting { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(!s.pasting)
  }
  @Test func pasteBackRepeatsCompletedCaptureUntilNewDictation() async throws {
    let root = temporaryFolder().resolvingSymlinksInPath(), board = board()
    defer { try? FileManager.default.removeItem(at: root); board.releaseGlobally() }
    let s = studio(root)
    s.promptBoard = board
    s.destinationProvider = { nil }
    let folder = try s.shelfFolder.make()
    var entry = Entry(raw: "Compare", clean: "Compare", model: "fixture", mode: .light,
                      profile: .standard, application: "Notes", seconds: 2, asrSeconds: 0.1,
                      cleanSeconds: 0.1, dictionary: [], instruction: "")
    let capture = Shelf(take: entry.id, text: "Compare [image 1] and [image 2]",
                        shots: try [shot(1, in: folder), shot(2, in: folder)], folder: folder)
    entry.date = capture.made.addingTimeInterval(1)
    s.library.entries = [entry]
    s.shelf = capture
    let target = Reader("com.t3tools.t3code", board)
    s.promptTarget = { target }
    s.pasteShelf()
    try await settle(s)
    #expect(s.shelf == nil)
    s.act(.recall)
    try await settle(s)
    let files = capture.shots.map { $0.url.absoluteString }
    #expect(target.fileLists == [[], files, [], files])
    #expect(target.typed.filter { $0 == capture.text }.count == 2)

    s.pastedShelf = nil
    s.prompts.reload()
    s.library.entries[0].correction = "Updated"
    s.act(.recall)
    try await settle(s)
    let replay = target.fileLists.suffix(2).map { batch in
      batch.compactMap { URL(string: $0)?.resolvingSymlinksInPath().path }
    }
    #expect(replay == [[], capture.shots.map { $0.url.resolvingSymlinksInPath().path }])
    #expect(target.typed.contains { $0.contains("Updated") })
    entry.id = UUID()
    entry.clean = "New words"
    s.library.entries.insert(entry, at: 0)
    s.act(.recall)
    try await settle(s)
    #expect(s.clipboard.contains("New words"))
    #expect(target.fileLists.count == 6)
  }
  @Test func pasteBackBatchesManualRetryAfterMissingFocus() async throws {
    let root = temporaryFolder(), board = board()
    defer { try? FileManager.default.removeItem(at: root); board.releaseGlobally() }
    let s = studio(root)
    s.promptBoard = board
    let folder = try s.shelfFolder.make()
    let waiting = Shelf(text: "Compare [image 1] and [image 2]",
                        shots: try [shot(1, in: folder), shot(2, in: folder)])
    s.shelf = waiting
    s.promptTarget = { nil }
    s.act(.recall)
    try await settle(s)
    #expect(s.shelf?.id == waiting.id && s.receipt.hasPrefix("Click a text box"))

    let target = Reader("com.t3tools.t3code", board)
    s.promptTarget = { target }
    s.act(.recall)
    try await settle(s)
    #expect(target.typed.first == waiting.text)
    #expect(target.types == [[text], [file]])
    #expect(target.fileLists == [[], waiting.shots.map { $0.url.absoluteString }])
    #expect(s.shelf == nil && s.receipt == Studio.promptPasted)
  }
  @Test func pasteShortcutEmptiesTheShelfAndItCanComeBack() async throws {
    let root = temporaryFolder(), board = board()
    defer { try? FileManager.default.removeItem(at: root); board.releaseGlobally() }
    let s = studio(root)
    s.promptBoard = board
    let folder = try s.shelfFolder.make()
    s.takeFolder = folder
    s.putOnShelf(
      "Make this red", words: [.init("Make", 0, 0.2), .init("this", 0.3, 0.5), .init("red", 0.6, 0.8)],
      shots: [try shot(1, in: folder)])
    #expect(s.shelf?.text == "Make this [image 1] red" && s.showsShelf)

    // Nowhere to paste: nothing is lost.
    s.promptTarget = { nil }
    s.act(.recall)
    try await settle(s)
    #expect(s.shelf != nil && s.receipt.hasPrefix("Click a text box"))

    let target = Target("com.apple.Terminal", board)
    s.promptTarget = { target }
    s.act(.recall)
    try await settle(s)
    #expect(target.got == ["Make this ", folder.path + "/1.png", " red"])
    #expect(s.shelf == nil && s.receipt == Studio.promptPasted)
    #expect(FileManager.default.fileExists(atPath: folder.path + "/1.png"))
    s.bringBack()
    #expect(s.shelf?.text == "Make this [image 1] red" && s.showsShelf)
    // The agent may still read these files, so Clear only hides the prompt.
    s.clearShelf()
    #expect(s.shelf == nil && FileManager.default.fileExists(atPath: folder.path))
  }
  @Test func shelfCanBeEditedCopiedAndCleared() throws {
    let root = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let s = studio(root), folder = try s.shelfFolder.make()
    s.takeFolder = folder
    s.putOnShelf("First", words: [.init("First", 0, 1)], shots: [try shot(1, in: folder), try shot(2, in: folder)])
    #expect(s.shelf?.text == "First [image 1] [image 2]" && s.shelf?.words == "First")
    s.editShelf("First one")
    #expect(s.shelf?.text == "First [image 1] [image 2] one")
    s.editShelf("First")
    s.removeShot(1)
    #expect(s.shelf?.text == "First [image 2]" && s.shelf?.shots.map(\.number) == [2])
    #expect(!FileManager.default.fileExists(atPath: folder.path + "/1.png"))
    s.foldShelf()
    #expect(!s.showsShelf && s.shelf != nil)
    s.openShelf()
    s.editShelf("")
    s.removeShot(2)
    #expect(s.shelf == nil && !FileManager.default.fileExists(atPath: folder.path))
    let next = try s.shelfFolder.make()
    s.takeFolder = next
    s.putOnShelf("", words: [], shots: [try shot(1, in: next)])
    #expect(s.copyShelf())
    #expect((s.clipboard as! MenuTests.Board).text == "[image 1] \(next.path)/1.png")
  }

  @Test func everyHoldStartsANewPrompt() throws {
    let root = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: root) }
    let s = studio(root), first = try s.shelfFolder.make()
    s.takeFolder = first
    s.putOnShelf("First", words: [.init("First", 0, 1)], shots: [try shot(1, in: first)])
    s.endAgentTake(keepingPictures: true)
    let second = try s.shelfFolder.make()
    s.takeFolder = second
    s.putOnShelf("Second", words: [.init("Second", 0, 1)], shots: [try shot(1, in: second)])
    s.endAgentTake(keepingPictures: true)
    #expect(s.shelf?.text == "Second [image 1]" && s.shelf?.shots.count == 1)
    #expect(s.shelf?.folder == second)
    // The one before was never pasted, so it can be shown again, both ways.
    s.bringBack()
    #expect(s.shelf?.text == "First [image 1]" && s.shelf?.shots.first?.url.path == first.path + "/1.png")
    #expect(FileManager.default.fileExists(atPath: first.path + "/1.png"))
    s.bringBack()
    #expect(s.shelf?.text == "Second [image 1]")
  }
  @Test func missingWordsNameTheMicrophone() {
    #expect(Studio.unheard("RØDE PodMic USB") == "No speech heard · RØDE PodMic USB")
    #expect(Studio.unheard(nil) == "No speech heard")
    var shelf = Shelf(text: "[image 1]")
    let height = ShelfBox.size(shelf).height
    shelf.unheard = "RØDE PodMic USB"
    #expect(ShelfBox.size(shelf).height == height + 34)
  }

  // MARK: Shortcuts
  @Test func eachShortcutKeepsItsOwnKeys() {
    let s = studio(temporaryFolder())
    #expect(s.agentShortcut == BindingKey(3))
    s.keys.bindings[.toggle] = .init(3)
    #expect(s.agentShortcut == BindingKey(10))
    s.library.preferences.agentBinding = .init(5)
    #expect(s.agentShortcut == BindingKey(5))
    s.keys.bindings[.toggle] = .init(5)
    #expect(s.agentShortcut == BindingKey(3))
    s.library.preferences.agentOff = true
    #expect(s.agentShortcut == nil)
  }
  @Test func settingsSavedBeforeAgentModeStillLoad() throws {
    var old = try #require(
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(Library())) as? [String: Any])
    var preferences = try #require(old["preferences"] as? [String: Any])
    #expect(preferences["agentBinding"] == nil && preferences["agentOff"] == nil)
    preferences["undoSeconds"] = 9
    old["preferences"] = preferences
    let read = try JSONDecoder().decode(Library.self, from: JSONSerialization.data(withJSONObject: old))
    #expect(read.preferences.undoSeconds == 9 && read.preferences.agentBinding == nil)
  }
  /// Real key routing and timing, with a stand-in for the recorder.
  @Test func holdingEitherPairStartsOnlyThatMode() async throws {
    for (dictate, agent) in [(10, 3), (3, 10)] {
      let keys = Keys()
      var phase = Phase.idle, agentTake = false, log = [String]()
      keys.bindings[.toggle] = .init(dictate)
      keys.bindings[.lock] = .init(dictate, 49)
      keys.agentKey = .init(agent)
      keys.phase = { phase }
      keys.agentTake = { agentTake }
      func handle(_ name: String, _ effect: HoldEffect) {
        log.append("\(name) \(effect)")
        if effect == .start { phase = .recording; agentTake = name == "agent" }
        if effect == .finish || effect == .cancel { phase = .idle; agentTake = false }
      }
      keys.onHold = { handle("dictate", $0) }
      keys.onAgentHold = { handle("agent", $0) }
      keys.onAgentInterrupted = { log.append("interrupted"); phase = .idle; agentTake = false }
      keys.onAction = { log.append("action \($0)") }
      func pause(_ ms: UInt64 = 130) async throws { try await Task.sleep(nanoseconds: ms * 1_000_000) }
      func hold(_ mods: Int, _ first: Int) async throws {
        _ = keys.route(.flags(first))
        _ = keys.route(.flags(mods))
        try await pause()
      }
      func release(_ first: Int) async throws {
        _ = keys.route(.flags(first))
        _ = keys.route(.flags(0))
        try await pause(30)
      }
      for shared in [2, 1, 8] {
        if shared & dictate != 0 {
          try await hold(dictate, shared)
          try await release(shared)
          #expect(log == ["dictate start", "dictate finish"])
          log = []
        }
        if shared & agent != 0 {
          try await hold(agent, shared)
          try await release(shared)
          #expect(log == ["agent start", "agent finish"])
          log = []
        }
      }
      // The other pair does nothing while one is recording.
      try await hold(agent, 2)
      _ = keys.route(.flags(11))
      _ = keys.route(.flags(dictate))
      try await pause()
      _ = keys.route(.flags(0))
      try await pause(30)
      #expect(log == ["agent start", "agent finish"])
      log = []
      // The start of another app's shortcut leaves no recording behind.
      try await hold(agent, 2)
      #expect(!keys.route(.down(34, agent, false)))
      try await pause(30)
      #expect(!keys.route(.up(34)))
      _ = keys.route(.flags(0))
      try await pause(30)
      #expect(log.prefix(2) == ["agent start", "interrupted"] && phase == .idle)
      log = []
      // A quick tap or a fast shortcut never starts a take.
      _ = keys.route(.flags(agent))
      _ = keys.route(.down(34, agent, false))
      try await pause()
      _ = keys.route(.up(34))
      _ = keys.route(.flags(0))
      try await pause(30)
      #expect(log.isEmpty)
      // Paste is unaffected.
      #expect(keys.route(.down(9, 9, false)))
      _ = keys.route(.up(9))
      try await pause(30)
      #expect(log == ["action recall"])
    }
  }

  // MARK: Setup
  @Test func setupIsShortAndShownOnce() {
    let root = temporaryFolder(), s = studio(root)
    defer { UserDefaults.standard.removePersistentDomain(forName: root.lastPathComponent) }
    s.startSetup(returning: false)
    #expect(s.setup == .permissions && !s.touring)
    s.nextSetupStep()
    #expect(s.setup == nil && s.defaults.bool(forKey: Studio.setupDone))
    // The tour follows, when nothing is in the way.
    s.endTour()
    // Once is enough.
    s.startSetup(returning: false)
    #expect(s.setup == nil && !s.touring)
  }
  @Test func screenRecordingClearsOnlyAnOutdatedApproval() {
    #expect(PermissionRequest("Screen Recording", access: false).reset == ["ScreenCapture"])
    #expect(PermissionRequest("Screen Recording", access: true).reset.isEmpty)
    #expect(PermissionRequest("Screen Recording", access: true).anchor == "ScreenCapture")
  }
}

extension DesktopTests {
  /// Records muted speech, circles while it plays and pastes, with the shipping
  /// panel and real models. Needs OPENCAPTURE_TEST_APP.
  @MainActor struct AgentFlowTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OPENCAPTURE_TEST_APP"] != nil))
    func talkCircleHoldAndPaste() async throws {
      _ = NSApplication.shared
      let environment = ProcessInfo.processInfo.environment
      let root = temporaryFolder()
      defer { try? FileManager.default.removeItem(at: root) }
      let s = Studio(
        root: root,
        resources: URL(fileURLWithPath: environment["OPENCAPTURE_TEST_APP"]!)
          .appendingPathComponent("Contents/Resources"))
      s.shelfFolder.root = root.appendingPathComponent("shelf")
      s.defaults = UserDefaults(suiteName: root.lastPathComponent)!
      defer { UserDefaults.standard.removePersistentDomain(forName: root.lastPathComponent) }
      let delegate = AppDelegate(studio: s)
      let panel = DockPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
        defer: false)
      panel.isReleasedWhenClosed = false
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.alphaValue = 0
      panel.becomesKeyOnlyIfNeeded = true
      panel.contentView = WidgetHost(rootView: Indicator(s: s))
      delegate.hud = panel
      defer { panel.close() }
      s.onHUD = { delegate.presentHUD($0) }
      let board = NSPasteboard(name: .init(root.lastPathComponent))
      defer { board.releaseGlobally() }
      s.clipboard = Clipboard(board)
      s.promptBoard = board
      s.keysReleased = {}
      s.destinationProvider = { nil }
      s.screenAllowed = { true }
      // Nothing may reach a real app, and these takes are read from the shelf.
      s.promptTarget = { nil }
      s.takePicture = { _ in
        try await Task.sleep(nanoseconds: 80_000_000)
        return picture()
      }
      s.launch(interactive: false)
      defer { Task { await s.shutdown() } }
      func waitFor(_ seconds: Double = 20, _ predicate: () -> Bool) async throws {
        let until = s.uptime + seconds
        while !predicate() {
          if s.uptime > until { throw Issue("Timed out. " + s.message) }
          try await Task.sleep(nanoseconds: 20_000_000)
        }
      }
      func snapshot(_ name: String, _ view: NSView? = nil) async throws {
        try await Task.sleep(nanoseconds: 150_000_000)
        guard let path = environment["OPENCAPTURE_WIDGET_CAPTURES"], let v = view ?? panel.contentView,
          let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)
        else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])?.write(
          to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
      }
      func circle(_ x: Double) -> Int? {
        var finder = LoopFinder()
        for i in 0...40 {
          let a = Double(i) / 40 * 2.1 * .pi
          if let loop = finder.add(
            CGPoint(x: x + 70 * cos(a), y: 400 + 45 * sin(a)), at: Double(i) * 0.02)
          {
            return s.circled(
              loop, screen: CGRect(x: 0, y: 0, width: 1600, height: 1000), display: 1, scale: 2)
          }
        }
        return nil
      }
      func pictures() -> [String] {
        (FileManager.default.enumerator(atPath: s.shelfFolder.root.path)?.allObjects as? [String] ?? [])
          .filter { $0.hasSuffix(".png") }
      }
      try await waitFor(90) { s.ready }
      let audio = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Verification/Audio")
      s.recorder.fixtureInput = audio.appendingPathComponent("dictation-2.wav")
      s.library.preferences.magicPaste = false

      s.agentGesture(.start)
      #expect(s.agentTake && s.phase == .recording && s.openingMicrophone)
      try await waitFor(3) { !s.openingMicrophone }
      s.gesture(.finish)  // The dictation keys do not end an agent take.
      #expect(s.phase == .recording)
      try await waitFor { s.elapsed > 1.2 }
      #expect(circle(500) == 1)
      try await waitFor { s.elapsed > 2.4 }
      #expect(circle(900) == 2)
      try await snapshot("agent-recording")
      try await waitFor { s.elapsed > 3.4 }
      s.agentGesture(.finish)
      try await waitFor { s.phase == .idle }
      let shelf = try #require(s.shelf)
      // The menu bar lists a prompt once, not also as the words it came from.
      #expect(shelf.take != nil && shelf.take == s.library.entries.first?.id)
      print("AGENT", shelf.text)
      #expect(PromptText.markers(in: shelf.text).map(\.number) == [1, 2])
      #expect(shelf.text.count > 30 && pictures().count == 2)
      #expect(!s.agentTake && s.showsShelf && s.library.entries.count == 1)
      #expect(!s.library.entries[0].clean.contains("[image"))
      try await snapshot("shelf")

      // Clicking the words takes the keyboard, and only then.
      #expect(panel.canBecomeKey && !panel.isKeyWindow)
      func takesKeyboard(_ x: CGFloat, _ y: CGFloat) -> Bool {
        panel.contentView?.hitTest(NSPoint(x: x, y: y))?.needsPanelToBecomeKey ?? false
      }
      let height = panel.frame.height
      #expect((0..<Int(height)).contains { takesKeyboard(90, CGFloat($0)) })
      #expect(!takesKeyboard(60, height - 18) && !takesKeyboard(60, 20))

      // Dictating over the open prompt shows the recording at once, and the
      // prompt stays folded afterwards.
      s.gesture(.start)
      #expect(s.phase == .recording && !s.showsShelf)
      #expect(WidgetSize.shows(s) != .shelf && panel.frame.height == WidgetSize.of(s).height)
      try await snapshot("recording-over-shelf")
      try await waitFor { s.elapsed > 1.5 }
      s.gesture(.finish)
      try await waitFor { s.phase == .idle }
      s.dismissReceipt()
      #expect(s.shelf?.text == shelf.text && !s.showsShelf)
      #expect(WidgetSize.shows(s) != .shelf && panel.frame.height == WidgetSize.of(s).height)

      // A cancelled take adds nothing and removes only its own picture.
      s.agentGesture(.start)
      try await waitFor { s.elapsed > 0.6 }
      #expect(circle(500) == 1)
      s.agentGesture(.cancel)
      try await waitFor { s.phase == .idle && pictures().count == 2 }
      #expect(s.shelf?.text == shelf.text)

      // Holding again starts over at picture 1.
      s.receipt = ""
      s.agentGesture(.start)
      try await waitFor { s.elapsed > 1.5 }
      #expect(circle(500) == 1)
      s.agentGesture(.finish)
      try await waitFor { s.phase == .idle }
      #expect(PromptText.markers(in: s.shelf!.text).map(\.number) == [1])
      #expect(s.shelf?.shots.count == 1 && s.shelf?.unheard == nil && pictures().count == 3)
      try await snapshot("shelf-second")
      s.bringBack()
      #expect(s.shelf?.text == shelf.text)
      s.foldShelf()
      #expect(!panel.canBecomeKey)
      try await snapshot("held")

      let target = Target("com.anthropic.claudefordesktop", board)
      s.promptTarget = { target }
      let words = s.shelf!.text
      s.act(.recall)
      try await snapshot("pasting")
      try await waitFor { !s.pasting }
      #expect(target.got == [words, "file 1.png", "file 2.png"])
      try await snapshot("pasted")

      // Without permission the words still arrive, with a way to allow pictures.
      s.receipt = ""
      s.screenAllowed = { false }
      s.agentGesture(.start)
      try await waitFor { s.elapsed > 1.5 }
      #expect(circle(500) == nil)
      s.agentGesture(.finish)
      try await waitFor { s.phase == .idle }
      #expect(s.shelf?.missed == true && s.shelf?.shots.isEmpty == true)
      try await snapshot("shelf-no-permission")
      s.clearShelf()

      // A silent microphone: the pictures stay, and the shelf says why there are no words.
      s.screenAllowed = { true }
      let silence = root.appendingPathComponent("silence.wav")
      do {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1)!
        let quiet = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48000 * 4)!
        quiet.frameLength = quiet.frameCapacity
        try AVAudioFile(forWriting: silence, settings: format.settings).write(from: quiet)
      }
      let speech = s.recorder.fixtureInput, saved = s.library.entries.count
      s.recorder.fixtureInput = silence
      s.agentGesture(.start)
      try await waitFor { s.elapsed > 1.6 }
      #expect(circle(500) == 1)
      s.agentGesture(.finish)
      try await waitFor { s.phase == .idle }
      #expect(s.shelf?.text == "[image 1]" && s.shelf?.unheard != nil)
      #expect(s.recorder.peak < -90 && s.library.entries.count == saved)
      s.shelf?.unheard = "RØDE PodMic USB"
      delegate.presentHUD(true)
      try await snapshot("shelf-no-words")
      s.clearShelf()

      // Letting go before the microphone is on ends quietly.
      s.recorder.fixtureInput = speech
      s.recorder.beforeOpening = { Thread.sleep(forTimeInterval: 0.6) }
      s.agentGesture(.start)
      try await snapshot("agent-starting")
      s.agentGesture(.finish)
      #expect(s.phase == .idle && s.receipt == "Microphone was still starting" && !s.cancelling)
      // A microphone that never opens says so and frees the shortcut.
      s.receipt = ""
      s.recorder.openLimit = 0.3
      s.agentGesture(.start)
      try await waitFor(3) { s.phase == .idle }
      #expect(s.receipt.hasPrefix("Microphone not responding") && !s.agentTake)
      s.recorder.beforeOpening = {}
      s.recorder.openLimit = 4

      if environment["OPENCAPTURE_WIDGET_CAPTURES"] != nil {
        s.mic = true
        s.access = true
        s.keysReady = true
        for screen in [false, true] {
          s.screen = screen
          s.showSetup(.permissions)
          let host = NSHostingView(rootView: StudioView(s: s))
          let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 930, height: 650), styleMask: [.titled],
            backing: .buffered, defer: false)
          window.isReleasedWhenClosed = false
          window.contentView = host
          host.layoutSubtreeIfNeeded()
          try await snapshot("setup-permissions\(screen ? "-allowed" : "")", host)
          window.close()
        }
      }
    }
  }
}
