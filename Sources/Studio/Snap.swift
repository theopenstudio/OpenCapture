import AVFoundation
import AppKit
import DictationCore
import ImageIO
import UniformTypeIdentifiers

/// One picture or video of the screen. The file is the record; nothing else has to exist.
struct Snap: Identifiable, Equatable {
  enum Kind: String { case picture = "png", video = "mp4" }
  let url: URL, kind: Kind, made: Date
  var pinned = false
  /// The whole path, because two folders can hold the same name.
  var id: String { url.path }
  var name: String { url.lastPathComponent }
}

/// Where the person wants new snaps, and where they wanted them before.
struct SnapFolders: Codable, Equatable {
  /// Nil is the standard folder.
  var pictures: String?
  /// Nil is wherever pictures go.
  var videos: String?
  /// Folders chosen before. Their snaps stay listed.
  var earlier: [String]?
}

/// Keeps snaps as ordinary files. In the standard folder every picture and video is a snap. A folder
/// the person chose may hold anything, so there only files that carry this app's mark are.
@MainActor final class SnapStore: ObservableObject {
  /// Newest first.
  @Published private(set) var snaps = [Snap]()
  /// What Trash took and can still give back, oldest first. Quick clicks on the shelf make a run.
  @Published private(set) var tossedRun = [Tossed]()
  var tossed: Tossed? { tossedRun.last }
  /// `trash` is nil while the file is still on its way.
  struct Tossed { let snap: Snap; var trash: URL? }
  /// Gone from the list, with the file still to be moved.
  private var leaving = [String: Move]()
  /// One file at a time and in order, off the main thread.
  private let mover = DispatchQueue(label: "app.openspeech.trash", qos: .userInitiated)
  private let archiveWriter = DispatchQueue(label: "app.openspeech.archive", qos: .utility)
  /// Removals on the shelf this close together are undone together.
  static let runGap = 8.0
  var now: () -> Double = { ProcessInfo.processInfo.systemUptime }
  private var tossedAt = -Double.infinity, archivedAt = -Double.infinity
  /// The shelf's Undo is for the Trash, not for the archive.
  private(set) var trashedLast = false
  var pinned: [Snap] { snaps.filter(\.pinned) }
  /// Taken off the shelf. The files are where they were.
  @Published private(set) var archived = Set<String>()
  /// What the last Archive or Clear took off the shelf, for Undo.
  @Published private(set) var lastArchived = Set<String>()
  /// What the shelf holds.
  var shelved: [Snap] { snaps.filter { !isArchived($0.url) } }
  func isArchived(_ url: URL) -> Bool { !archived.isEmpty && archived.contains(pinKey(url)) }
  /// Takes them off the shelf only, and says how many. A `run` joins the one just before it, for
  /// one Undo, and is written behind the window.
  @discardableResult func archive(_ list: [Snap], run: Bool = false) -> Int {
    let new = Set(list.map { pinKey($0.url) }).subtracting(archived)
    guard !new.isEmpty else { return 0 }
    let joins = run && now() - archivedAt <= Self.runGap
    lastArchived = joins ? lastArchived.union(new) : new
    archivedAt = run ? now() : -.infinity
    trashedLast = false
    archived.formUnion(new)
    saveArchive(later: run)
    return new.count
  }
  func undoArchive() {
    guard !lastArchived.isEmpty else { return }
    archived.subtract(lastArchived)
    lastArchived = []
    archivedAt = -.infinity
    saveArchive()
  }
  /// Writes are made in the order they were asked for. Without `later` it is on disk on return.
  private func saveArchive(later: Bool = false) {
    guard let data = try? JSONEncoder().encode(archived) else { return }
    try? Files.dir(archiveFile.deletingLastPathComponent())
    let write: @Sendable () -> Void = { [archiveFile] in
      try? data.write(to: archiveFile, options: .atomic)
    }
    if later { archiveWriter.async(execute: write) } else { archiveWriter.sync(execute: write) }
  }
  /// A file that is gone needs no mark. A folder that is not there, such as an unplugged drive,
  /// says nothing about its files.
  private func forgetGone() {
    let gone = archived.filter { key in
      let url = key.hasPrefix("/") ? URL(fileURLWithPath: key) : root.appendingPathComponent(key)
      return !Files.fm.fileExists(atPath: url.path)
        && Self.isFolder(url.deletingLastPathComponent())
    }
    guard !gone.isEmpty else { return }
    archived.subtract(gone)
    lastArchived.subtract(gone)
    saveArchive()
  }
  /// The standard folder.
  let root: URL
  private(set) var folders = SnapFolders()
  /// Runs while a file is being moved. A test takes a picture here, so the two always overlap.
  var whileMoving: () -> Void = {}
  /// Runs while the folders are being read off the main thread. A test changes them here.
  var whileReading: () -> Void = {}
  /// Counts the reads that were started, so a slow one cannot undo a newer one.
  private var reads = 0
  /// The chosen folder the last new snap could not go into.
  private(set) var missed: URL?
  private let pinsFile: URL, foldersFile: URL, archiveFile: URL
  private var pins = Set<String>()
  private let thumbnails = NSCache<NSString, NSImage>()
  /// Moves a file to the Trash and says where it went.
  var trash: (URL) throws -> URL = SnapStore.moveToTrash
  nonisolated static let moveToTrash: @Sendable (URL) throws -> URL = { url in
    var place: NSURL?
    try FileManager.default.trashItem(at: url, resultingItemURL: &place)
    guard let place else { throw Issue("The Trash did not say where the file went.") }
    return place as URL
  }
  static var standardRoot: URL {
    Files.fm.homeDirectoryForCurrentUser.appendingPathComponent("Recordings/Snaps", isDirectory: true)
  }
  init(root: URL, pins: URL) {
    self.root = root
    pinsFile = pins
    foldersFile = pins.deletingLastPathComponent().appendingPathComponent("SnapFolders.json")
    archiveFile = pins.deletingLastPathComponent().appendingPathComponent("SnapArchive.json")
    if let data = try? Data(contentsOf: archiveFile),
      let keys = try? JSONDecoder().decode(Set<String>.self, from: data)
    { archived = keys }
    if let data = try? Data(contentsOf: foldersFile),
      let chosen = try? JSONDecoder().decode(SnapFolders.self, from: data)
    { folders = chosen }
    if let data = try? Data(contentsOf: pins),
      let names = try? JSONDecoder().decode(Set<String>.self, from: data)
    { self.pins = names }
    reload()
  }
  /// Where new snaps of a kind are meant to go.
  func folder(_ kind: Snap.Kind) -> URL {
    guard let path = (kind == .video ? folders.videos : nil) ?? folders.pictures else { return root }
    let chosen = URL(fileURLWithPath: path, isDirectory: true)
    return Self.same(chosen, root) ? root : chosen
  }
  /// Nil goes back: pictures to the standard folder, videos to wherever pictures go.
  /// No file is moved, copied or deleted.
  func choose(_ url: URL?, for kind: Snap.Kind) throws {
    var next = folders
    let before = [next.pictures, next.videos].compactMap { $0 }
    if kind == .video {
      next.videos = url?.path
    } else {
      next.pictures = url.flatMap { Self.same($0, root) ? nil : $0.path }
    }
    if next.videos == next.pictures { next.videos = nil }
    var earlier = next.earlier ?? []
    for path in before where !earlier.contains(path) { earlier.append(path) }
    next.earlier = earlier.isEmpty ? nil : earlier
    try Files.dir(foldersFile.deletingLastPathComponent())
    try JSONEncoder().encode(next).write(to: foldersFile, options: .atomic)
    folders = next
    reload()
  }
  /// The folders are the truth: files added, renamed or deleted in Finder show up here.
  func reload() {
    reads += 1
    publish(Self.scan(root: root, folders: folders, pins: pins))
  }
  /// The same, off the main thread, for a view that is already showing what was known.
  func refresh() async {
    reads += 1
    let mine = reads
    let reading = Task.detached(priority: .userInitiated) { [root, folders, pins] in
      Self.scan(root: root, folders: folders, pins: pins)
    }
    whileReading()
    let found = await reading.value
    // Something was pinned, tossed or added since: what is listed now is newer.
    if mine == reads { publish(found) }
  }
  private func publish(_ found: [Snap]) {
    forgetGone()
    // One that is on its way to the Trash is still in its folder.
    let found = leaving.isEmpty ? found : found.filter { leaving[$0.id] == nil }
    if found != snaps { snaps = found }
  }
  private nonisolated static func scan(root: URL, folders: SnapFolders, pins: Set<String>) -> [Snap] {
    let keys: Set<URLResourceKey> = [.creationDateKey, .isRegularFileKey]
    var seen = Set<String>()
    let chosen = [folders.pictures, folders.videos].compactMap { $0 } + (folders.earlier ?? [])
    return ([root] + chosen.map { URL(fileURLWithPath: $0, isDirectory: true) })
      .filter { seen.insert($0.resolvingSymlinksInPath().path).inserted }
      .flatMap { folder -> [Snap] in
        let files = (try? FileManager.default.contentsOfDirectory(
          at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return files.compactMap { file -> Snap? in
          let url = folder.appendingPathComponent(file.lastPathComponent, isDirectory: false)
          guard let kind = Snap.Kind(rawValue: url.pathExtension.lowercased()),
            folder == root || isMarked(url),
            let facts = try? url.resourceValues(forKeys: keys), facts.isRegularFile == true
          else { return nil }
          return Snap(
            url: url, kind: kind, made: facts.creationDate ?? .distantPast,
            pinned: pins.contains(pinKey(url, in: root)))
        }
      }.sorted { ($0.made, $0.name, $0.id) > ($1.made, $1.name, $1.id) }
  }
  /// Snaps in the standard folder are pinned by name, as they always were.
  private nonisolated static func pinKey(_ url: URL, in root: URL) -> String {
    url.deletingLastPathComponent().path == root.path ? url.lastPathComponent : url.path
  }
  private func pinKey(_ url: URL) -> String { Self.pinKey(url, in: root) }
  /// A free name without spaces, which agents and terminals open reliably. Only the standard
  /// folder is ever made: making a missing one could write where an unplugged drive used to be.
  func newFile(_ kind: Snap.Kind, in folder: URL? = nil, now: Date = Date()) throws -> URL {
    let folder = folder ?? root
    if folder == root {
      try Files.fm.createDirectory(at: root, withIntermediateDirectories: true)
    } else if !Self.isFolder(folder) {
      throw Issue("That folder is not there.")
    }
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.dateFormat = "yyyyMMdd-HHmmss"
    return Self.free("snap-" + format.string(from: now), kind.rawValue, in: folder)
  }
  /// The name `newFile` gives. A file renamed since is the person's, and is not cleared.
  nonisolated static func isNamedByUs(_ name: String) -> Bool {
    name.range(of: #"^snap-\d{8}-\d{6}(-\d+)?\.(png|mp4)$"#, options: .regularExpression) != nil
  }
  nonisolated static let heldNote = "app.openspeech.held-from"
  /// For a video saved from Drafts, which was recorded days ago and is only now a snap.
  nonisolated static func holdAgain(_ url: URL, from date: Date = Date()) {
    let value = Array(String(date.timeIntervalSince1970).utf8)
    setxattr(url.path, heldNote, value, value.count, 0, 0)
  }
  nonisolated static func heldFrom(_ url: URL) -> Date? {
    CaptureNames.note(heldNote, url).flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
  }
  private static func free(_ name: String, _ type: String, in folder: URL) -> URL {
    var url = folder.appendingPathComponent(name + "." + type), copy = 2
    while Files.fm.fileExists(atPath: url.path) {
      url = folder.appendingPathComponent("\(name)-\(copy).\(type)")
      copy += 1
    }
    return url
  }
  func add(_ image: CGImage) throws -> Snap {
    missed = nil
    let chosen = folder(.picture)
    if chosen != root {
      do {
        let url = try newFile(.picture, in: chosen)
        do {
          try ScreenPicture.save(image, to: url)
          try Self.mark(url)
        } catch {
          // The name was free, so anything there now is this half made picture.
          try? Files.fm.removeItem(at: url)
          throw error
        }
        return try added(url)
      } catch { missed = chosen }
    }
    let url = try newFile(.picture)
    try ScreenPicture.save(image, to: url)
    return try added(url)
  }
  /// Moves a finished file from the standard folder to the chosen one, and says where it is now.
  /// Videos are recorded in the standard folder first, so a drive that goes away cannot take one.
  func place(_ file: URL, _ kind: Snap.Kind) async -> URL {
    missed = nil
    let chosen = folder(kind)
    guard chosen != root else { return file }
    let target = Self.free(file.deletingPathExtension().lastPathComponent, file.pathExtension, in: chosen)
    do {
      // Off the main thread: another drive means copying the whole file.
      let moving = Task.detached { try Self.move(file, to: target) }
      whileMoving()
      try await moving.value
      // A picture taken while the file was moving may have said otherwise.
      missed = nil
      return target
    } catch {
      missed = chosen
      return file
    }
  }
  /// The original goes only once the copy is whole, marked and on the disk.
  private nonisolated static func move(_ file: URL, to target: URL) throws {
    guard isFolder(target.deletingLastPathComponent()) else { throw Issue("That folder is not there.") }
    let part = target.deletingLastPathComponent()
      .appendingPathComponent("." + target.lastPathComponent + ".openspeech-part")
    let fm = FileManager.default
    do {
      try fm.copyItem(at: file, to: part)
      try mark(part)
      let handle = try FileHandle(forUpdating: part)
      defer { try? handle.close() }
      try handle.synchronize()
      try fm.moveItem(at: part, to: target)
    } catch {
      try? fm.removeItem(at: part)
      throw error
    }
    try? fm.removeItem(at: file)
  }
  nonisolated static let markName = "app.openspeech.snap"
  /// A note on the file itself, so it survives a rename. A disk that cannot keep it is not used.
  nonisolated static func mark(_ url: URL) throws {
    guard setxattr(url.path, markName, "1", 1, 0, 0) == 0, isMarked(url) else {
      throw Issue("That folder cannot keep track of snaps.")
    }
  }
  nonisolated static func isMarked(_ url: URL) -> Bool {
    getxattr(url.path, markName, nil, 0, 0, XATTR_NOFOLLOW) > 0
  }
  nonisolated static func isFolder(_ url: URL) -> Bool {
    var folder: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &folder) && folder.boolValue
  }
  private static func same(_ a: URL, _ b: URL) -> Bool {
    a.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path
  }
  /// Lists a file that was just written.
  func added(_ url: URL) throws -> Snap {
    reload()
    guard let snap = snaps.first(where: { $0.id == url.path }) else {
      throw Issue("The snap could not be saved.")
    }
    return snap
  }
  func pin(_ snap: Snap, _ on: Bool) {
    if on { pins.insert(pinKey(snap.url)) } else { pins.remove(pinKey(snap.url)) }
    savePins()
    reload()
  }
  private func savePins() {
    guard let data = try? JSONEncoder().encode(pins) else { return }
    try? Files.dir(pinsFile.deletingLastPathComponent())
    try? data.write(to: pinsFile, options: .atomic)
  }
  /// To the Trash, never deleted outright.
  func toss(_ snap: Snap) throws {
    guard leaving[snap.id] == nil else { return }
    let place = try trash(snap.url)
    thumbnails.removeObject(forKey: snap.id as NSString)
    tossedRun = [Tossed(snap: snap, trash: place)]
    (tossedAt, trashedLast) = (-.infinity, false)
    reload()
  }
  private final class Move: @unchecked Sendable {
    let snap: Snap, failed: @MainActor (Error) -> Void
    var result: Result<URL, Error>?
    init(_ snap: Snap, _ failed: @escaping @MainActor (Error) -> Void) {
      (self.snap, self.failed) = (snap, failed)
    }
  }
  /// The same for quick clicks: off the list at once, and to the Trash behind the window. False
  /// when it is not there to be taken. When the move fails it comes back and `failed` is told.
  @discardableResult func tossLater(
    _ snap: Snap, failed: @escaping @MainActor (Error) -> Void = { _ in }
  ) -> Bool {
    guard leaving[snap.id] == nil, snaps.contains(where: { $0.id == snap.id }) else { return false }
    let job = Move(snap, failed)
    leaving[snap.id] = job
    if now() - tossedAt > Self.runGap { tossedRun = [] }
    (tossedAt, trashedLast) = (now(), true)
    tossedRun.append(Tossed(snap: snap))
    // A read that is under way still has it.
    reads += 1
    thumbnails.removeObject(forKey: snap.id as NSString)
    snaps.removeAll { $0.id == snap.id }
    nonisolated(unsafe) let move = trash
    mover.async {
      job.result = Result { try move(snap.url) }
      DispatchQueue.main.async { MainActor.assumeIsolated { self.settle(job) } }
    }
    return true
  }
  private func settle(_ job: Move) {
    guard leaving[job.snap.id] === job, let result = job.result else { return }
    leaving[job.snap.id] = nil
    reads += 1
    switch result {
    case .success(let place):
      if let index = tossedRun.lastIndex(where: { $0.snap.id == job.snap.id && $0.trash == nil }) {
        tossedRun[index].trash = place
      }
    case .failure(let error):
      tossedRun.removeAll { $0.snap.id == job.snap.id && $0.trash == nil }
      reload()
      job.failed(error)
    }
  }
  /// Waits here for what is still on its way.
  private func finishMoves() {
    guard !leaving.isEmpty else { return }
    mover.sync {}
    leaving.values.forEach(settle)
  }
  /// Returns when every move and write asked for so far is done. Quitting waits for this.
  func moved() async {
    await withCheckedContinuation { done in mover.async { done.resume() } }
    leaving.values.forEach(settle)
    await withCheckedContinuation { done in archiveWriter.async { done.resume() } }
  }
  /// Clearing an old one. What the person tossed themselves can still be undone.
  /// The list is read again by the caller, once for all of them.
  func clear(_ snap: Snap) throws {
    _ = try trash(snap.url)
    thumbnails.removeObject(forKey: snap.id as NSString)
  }
  /// Brings the whole run back.
  @discardableResult func undoToss() -> Bool {
    finishMoves()
    var back = false
    for item in tossedRun.reversed() {
      guard let place = item.trash, !Files.fm.fileExists(atPath: item.snap.url.path),
        (try? Files.fm.moveItem(at: place, to: item.snap.url)) != nil
      else { continue }
      back = true
    }
    guard back else { return false }
    forgetToss()
    reload()
    return true
  }
  func forgetToss() { (tossedRun, tossedAt) = ([], -.infinity) }
  /// Small enough to keep, large enough for the big preview.
  func thumbnail(_ snap: Snap) -> NSImage? {
    if let ready = thumbnails.object(forKey: snap.id as NSString) { return ready }
    guard let image = Self.read(snap) else { return nil }
    let made = NSImage(cgImage: image, size: .zero)
    thumbnails.setObject(made, forKey: snap.id as NSString)
    return made
  }
  static func read(_ snap: Snap, side: CGFloat = 1000) -> CGImage? {
    switch snap.kind {
    case .picture:
      guard let source = CGImageSourceCreateWithURL(snap.url as CFURL, nil) else { return nil }
      return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: side,
      ] as CFDictionary)
    case .video:
      let maker = AVAssetImageGenerator(asset: AVURLAsset(url: snap.url))
      maker.appliesPreferredTrackTransform = true
      maker.maximumSize = CGSize(width: side, height: side)
      return try? maker.copyCGImage(at: .zero, actualTime: nil)
    }
  }
}

