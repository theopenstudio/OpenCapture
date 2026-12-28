import AppKit
import Testing

@testable import Studio

/// Everything here lives in a bench's temporary folder.
@MainActor struct SnapFolderTests {
  private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
  private func folder(_ b: SnapBench, _ name: String) throws -> URL {
    let url = b.folder.appendingPathComponent(name, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }
  private func film(_ b: SnapBench) async throws -> Snap {
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    b.s.record()
    try await b.until { b.s.shownSnap != nil }
    return try #require(b.s.shownSnap)
  }
  private func inside(_ snap: Snap, _ folder: URL) -> Bool {
    snap.url.deletingLastPathComponent().path == folder.path
  }

  @Test func everythingGoesToTheStandardFolderUntilItIsChanged() async throws {
    let b = SnapBench()
    defer { b.end() }
    let picture = try await b.snapPicture()
    b.s.clearResult()
    let video = try await film(b)
    #expect(inside(picture, b.s.snaps.root) && inside(video, b.s.snaps.root))
    #expect(b.s.snaps.folders == SnapFolders() && b.s.snaps.missed == nil)
  }
  @Test func aChosenFolderTakesNewSnapsAndKeepsOldOnesListed() async throws {
    let b = SnapBench()
    defer { b.end() }
    let old = try await b.snapPicture()
    b.s.pinSnap(old, true)
    b.s.clearResult()
    let first = try folder(b, "first"), second = try folder(b, "second")
    b.s.setSnapFolder(first, for: .picture)
    #expect(exists(old.url) && b.s.snaps.snaps.map(\.id) == [old.id])
    let picture = try await b.snapPicture()
    b.s.clearResult()
    let video = try await film(b)
    #expect(inside(picture, first) && inside(video, first) && exists(video.url))
    b.s.clearResult()
    b.s.setSnapFolder(second, for: .picture)
    b.s.setSnapFolder(nil, for: .picture)
    #expect(Set(b.s.snaps.snaps.map(\.id)) == [old.id, picture.id, video.id])
    b.s.pinSnap(picture, true)
    // Remembered after a restart, pins included.
    let again = Studio(root: b.folder)
    #expect(Set(again.snaps.snaps.map(\.id)) == [old.id, picture.id, video.id])
    #expect(Set(again.snaps.pinned.map(\.id)) == [old.id, picture.id])
    b.s.tossSnap(picture)
    #expect(!exists(picture.url))
    b.s.undoToss()
    #expect(exists(picture.url) && b.s.snaps.pinned.contains { $0.id == picture.id })
    #expect(DriveList.fits(.snap(video), "video") && !DriveList.fits(.snap(video), "first"))
  }
  @Test func videosCanHaveTheirOwnFolder() async throws {
    let b = SnapBench()
    defer { b.end() }
    let pictures = try folder(b, "pictures"), videos = try folder(b, "videos")
    b.s.setSnapFolder(pictures, for: .picture)
    b.s.setSnapFolder(videos, for: .video)
    let picture = try await b.snapPicture()
    b.s.clearResult()
    let video = try await film(b)
    #expect(inside(picture, pictures) && inside(video, videos))
    // Recorded in the standard folder, and nothing is left there or half copied.
    #expect(b.film.url?.deletingLastPathComponent().path == b.s.snaps.root.path)
    #expect(!exists(b.film.url!))
    #expect(try FileManager.default.contentsOfDirectory(atPath: videos.path) == [video.name])
    b.s.setSnapFolder(nil, for: .video)
    #expect(b.s.snaps.folder(.video) == b.s.snaps.folder(.picture))
    #expect(Set(b.s.snaps.snaps.map(\.id)) == [picture.id, video.id])
  }
  @Test func aMissingFolderIsNeverMadeAndNothingIsLost() async throws {
    let b = SnapBench()
    defer { b.end() }
    let gone = b.folder.appendingPathComponent("unplugged", isDirectory: true)
    b.s.setSnapFolder(gone, for: .picture)
    let picture = try await b.snapPicture()
    #expect(inside(picture, b.s.snaps.root) && b.s.receipt == "Folder unavailable · saved in Snaps")
    #expect(b.s.message.contains("unplugged"))
    b.s.clearResult()
    let video = try await film(b)
    #expect(inside(video, b.s.snaps.root) && exists(video.url))
    #expect(b.s.receipt == "Folder unavailable · saved in Snaps" && !exists(gone))
  }
  @Test func aFolderThatCannotBeWrittenFallsBack() async throws {
    let b = SnapBench()
    defer { b.end() }
    let locked = try folder(b, "locked")
    try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
    defer {
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path)
    }
    b.s.setSnapFolder(locked, for: .picture)
    let picture = try await b.snapPicture()
    b.s.clearResult()
    let video = try await film(b)
    #expect(inside(picture, b.s.snaps.root) && inside(video, b.s.snaps.root) && exists(video.url))
    #expect(try FileManager.default.contentsOfDirectory(atPath: locked.path).isEmpty)
  }
  @Test func otherPeoplesFilesAreNeverListedCountedOrTouched() async throws {
    let b = SnapBench()
    defer { b.end() }
    let downloads = try folder(b, "downloads")
    let theirs = ["holiday.png", "film.mp4", "snap-20260101-120000.png", "notes.txt", "deep/more.png"]
      .map { downloads.appendingPathComponent($0) }
    _ = try folder(b, "downloads/deep")
    for url in theirs { try Data(repeating: 7, count: 100_000).write(to: url) }
    try FileManager.default.createSymbolicLink(
      at: downloads.appendingPathComponent("link.png"), withDestinationURL: theirs[0])
    b.s.setSnapFolder(downloads, for: .picture)
    #expect(b.s.snaps.snaps.isEmpty)
    let mine = try await b.snapPicture()
    #expect(b.s.snaps.snaps.map(\.id) == [mine.id])
    let size = try #require(mine.url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
    let drive = DriveUsage.measure(root: b.folder, prompts: b.s.shelfFolder.root, snaps: b.s.snaps.snaps)
    let all = StorageUsage.measure(
      root: b.folder, resources: b.folder, snaps: b.s.snaps.snaps.map(\.url))
    #expect(drive.pictures == size && drive.videos == 0 && all.snaps == size)
    // Renaming one of ours keeps it: the mark is on the file.
    let renamed = downloads.appendingPathComponent("chart.png")
    try FileManager.default.moveItem(at: mine.url, to: renamed)
    b.s.snaps.reload()
    #expect(b.s.snaps.snaps.map(\.name) == ["chart.png"])
    for snap in b.s.snaps.snaps { b.s.tossSnap(snap) }
    #expect(b.s.snaps.snaps.isEmpty && theirs.allSatisfy(exists))
  }
  @Test func aSavedVideoDraftGoesToTheVideoFolder() async throws {
    let b = SnapBench()
    defer { b.end() }
    let videos = try folder(b, "videos")
    b.s.setSnapFolder(videos, for: .video)
    b.s.snap()
    b.picker.choose(SnapChoice(target: b.anywhere, video: true))
    try await b.until { b.s.snapFilmRunning }
    b.s.draftSnap()
    try await b.until { b.s.snapState == .off }
    b.s.salvage(try #require(b.s.drafts.drafts.first))
    try await b.until { b.s.shownSnap != nil }
    #expect(b.s.shownSnap.map { inside($0, videos) } == true && b.s.drafts.drafts.isEmpty)
  }
}
