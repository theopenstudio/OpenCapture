import AppKit
import DictationCore

/// What a prompt's folder says about it. The folder is the record; nothing else has to exist.
struct KeptPrompt: Codable {
  struct Picture: Codable {
    var number: Int, start: Double, end: Double
    /// Where the picture is, when it is not in the prompt's own folder. A snap has its own place.
    var file: String?
  }
  var id: UUID, made: Date, take: UUID?, text: String, pictures: [Picture]
  /// Nil in records from before 1.25.0.
  var pinned: Bool?
}

/// Every Magic Capture, kept until the person deletes it or it is cleared as old. See the Drive.
@MainActor final class PromptStore: ObservableObject {
  /// Newest first.
  @Published private(set) var prompts = [Shelf]()
  var folder: ShelfFolder {
    didSet { if folder.root != oldValue.root { reload() } }
  }
  /// Told when one is deleted. `cleared` went to the Trash and can be put back.
  var forgot: (_ id: UUID, _ cleared: Bool) -> Void = { _, _ in }
  /// Moves a folder to the Trash and says where it went.
  var trash: (URL) throws -> URL = SnapStore.moveToTrash
  init(folder: ShelfFolder) {
    self.folder = folder
    reload()
  }
  private func shelf(_ kept: KeptPrompt, in place: URL) -> Shelf {
    let shots = kept.pictures.compactMap { picture -> Shot? in
      let url = picture.file.map { URL(fileURLWithPath: $0) }
        ?? place.appendingPathComponent("\(picture.number).png")
      guard Files.fm.fileExists(atPath: url.path) else { return nil }
      return Shot(number: picture.number, url: url, start: picture.start, end: picture.end)
    }
    // Shared, so clearing it from the widget never deletes what is kept here.
    return Shelf(
      id: kept.id, made: kept.made, take: kept.take, text: kept.text, shots: shots, folder: place,
      shared: true, kept: true, pinned: kept.pinned == true)
  }
  func reload() {
    prompts = folder.all().compactMap { place -> Shelf? in
      guard let data = try? Data(contentsOf: place.appendingPathComponent(ShelfFolder.record)),
        let kept = try? JSONDecoder().decode(KeptPrompt.self, from: data)
      else { return nil }
      let found = shelf(kept, in: place)
      return found.isEmpty ? nil : found
    }.sorted { $0.made > $1.made }
  }
  /// Writes the prompt next to its pictures. Doing it again replaces what was there.
  func keep(_ live: Shelf) throws {
    let known = prompts.firstIndex { $0.id == live.id }
    let place = try known.flatMap { prompts[$0].folder } ?? live.folder ?? folder.make()
    try Files.dir(place)
    let own = place.standardizedFileURL.path
    let kept = KeptPrompt(
      id: live.id, made: live.made, take: live.take, text: live.text,
      pictures: live.shots.map {
        let inside = $0.url.deletingLastPathComponent().standardizedFileURL.path == own
        return .init(number: $0.number, start: $0.start, end: $0.end, file: inside ? nil : $0.url.path)
      },
      // The pin is set in the Drive. A prompt that was brought back does not take it away.
      pinned: known.flatMap { prompts[$0].pinned ? true : nil })
    try write(kept, in: place)
    if let known { prompts[known] = shelf(kept, in: place) } else {
      prompts.append(shelf(kept, in: place))
      prompts.sort { $0.made > $1.made }
    }
  }
  private func write(_ kept: KeptPrompt, in place: URL) throws {
    let url = place.appendingPathComponent(ShelfFolder.record)
    try JSONEncoder().encode(kept).write(to: url, options: .atomic)
    try? Files.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }
  func isPinned(_ id: UUID) -> Bool { prompts.contains { $0.id == id && $0.pinned } }
  func pin(_ id: UUID, _ on: Bool) throws {
    guard let index = prompts.firstIndex(where: { $0.id == id }), let place = prompts[index].folder
    else { return }
    let data = try Data(contentsOf: place.appendingPathComponent(ShelfFolder.record))
    var kept = try JSONDecoder().decode(KeptPrompt.self, from: data)
    kept.pinned = on ? true : nil
    try write(kept, in: place)
    prompts[index].pinned = on
  }
  /// Whether this is a folder OpenCapture made, with its record in it.
  func owns(_ shelf: Shelf) -> Bool {
    guard let place = shelf.folder else { return false }
    return place.deletingLastPathComponent().resolvingSymlinksInPath().path
      == folder.root.resolvingSymlinksInPath().path
      && ShelfFolder.isOurs(place)
      && Files.fm.fileExists(atPath: place.appendingPathComponent(ShelfFolder.record).path)
  }
  /// Clearing an old one: the whole folder goes to the Trash. False when it stayed.
  func clear(_ id: UUID) -> Bool {
    guard let prompt = prompts.first(where: { $0.id == id }), owns(prompt), let place = prompt.folder,
      (try? trash(place)) != nil
    else { return false }
    prompts.removeAll { $0.id == id }
    forgot(id, true)
    return true
  }
  /// With its own pictures. A snap it used stays where it is.
  func delete(_ id: UUID) {
    guard let place = prompts.first(where: { $0.id == id })?.folder else { return }
    folder.remove(place)
    prompts.removeAll { $0.id == id }
    forgot(id, false)
  }
}

extension Studio {
  var shelfFolder: ShelfFolder {
    get { prompts.folder }
    set { prompts.folder = newValue }
  }
  var keepsPrompts: Bool { library.preferences.forgetsPrompts != true }
  /// Runs whenever the waiting prompt changes. A practice one is not worth keeping.
  func keepPrompt(after before: Shelf?) {
    guard keepsPrompts, setup == nil, let shelf, !shelf.isEmpty,
      before?.id != shelf.id || before?.text != shelf.text
        || before?.shots.map(\.number) != shelf.shots.map(\.number)
    else { return }
    do {
      try prompts.keep(shelf)
      clearSoon()
    } catch {
      message = "This Magic Capture could not be kept in the Drive. " + error.localizedDescription
    }
  }
  /// The words with a link to each picture. The links go on working for as long as it is kept.
  @discardableResult func copyPrompt(_ shelf: Shelf) -> Bool {
    clipboard.put(PromptText.withLinks(shelf.text, files: shelf.files))
  }
}
