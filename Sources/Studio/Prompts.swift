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
}

/// Every Magic Capture, kept until the person deletes it. See the Drive.
@MainActor final class PromptStore: ObservableObject {
  /// Newest first.
  @Published private(set) var prompts = [Shelf]()
  var folder: ShelfFolder {
    didSet { if folder.root != oldValue.root { reload() } }
  }
  /// Told when one is deleted.
  var forgot: (UUID) -> Void = { _ in }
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
      shared: true, kept: true)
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
      })
    let url = place.appendingPathComponent(ShelfFolder.record)
    try JSONEncoder().encode(kept).write(to: url, options: .atomic)
    try? Files.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    if let known { prompts[known] = shelf(kept, in: place) } else {
      prompts.append(shelf(kept, in: place))
      prompts.sort { $0.made > $1.made }
    }
  }
  /// With its own pictures. A snap it used stays where it is.
  func delete(_ id: UUID) {
    guard let place = prompts.first(where: { $0.id == id })?.folder else { return }
    folder.remove(place)
    prompts.removeAll { $0.id == id }
    forgot(id)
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
    do { try prompts.keep(shelf) } catch {
      message = "This Magic Capture could not be kept in the Drive. " + error.localizedDescription
    }
  }
  /// The words with a link to each picture. The links go on working for as long as it is kept.
  @discardableResult func copyPrompt(_ shelf: Shelf) -> Bool {
    clipboard.put(PromptText.withLinks(shelf.text, files: shelf.files))
  }
}
