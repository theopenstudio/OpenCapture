import AppKit
import DictationCore
import ScreenCaptureKit

/// One circled picture, saved as a file so agents can open it.
struct Shot: Identifiable {
  let number: Int, url: URL, start: Double, end: Double
  /// The later times the same thing was circled.
  var again = [Mention]()
  private let ready: NSImage?
  var id: Int { number }
  init(number: Int, url: URL, start: Double, end: Double, thumbnail: NSImage? = nil) {
    (self.number, self.url, self.start, self.end, ready) = (number, url, start, end, thumbnail)
  }
  /// Without one it was given, it is read from the file when it is first shown.
  @MainActor var thumbnail: NSImage { ready ?? SnapPictures.now(url) ?? NSImage() }
  func renamed(_ number: Int, url: URL? = nil, thumbnail: NSImage? = nil) -> Shot {
    var shot = Shot(number: number, url: url ?? self.url, start: start, end: end, thumbnail: thumbnail ?? ready)
    shot.again = again
    return shot
  }
  var isVideo: Bool { url.pathExtension.lowercased() == Snap.Kind.video.rawValue }
  var label: String { (isVideo ? "Video " : "Picture ") + String(number) }
  /// Only what is in the take's own folder may be moved or deleted with it. A snap has its own place.
  func isIn(_ folder: URL?) -> Bool {
    guard let folder else { return false }
    return url.deletingLastPathComponent().resolvingSymlinksInPath().path
      == folder.resolvingSymlinksInPath().path
  }
}
/// The words and pictures waiting to be pasted. `PromptStore` keeps a copy on disk.
struct Shelf {
  var id = UUID(), made = Date()
  /// The dictation its words came from, which the history keeps as well.
  var take: UUID?
  /// The words with `[image 1]` markers, as pasted. People see and edit `words`.
  var text = "", shots = [Shot]()
  var words: String { PromptText.words(text, pictures: shots.map(\.number)) }
  var folder: URL?
  /// Its links were copied or pasted, so an agent may still need the files.
  var shared = false
  /// Circles were drawn without permission to take pictures.
  var missed = false
  /// A circle has no picture because macOS did not give one.
  var lost = false
  /// It has reached an app. One that never did is not dropped for a newer prompt.
  var pasted = false
  /// Nothing was heard. Holds the microphone's name, or "" when it is unknown.
  var unheard: String?
  /// It came from the Drive, not from the last recording.
  var kept = false
  /// Pinned ones are never cleared.
  var pinned = false
  var isEmpty: Bool {
    shots.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
  var files: [(number: Int, path: String)] { shots.map { ($0.number, $0.url.path) } }
}

/// Pictures live at a short path without spaces, which agents open reliably.
struct ShelfFolder {
  static let lifetime = 24.0 * 3600, record = "prompt.json"
  var root = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent(".openspeech/shelf", isDirectory: true)
  static func isOurs(_ url: URL) -> Bool {
    let name = url.lastPathComponent
    guard name.range(of: #"^\d{8}-\d{6}(-\d+)?$"#, options: .regularExpression) != nil,
      let kind = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
    else { return false }
    return kind.isDirectory == true && kind.isSymbolicLink != true
  }
  func make(now: Date = Date()) throws -> URL {
    try Files.dir(root)
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.dateFormat = "yyyyMMdd-HHmmss"
    let name = format.string(from: now)
    var url = root.appendingPathComponent(name, isDirectory: true)
    var copy = 2
    while Files.fm.fileExists(atPath: url.path) {
      url = root.appendingPathComponent("\(name)-\(copy)", isDirectory: true)
      copy += 1
    }
    try Files.dir(url)
    return url
  }
  func remove(_ folder: URL) {
    guard folder.deletingLastPathComponent().standardizedFileURL.path
      == root.standardizedFileURL.path, Self.isOurs(folder)
    else { return }
    try? Files.fm.removeItem(at: folder)
  }
  func all() -> [URL] {
    let folders = try? Files.fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
    return (folders ?? []).filter(Self.isOurs)
  }
  /// Pictures that belong to no kept prompt.
  func removeOld(now: Date = Date(), keeping: [URL] = []) {
    let kept = Set(keeping.map(\.lastPathComponent))
    for folder in all()
    where !kept.contains(folder.lastPathComponent)
      && !Files.fm.fileExists(atPath: folder.appendingPathComponent(Self.record).path)
    {
      let changed = try? folder.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate
      if let changed, now.timeIntervalSince(changed) > Self.lifetime { remove(folder) }
    }
  }
}

/// Takes a picture of the circled part of the screen, with the circle drawn on it.
enum ScreenPicture {
  struct Request {
    let area: CGRect, screen: CGRect, display: CGDirectDisplayID, scale: CGFloat
    let circle: [CGPoint], hidden: [CGWindowID]
  }
  static var allowed: Bool { CGPreflightScreenCaptureAccess() }
  /// The circled area with some surroundings, kept on the screen.
  static func area(_ circle: CGRect, in screen: CGRect) -> CGRect {
    var area = circle.insetBy(dx: -48, dy: -48)
    area = area.insetBy(dx: min(0, (area.width - 320) / 2), dy: min(0, (area.height - 200) / 2))
    area.size.width = min(area.width, screen.width)
    area.size.height = min(area.height, screen.height)
    area.origin.x = min(max(area.minX, screen.minX), screen.maxX - area.width)
    area.origin.y = min(max(area.minY, screen.minY), screen.maxY - area.height)
    return area.integral.intersection(screen)
  }
  static func take(_ request: Request) async throws -> CGImage {
    let content = try await SCShareableContent.excludingDesktopWindows(
      false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { $0.displayID == request.display }) else {
      throw Issue("That display is not available.")
    }
    let hidden = content.windows.filter { request.hidden.contains($0.windowID) }
    let options = SCStreamConfiguration()
    options.sourceRect = CGRect(
      x: request.area.minX - request.screen.minX, y: request.screen.maxY - request.area.maxY,
      width: request.area.width, height: request.area.height)
    options.width = Int(request.area.width * request.scale)
    options.height = Int(request.area.height * request.scale)
    options.showsCursor = false
    // Without the circle, so it can be compared with an earlier picture of the same place.
    return try await SCScreenshotManager.captureImage(
      contentFilter: SCContentFilter(display: display, excludingWindows: hidden),
      configuration: options)
  }
  static func mark(_ image: CGImage, circle: [CGPoint], area: CGRect) -> CGImage? {
    guard let first = circle.first,
      let canvas = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    let size = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    canvas.draw(image, in: size)
    let scale = CGFloat(image.width) / area.width
    func place(_ p: CGPoint) -> CGPoint {
      CGPoint(x: (p.x - area.minX) * scale, y: (p.y - area.minY) * scale)
    }
    canvas.move(to: place(first))
    circle.dropFirst().forEach { canvas.addLine(to: place($0)) }
    canvas.closePath()
    canvas.setLineWidth(3 * scale)
    canvas.setLineJoin(.round)
    canvas.setStrokeColor(CGColor(srgbRed: 0.10, green: 0.75, blue: 0.36, alpha: 1))
    canvas.strokePath()
    return canvas.makeImage()
  }
  static func save(_ image: CGImage, to url: URL) throws {
    guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw Issue("The picture could not be saved.") }
    try png.write(to: url, options: .atomic)
    try Files.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
}

/// Follows the pointer while highlighting. Clicks pass straight through.
@MainActor final class PointerTrail {
  /// Over the working space the pointer is choosing something, not circling it.
  var isOurs: (CGPoint) -> Bool = { _ in false }
  /// Returns the number to show, or nil when no picture could be taken.
  var onCircle: (LoopFinder.Loop, NSScreen) -> Int? = { _, _ in nil }
  /// In a video a closed circle has no number, because it belongs to no picture.
  var numbered = true
  enum Line { case gone, ready, drawn }
  /// The windows it draws in have just opened.
  var opened: () -> Void = {}
  private var finder = LoopFinder(), timer: Timer?, panels = [(NSScreen, NSPanel, CAShapeLayer)]()
  private static let green = NSColor(red: 0.20, green: 0.84, blue: 0.45, alpha: 1)
  var windows: [CGWindowID] { panels.map { CGWindowID($0.1.windowNumber) } }
  func show(_ line: Line) {
    guard line != .gone else { return stop() }
    if panels.isEmpty {
      open()
      opened()
    }
    guard (line == .drawn) != (timer != nil) else { return }
    finder = LoopFinder()
    guard line == .drawn else {
      timer?.invalidate()
      timer = nil
      return draw([])
    }
    let next = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.follow() }
    }
    RunLoop.main.add(next, forMode: .common)
    timer = next
  }
  private func open() {
    panels = NSScreen.screens.map { screen in
      let panel = NSPanel(
        contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: false)
      panel.isReleasedWhenClosed = false
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.hasShadow = false
      panel.ignoresMouseEvents = true
      panel.hidesOnDeactivate = false
      panel.level = TourLevel.line
      panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
      let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
      view.wantsLayer = true
      panel.contentView = view
      let line = Self.line(scale: screen.backingScaleFactor)
      view.layer?.addSublayer(line)
      panel.setFrame(screen.frame, display: false)
      panel.orderFrontRegardless()
      return (screen, panel, line)
    }
  }
  func stop() {
    timer?.invalidate()
    timer = nil
    panels.forEach { $0.1.close() }
    panels = []
  }
  private static func line(scale: CGFloat) -> CAShapeLayer {
    let line = CAShapeLayer()
    line.fillColor = nil
    line.strokeColor = green.cgColor
    line.lineWidth = 3
    line.lineCap = .round
    line.lineJoin = .round
    line.contentsScale = scale
    return line
  }
  private func follow() {
    // A drag selects or moves something. It is not a circle.
    guard NSEvent.pressedMouseButtons == 0, !isOurs(NSEvent.mouseLocation) else {
      finder = LoopFinder()
      draw([])
      return
    }
    let now = ProcessInfo.processInfo.systemUptime
    let loop = finder.add(NSEvent.mouseLocation, at: now)
    draw(finder.trail.filter { now - $0.time < 0.9 }.map(\.point))
    guard let loop else { return }
    let center = CGPoint(x: loop.bounds.midX, y: loop.bounds.midY)
    guard let (screen, panel, _) = panels.first(where: { $0.0.frame.contains(center) }) else { return }
    guard numbered else { return ring(loop, nil, panel, screen) }
    if let number = onCircle(loop, screen) { ring(loop, number, panel, screen) }
  }
  private static func path(_ points: [CGPoint], _ origin: CGPoint) -> CGPath {
    let path = CGMutablePath()
    for (i, p) in points.enumerated() {
      let q = CGPoint(x: p.x - origin.x, y: p.y - origin.y)
      if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
    }
    return path
  }
  private func draw(_ points: [CGPoint]) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (screen, _, line) in panels { line.path = Self.path(points, screen.frame.origin) }
    CATransaction.commit()
  }
  /// Where the number sits: on the line, at its upper right, and always on the screen.
  static func badge(_ loop: LoopFinder.Loop, in screen: CGRect) -> CGPoint {
    let box = loop.bounds
    let spot = loop.points.max {
      ($0.x - box.minX) / box.width + ($0.y - box.minY) / box.height
        < ($1.x - box.minX) / box.width + ($1.y - box.minY) / box.height
    } ?? CGPoint(x: box.maxX, y: box.maxY)
    let edge = badgeSize / 2 + 2
    return CGPoint(
      x: min(max(spot.x, screen.minX + edge), screen.maxX - edge),
      y: min(max(spot.y, screen.minY + edge), screen.maxY - edge))
  }
  static let badgeSize: CGFloat = 26
  /// The closed line, with its number if it has one.
  static func ring(_ loop: LoopFinder.Loop, _ number: Int?, in screen: CGRect, scale: CGFloat) -> CALayer {
    let holder = CALayer(), ring = line(scale: scale)
    let path = path(loop.points, screen.origin).mutableCopy()!
    path.closeSubpath()
    ring.path = path
    holder.addSublayer(ring)
    guard let number else { return holder }
    let font = NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .bold)
    let label = NSAttributedString(
      string: "\(number)", attributes: [.font: font, .foregroundColor: NSColor.black])
    let size = label.size(), width = max(badgeSize, ceil(size.width) + 14)
    let center = badge(loop, in: screen), badge = CALayer(), text = CATextLayer()
    badge.backgroundColor = green.cgColor
    badge.cornerRadius = badgeSize / 2
    badge.frame = CGRect(
      x: center.x - screen.minX - width / 2, y: center.y - screen.minY - badgeSize / 2, width: width,
      height: badgeSize)
    text.string = label
    text.alignmentMode = .center
    text.contentsScale = scale
    text.frame = CGRect(x: 0, y: (badgeSize - ceil(size.height)) / 2, width: width, height: ceil(size.height))
    badge.addSublayer(text)
    holder.addSublayer(badge)
    return holder
  }
  private func ring(_ loop: LoopFinder.Loop, _ number: Int?, _ panel: NSPanel, _ screen: NSScreen) {
    let holder = Self.ring(loop, number, in: screen.frame, scale: screen.backingScaleFactor)
    panel.contentView?.layer?.addSublayer(holder)
    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 1
    fade.toValue = 0
    fade.beginTime = CACurrentMediaTime() + 1.2
    fade.duration = 0.5
    fade.fillMode = .forwards
    fade.isRemovedOnCompletion = false
    holder.add(fade, forKey: nil)
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { holder.removeFromSuperlayer() }
  }
}