/// What a snap shows.
enum SnapTarget {
  /// In macOS's own places, counted from the bottom left of the first display.
  case area(CGRect, NSScreen)
  case window(CGWindowID, NSScreen)
  case screen(NSScreen)
}
struct SnapChoice { var target: SnapTarget, video = false }
enum SnapPaste: String, Codable, CaseIterable { case off, snap, path }
/// What happens to a video once it is complete.
enum SnapFate { case keep, draft, toss }
enum SnapState { case off, picking, taking, filming, saving }

/// Records one video. `level` gets the microphone's loudness from 0 to 1.
@MainActor protocol SnapFilming: AnyObject {
  func start(
    _ target: SnapTarget, to url: URL, sound: Bool, hidden: [CGWindowID],
    level: @escaping @MainActor (Double) -> Void, failed: @escaping @MainActor (Error) -> Void
  ) async throws
  /// Returns when the file is complete.
  func stop() async throws
  /// Draws you into the next recording.
  func use(_ face: FaceOverlay?)
  /// The next recording may get your face later with `showFace`, from the pictures in `feed`.
  func mayShowFace(_ feed: FaceFeed)
  /// You join the recording that runs, or leave it. It goes on as it is. When it throws, you stay out.
  func showFace(_ on: Bool) async throws
  /// The next recording is written so that it can be opened even if OpenCapture ends in the middle.
  func writeSafely()
  /// The next recording says how long its start took.
  func timed(_ tell: @escaping @MainActor (FilmTiming) -> Void)
  /// Small pictures of what is recorded, now and in the next recordings, until it is told nil.
  func look(_ show: (@MainActor (CGImage) -> Void)?, every: Double)
  /// The next recording may go to another display with `move`.
  func mayMove()
  /// Goes on in the same file with another display, fitted into the size it began with. When it
  /// throws, the recording goes on as it was.
  func move(to screen: NSScreen, hidden: [CGWindowID]) async throws
  /// The next recording may become an area or a window with `narrow`, until `settle` says it will not.
  func mayNarrow()
  /// Hides the screen layer while the camera and microphone keep recording.
  func hideSource(_ hidden: Bool)
  /// Changes what is filmed from here on, in the same file.
  func replaceSource(with target: SnapTarget, hidden: [CGWindowID]) async throws
  func settle()
  /// Goes on as only this part, from the first moment and with every word, in a new file that takes
  /// the place of the one before. When it throws, the recording goes on as it was.
  func narrow(to target: SnapTarget, in url: URL, hidden: [CGWindowID]) async throws
}
extension SnapFilming {
  func look(_ show: (@MainActor (CGImage) -> Void)?, every: Double) {}
  func mayMove() {}
  func move(to screen: NSScreen, hidden: [CGWindowID]) async throws {
    throw Issue("This recording stays on its display.")
  }
  func hideSource(_ hidden: Bool) {}
  func replaceSource(with target: SnapTarget, hidden: [CGWindowID]) async throws {
    throw Issue("This recording stays as it is.")
  }
  func mayNarrow() {}
  func settle() {}
  func narrow(to target: SnapTarget, in url: URL, hidden: [CGWindowID]) async throws {
    throw Issue("This recording stays as it is.")
  }
  func timed(_ tell: @escaping @MainActor (FilmTiming) -> Void) {}
  func writeSafely() {}
  func mayShowFace(_ feed: FaceFeed) {}
  func showFace(_ on: Bool) async throws { throw Issue("This recording stays without your camera.") }
  func use(_ face: FaceOverlay?) {}
}
/// Lets the person choose what to snap. Calls `done` once, with nil when they gave up.
@MainActor protocol SnapPicking: AnyObject {
  func pick(done: @escaping @MainActor (SnapChoice?) -> Void)
  func cancel()
  /// Puts the camera switch in the bar of the next pick. `changed` says what is chosen in it.
  func offer(video: Bool, camera: Bool, changed: @escaping @MainActor (Bool, Bool) -> Void)
}
extension SnapPicking {
  func offer(video: Bool, camera: Bool, changed: @escaping @MainActor (Bool, Bool) -> Void) {}
}
