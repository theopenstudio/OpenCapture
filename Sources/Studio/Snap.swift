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
  var id: String { url.lastPathComponent }
}

/// Keeps every snap in one folder of ordinary files, instead of on the desktop.
@MainActor final class SnapStore: ObservableObject {
  /// Newest first.
  @Published private(set) var snaps = [Snap]()
  /// The last snap that was tossed, and where it is in the Trash.
  @Published private(set) var tossed: (snap: Snap, trash: URL)?
  var pinned: [Snap] { snaps.filter(\.pinned) }
  let root: URL
  private let pinsFile: URL
  private var pins = Set<String>()
  private let thumbnails = NSCache<NSString, NSImage>()
  /// Moves a file to the Trash and says where it went.
  var trash: (URL) throws -> URL = { url in
    var place: NSURL?
    try Files.fm.trashItem(at: url, resultingItemURL: &place)
    guard let place else { throw Issue("The Trash did not say where the file went.") }
    return place as URL
  }
  static var standardRoot: URL {
    Files.fm.homeDirectoryForCurrentUser.appendingPathComponent("Recordings/Snaps", isDirectory: true)
  }
  init(root: URL, pins: URL) {
    self.root = root
    pinsFile = pins
    if let data = try? Data(contentsOf: pins),
      let names = try? JSONDecoder().decode(Set<String>.self, from: data)
    { self.pins = names }
    reload()
  }
  /// The folder is the truth: files added, renamed or deleted in Finder show up here.
  func reload() {
    let keys: Set<URLResourceKey> = [.creationDateKey, .isRegularFileKey]
    let files = (try? Files.fm.contentsOfDirectory(
      at: root, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
    let found = files.compactMap { url -> Snap? in
      guard let kind = Snap.Kind(rawValue: url.pathExtension.lowercased()),
        let facts = try? url.resourceValues(forKeys: keys), facts.isRegularFile == true
      else { return nil }
      return Snap(
        url: url, kind: kind, made: facts.creationDate ?? .distantPast,
        pinned: pins.contains(url.lastPathComponent))
    }.sorted { ($0.made, $0.id) > ($1.made, $1.id) }
    if found != snaps { snaps = found }
  }
  /// A free name without spaces, which agents and terminals open reliably.
  func newFile(_ kind: Snap.Kind, now: Date = Date()) throws -> URL {
    try Files.fm.createDirectory(at: root, withIntermediateDirectories: true)
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.dateFormat = "yyyyMMdd-HHmmss"
    let name = "snap-" + format.string(from: now)
    var url = root.appendingPathComponent(name + "." + kind.rawValue), copy = 2
    while Files.fm.fileExists(atPath: url.path) {
      url = root.appendingPathComponent("\(name)-\(copy).\(kind.rawValue)")
      copy += 1
    }
    return url
  }
  func add(_ image: CGImage) throws -> Snap {
    let url = try newFile(.picture)
    try ScreenPicture.save(image, to: url)
    return try added(url)
  }
  /// Lists a file that was just written into the folder.
  func added(_ url: URL) throws -> Snap {
    reload()
    guard let snap = snaps.first(where: { $0.id == url.lastPathComponent }) else {
      throw Issue("The snap could not be saved.")
    }
    return snap
  }
  func pin(_ snap: Snap, _ on: Bool) {
    if on { pins.insert(snap.id) } else { pins.remove(snap.id) }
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
    let place = try trash(snap.url)
    thumbnails.removeObject(forKey: snap.id as NSString)
    tossed = (snap, place)
    reload()
  }
  @discardableResult func undoToss() -> Bool {
    guard let last = tossed, !Files.fm.fileExists(atPath: last.snap.url.path),
      (try? Files.fm.moveItem(at: last.trash, to: last.snap.url)) != nil
    else { return false }
    tossed = nil
    reload()
    return true
  }
  func forgetToss() { tossed = nil }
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
}
extension SnapFilming {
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