/// Where a prompt is pasted. The window must stay in front for every step.
@MainActor protocol PromptTarget {
  var bundle: String? { get }
  func isCurrent() -> Bool
  func paste()
}
@MainActor enum PromptPaste {
  /// Waits measured by hand: the app has to read one paste before the next replaces it.
  static func pause(after step: PasteStyle.Step, _ style: PasteStyle) -> Double {
    switch step {
    case .picture: return 1.0
    case .path: return 0.45
    case .text: return style == .paths ? 0.3 : 0.5
    }
  }
  /// False when the window or clipboard changed on the way. Nothing is sent after that.
  static func run(
    _ steps: [PasteStyle.Step], style: PasteStyle, files: [Int: URL], target: PromptTarget,
    board: NSPasteboard = .general, before: ClipboardSnapshot? = nil, batchAttachments: Bool = false,
    wait: (Double) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1e9)) }
  ) async -> Bool {
    let before = before ?? ClipboardLoan.before(board)
    var owned: Int?
    func restore() {
      if let owned, board.changeCount == owned { before?.restore(to: board) }
    }
    // T3 Code reads the entire clipboard file list in its paste handler.
    let canBatch = batchAttachments && style == .pictures && target.bundle == "com.t3tools.t3code"
    var remaining = steps[...]
    while let step = remaining.popFirst() {
      if let owned, board.changeCount != owned { return false }
      guard target.isCurrent() else {
        restore()
        return false
      }
      let item = NSPasteboardItem()
      var items = [item]
      switch step {
      case .text(let words): item.setString(words, forType: .string)
      case .path(let number): item.setString(files[number]?.path ?? "", forType: .string)
      case .picture(let number):
        if canBatch, let first = files[number], first.isFileURL {
          let following = remaining.prefix { step in
            guard case .picture(let number) = step else { return false }
            return files[number]?.isFileURL == true
          }
          if !following.isEmpty {
            item.setString(first.absoluteString, forType: .fileURL)
            for case .picture(let number) in following {
              let attachment = NSPasteboardItem()
              attachment.setString(files[number]?.absoluteString ?? "", forType: .fileURL)
              items.append(attachment)
            }
            remaining = remaining.dropFirst(following.count)
            break
          }
        }
        let file = files[number]
        let png = file.flatMap { PasteStyle.isPicture($0.path) ? try? Data(contentsOf: $0) : nil }
        // An app we do not know gets no file link: a text box would type its path.
        if style != .linkedPictures || png == nil {
          item.setString(file?.absoluteString ?? "", forType: .fileURL)
        }
        if let png { item.setData(png, forType: .png) }
      }
      for item in items { ClipboardLoan.mark(item) }
      board.clearContents()
      let wrote = board.writeObjects(items)
      owned = board.changeCount
      guard wrote else {
        restore()
        return false
      }
      target.paste()
      await wait(pause(after: step, style))
    }
    restore()
    return true
  }
}

extension Studio {
  var agentShortcut: BindingKey? { agentShortcut(beside: keys.bindings) }
  /// Also answers for shortcuts that are about to be saved.
  func agentShortcut(beside bindings: [Action: BindingKey]) -> BindingKey? {
    let prefs = library.preferences
    if prefs.agentOff == true { return nil }
    if let own = prefs.agentBinding, AgentShortcut.isFree(own, bindings) { return own }
    return AgentShortcut.standard(beside: bindings)
  }
  /// What an app gets, with the person's choice from Settings.
  func pasteStyle(_ bundle: String?) -> PasteStyle {
    PasteStyle.of(bundle, linksOnly: library.preferences.pictureArrival == .links)
  }
  var pasteLabel: String { keys.bindings[.recall]?.label ?? "⌃⌘V" }
  /// Snap stays clear of the agent keys, so the two always change together.
  func updateAgentKey() {
    keys.agentKey = agentShortcut
    keys.highlightKey = highlightShortcut
    let presses = pressShortcuts
    keys.snapKey = presses[.snap]
    keys.recordKey = presses[.record]
    keys.recordFaceKey = presses[.recordFace]
    keys.sendKey = sendShortcut
    keys.sendButton = library.preferences.sendButton
    keys.previewKey = presses[.preview]
    keys.jobKey = jobShortcut
    objectWillChange.send()
  }
  func setAgentMode(_ on: Bool) {
    stopLearning()
    library.preferences.agentOff = on ? nil : true
    updateAgentKey()
    save()
  }
  func learnAgent() {
    guard keysReady, phase == .idle else {
      message = "Enable Accessibility and keyboard access before recording a shortcut."
      return
    }
    stopLearning()
    learningAgent = true
    keys.learn = { [weak self] chord in
      guard let self else { return }
      self.learningAgent = false
      guard chord != .escape else { return }
      guard AgentShortcut.isFree(chord, self.keys.bindings) else {
        self.message =
          chord.mods == 0
          ? "Include a modifier so ordinary typing stays available."
          : "\(chord.label) overlaps another shortcut. Choose different keys."
        return
      }
      if let clash = self.pressClash(chord, self.keys.bindings, agent: chord) {
        self.message = clash
        return
      }
      let pressed = self.pressShortcuts, sending = self.sendShortcut
      self.library.preferences.agentBinding = chord
      self.library.preferences.agentOff = nil
      self.updateAgentKey()
      if let lost = self.lostKeys(since: pressed) ?? self.lostSendKeys(since: sending) {
        self.message = lost
      }
      self.save()
    }
  }
  func agentGesture(_ effect: HoldEffect) {
    if cancelling {
      if effect == .start || effect == .lock {
        draftAndBegin(locked: effect == .lock, agent: true)
      }
      return
    }
    let active = highlight.byAgent && (phase == .recording || phase == .paused)
    switch effect {
    case .start, .lock:
      if canBegin {
        recordingLocked = effect == .lock
        begin(agent: true)
      } else if active, effect == .lock {
        recordingLocked = true
        onHUD(true)
      }
    case .finish:
      forgetWaiting(.magic)
      if active { finish() }
    case .cancel:
      forgetWaiting(.magic)
      if active { cancel() }
    case .arm, .disarm: break
    }
  }
  /// The agent keys turned out to be the start of another app's shortcut.
  func abandonAgentTake() {
    guard highlight.byAgent, phase == .recording, !recordingLocked, !cancelling else { return }
    discardSilently()
  }
  func followPointer() {
    followHighlight()
    guard tracksPointer else { return }
    trail.numbered = phase != .idle
    trail.show(pointerLine)
    highlight.hint.follow(hintedKey, mark: pointerMark)
  }
  /// Returns the number to show on the ring, or nil when macOS does not allow pictures yet. A circle
  /// around the same thing as an earlier one shows that one's number. Whether the screen there is
  /// still the same is only known once the picture is in, and then it may get a number of its own.
  func circled(_ loop: LoopFinder.Loop, screen: CGRect, display: CGDirectDisplayID, scale: CGFloat)
    -> Int?
  {
    guard highlights, !takesNote, phase == .recording else { return nil }
    // From here on it is a prompt, with everything that was said before.
    defer { followHighlight() }
    guard screenAllowed() else {
      missedCircles = true
      return nil
    }
    let number = lastNumber + 1
    lastNumber = number
    let end = recorder.elapsed, start = max(0, end - (loop.end - loop.start))
    let request = ScreenPicture.Request(
      area: ScreenPicture.area(loop.bounds, in: screen), screen: screen, display: display,
      scale: scale, circle: loop.points, hidden: trail.windows + ownWindows())
    let take = takePicture, limit = screenLimit, session = sessionID, spots = circleSpots
    // Known from the start, so one that is slow never lands in the next take's folder.
    if takeFolder == nil { takeFolder = try? shelfFolder.make() }
    let folder = takeFolder
    let earlier = spots.expect(number, display: display, circle: loop.bounds, without: dropped)
    // One that may be an earlier one again gets no tile until that is known.
    if earlier == nil { show(circle: number, start: start) }
    let before = spots.last
    let picture = Task { () -> Shot? in
      do {
        let image = try await screenAnswer(within: limit) { try await take(request) }
        // One after the other, so each is compared with all that came before it.
        _ = await before?.value
        try Task.checkCancellation()
        guard let folder else { throw Issue("The picture has no place to go.") }
        let marked = ScreenPicture.mark(image, circle: request.circle, area: request.area) ?? image
        let thumbnail = NSImage(cgImage: marked, size: request.area.size)
        let look = ScreenLook(image, area: request.area)
        let removed = session == self.sessionID ? self.dropped : []
        if earlier != nil,
          let same = spots.match(number, circle: loop.bounds, look: look, without: removed)
        {
          // The first picture stays, unless this circle reaches further than it shows.
          if !same.area.contains(loop.bounds), SameSpot.shows(look.area, same.circle), let url = same.url {
            try ScreenPicture.save(marked, to: url)
            spots.replace(same.number, circle: loop.bounds, look: look, thumbnail: thumbnail)
          }
          spots.again(same.number, Mention(start, end), from: number)
          if session == self.sessionID {
            // Nothing came after it, so the next one takes its number.
            if self.lastNumber == number {
              self.lastNumber -= 1
            } else {
              spots.gone.insert(number)
            }
            self.keepRecord()
            self.onHUD(true)
          } else {
            spots.gone.insert(number)
          }
          return nil
        }
        let url = folder.appendingPathComponent("\(number).png")
        try ScreenPicture.save(marked, to: url)
        spots.keep(number, look: look, url: url)
        if earlier != nil, session == self.sessionID { self.show(circle: number, start: start) }
        let shot = Shot(number: number, url: url, start: start, end: end, thumbnail: thumbnail)
        self.arrived(shot, in: session)
        return shot
      } catch {
        _ = await before?.value
        spots.forget(number)
        self.missing(number, in: session)
        if !Task.isCancelled {
          self.lostCircles = true
          self.log(.pictureFailed, errorCode: (error as NSError).code)
        }
        return nil
      }
    }
    spots.last = picture
    pictures.append(picture)
    return earlier ?? number
  }
  /// The tile of a circle, in its place among the others.
  private func show(circle number: Int, start: Double) {
    circles += 1
    let at = captured.firstIndex { $0.number > number } ?? captured.count
    captured.insert(Captured(number: number, kind: .circle, start: start), at: at)
    onHUD(true)
  }
  func collectPictures() async -> [Shot] {
    let spots = circleSpots
    var shots = [Shot]()
    for picture in pictures { if let shot = await picture.value { shots.append(shot) } }
    // What was removed in the working space does not come back in the prompt.
    return spots.finished(
      shots.filter { !dropped.contains($0.number) && Files.fm.fileExists(atPath: $0.url.path) })
  }
  func endAgentTake(keepingPictures: Bool) {
    let running = pictures, folder = takeFolder
    pictures = []
    takeFolder = nil
    agentTake = false
    circles = 0
    lastNumber = 0
    // A new one, so what is still on its way keeps the old one.
    circleSpots = CircleSpots()
    missedCircles = false
    lostCircles = false
    endSession()
    guard !keepingPictures, !running.isEmpty else { return }
    running.forEach { $0.cancel() }
    Task {
      for picture in running {
        if let shot = await picture.value, shot.isIn(folder) { try? Files.fm.removeItem(at: shot.url) }
      }
      if let folder { shelfFolder.remove(folder) }
    }
  }
  /// Every take is a new prompt. One that was never pasted can still be brought back.
  func putOnShelf(
    _ text: String, words: [SpokenWord], shots: [Shot], unheard: String? = nil, take: UUID? = nil
  ) {
    // A merged circle left a gap in the numbers. The files of the take close it too.
    let shots = shots.sorted { $0.number < $1.number }.map { shot in
      let name = "\(shot.number).png"
      guard shot.url.lastPathComponent != name, !shot.isVideo, shot.isIn(takeFolder), let folder = takeFolder
      else { return shot }
      let url = folder.appendingPathComponent(name)
      return (try? Files.fm.moveItem(at: shot.url, to: url)) == nil ? shot : shot.renamed(shot.number, url: url)
    }
    let circles = shots.flatMap { shot in
      ([Mention(shot.start, shot.end)] + shot.again).map { (number: shot.number, start: $0.start, end: $0.end) }
    }.sorted { ($0.start, $0.number) < ($1.start, $1.number) }
    let marked = PromptText.place(text, words: words, circles: circles)
    if let shelf, !shelf.isEmpty { pastedShelf = shelf }
    shelf = Shelf(
      take: take, text: marked, shots: shots, folder: takeFolder, missed: missedCircles,
      lost: lostCircles, unheard: unheard)
    shelfOpen = true
  }
  func removeShot(_ number: Int) {
    guard var next = shelf, let shot = next.shots.first(where: { $0.number == number }) else { return }
    if !next.shared, shot.isIn(next.folder) { try? Files.fm.removeItem(at: shot.url) }
    next.shots.removeAll { $0.number == number }
    next.text = PromptText.remove(number, from: next.text)
    shelf = next
    if next.isEmpty { clearShelf() } else { onHUD(true) }
  }
  func clearShelf() {
    // One that was pinned in the Drive is wanted, so it stays.
    if let shelf, !shelf.shared, !prompts.isPinned(shelf.id) {
      if let folder = shelf.folder { shelfFolder.remove(folder) }
      prompts.delete(shelf.id)
      names.forget([shelf.id.uuidString])
    }
    shelf = nil
    shelfOpen = false
    onHUD(true)
    onMenu()
  }
  func foldShelf() {
    guard shelfOpen else { return }
    if shelf?.isEmpty == true { return clearShelf() }
    shelfOpen = false
    onHUD(true)
  }
  func openShelf() {
    guard shelf != nil else { return }
    shelfOpen = true
    onHUD(true)
  }
  @discardableResult func copyShelf() -> Bool {
    guard let shelf, clipboard.put(PromptText.withLinks(shelf.text, files: shelf.files)) else {
      return false
    }
    self.shelf?.shared = true
    return true
  }
  /// The last prompt, or one from the Drive.
  func bringBack(_ wanted: Shelf? = nil) {
    guard phase == .idle, !pasting, let last = wanted ?? pastedShelf else { return }
    if last.id == shelf?.id { return openShelf() }
    if last.id == pastedShelf?.id { pastedShelf = nil }
    // Something new may be waiting already. Keep both.
    if let current = shelf, !current.isEmpty { pastedShelf = current }
    shelf = last
    shelf?.pasted = false
    clearResult()
    receipt = ""
    openShelf()
    onMenu()
  }
  /// `orOpen` shows the prompt when there is nowhere to paste it, instead of a hint.
  func pasteShelf(orOpen: Bool = false, history: Shelf? = nil) {
    if tourShowing { return tourPaste() }
    guard phase == .idle, !pasting, let waiting = history ?? shelf else { return }
    guard !waiting.isEmpty else {
      if history == nil { clearShelf() }
      return
    }
    pasting = true
    receipt = ""
    clearResult()
    onHUD(true)  // Hands the keyboard back when the words were being edited.
    Task {
      // Pictures from the working space go first. Two pastes at once would mix.
      while sessionPasting || delivering { try? await Task.sleep(nanoseconds: 30_000_000) }
      await keysReleased()
      guard let target = await waitForTarget() else {
        pasteEnded()
        guard phase == .idle else { return }
        if history != nil { return toast("Click a text box and try again", "cursorarrow.click") }
        if orOpen { return openShelf() }
        shelfOpen = false
        toast("Click a text box, then \(pasteLabel)", "cursorarrow.click")
        return
      }
      let style = pasteStyle(target.bundle)
      // Undo takes back words from a text box. It cannot take back this, so it must not offer
      // to remove the dictation before it.
      forgetUndo()
      // Release-to-paste opens the prompt if focus is missing. The snap prompt uses that
      // same route with a single attachment, which still uses the usual clipboard formats.
      let done = await PromptPaste.run(
        style.steps(waiting.text, files: waiting.files), style: style,
        files: Dictionary(uniqueKeysWithValues: waiting.shots.map { ($0.number, $0.url) }),
        target: target, board: promptBoard, batchAttachments: orOpen && history == nil)
      log(.promptPasted, outcome: done ? "\(style)" : "stopped")
      // Replaying history must never displace an unfinished prompt or its predecessor.
      if history != nil {
        if pastedShelf?.id == waiting.id { pastedShelf?.shared = true }
        toast(done ? Self.promptPasted : "Paste stopped", done ? "checkmark" : "tray")
        pasteEnded()
        return
      }
      pasting = false
      shelfOpen = false
      if done {
        // One that was already waiting goes on waiting.
        let older = pastedShelf.flatMap { $0.pasted ? nil : $0 }
        pastedShelf = waiting
        pastedShelf?.shared = true
        pastedShelf?.pasted = true
        shelf = older
        receipt = Self.promptPasted
        receiptIcon = "checkmark"
        shownPrompt = waiting
        startCountdown(5)
      } else {
        shelf?.shared = true
        toast("Paste stopped · still held", "tray")
      }
      pasteEnded()
    }
  }
  static let promptPasted = "Prompt pasted"
}
