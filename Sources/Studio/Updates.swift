import AppKit
import Security
import SwiftUI

/// The folder a newer version waits in, and the app it takes the place of.
/// Only files: nothing here needs the main thread.
struct UpdateFolder: Sendable {
  let root: URL, app: URL
  var waiting: URL { root.appendingPathComponent("OpenCapture.app") }
  /// The version before, until the new one has started well.
  var old: URL { root.appendingPathComponent("Old", isDirectory: true) }

  /// One copy that was found. Another copy of the same version is another one.
  struct Copy: Equatable, Sendable { let version: String, number: UInt64 }

  private static func info(_ app: URL) -> (id: String, version: String)? {
    let file = app.appendingPathComponent("Contents/Info.plist")
    guard let all = NSDictionary(contentsOf: file), let id = all["CFBundleIdentifier"] as? String,
      let version = all["CFBundleShortVersionString"] as? String
    else { return nil }
    return (id, version)
  }
  /// The volume and number of a real folder. Nil for a link: a move would take the link.
  private static func place(_ url: URL) -> (volume: Int, number: UInt64)? {
    guard let facts = try? Files.fm.attributesOfItem(atPath: url.path),
      facts[.type] as? FileAttributeType == .typeDirectory,
      let volume = facts[.systemNumber] as? Int, let number = facts[.systemFileNumber] as? UInt64
    else { return nil }
    return (volume, number)
  }
  static func isNewer(_ version: String, than other: String) -> Bool {
    version.compare(other, options: .numeric) == .orderedDescending
  }

  /// A newer version of this app that can be moved into its place. Quick, and does not look
  /// at the signature.
  func find() -> Copy? {
    guard app.pathExtension == "app", !app.path.hasPrefix(root.path + "/"),
      let here = Self.place(app), let there = Self.place(waiting), here.volume == there.volume,
      let now = Self.info(app), let next = Self.info(waiting), now.id == next.id,
      Self.isNewer(next.version, than: now.version),
      Files.fm.isWritableFile(atPath: app.path),
      Files.fm.isWritableFile(atPath: app.deletingLastPathComponent().path)
    else { return nil }
    return Copy(version: next.version, number: there.number)
  }

  /// Reads every file of the waiting copy: all of it is there, unchanged, and from whoever
  /// signed the app it replaces. Another signature would cost the macOS permissions.
  func isWhole() -> Bool {
    guard let code = Self.code(waiting) else { return false }
    let flags = SecCSFlags(
      rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
    return SecStaticCodeCheckValidity(code, flags, Self.signer(app)) == errSecSuccess
  }
  private static func code(_ app: URL) -> SecStaticCode? {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess else { return nil }
    return code
  }
  /// Nil for an app with no identity. Its signature only says which build it is.
  private static func signer(_ app: URL) -> SecRequirement? {
    var signer: SecRequirement?, text: CFString?
    guard let code = code(app), SecCodeCopyDesignatedRequirement(code, [], &signer) == errSecSuccess,
      let signer, SecRequirementCopyString(signer, [], &text) == errSecSuccess,
      let text = text as String?, !text.contains("cdhash")
    else { return nil }
    return signer
  }

  /// Both change places in one step of the file system, so there is never no app, or half of one.
  /// If that is refused, nothing has changed.
  func swap() -> Bool {
    guard renamex_np(waiting.path, app.path, UInt32(RENAME_SWAP)) == 0 else { return false }
    // The version before is now where the new one waited.
    try? Files.fm.removeItem(at: old)
    try? Files.dir(old)
    rename(waiting.path, old.appendingPathComponent("OpenCapture.app").path)
    return true
  }

  /// Removes the version before, and a waiting copy that is not newer.
  func tidy() {
    guard !app.path.hasPrefix(root.path + "/"), let now = Self.info(app) else { return }
    try? Files.fm.removeItem(at: old)
    if let next = Self.info(waiting), next.id == now.id, !Self.isNewer(next.version, than: now.version) {
      try? Files.fm.removeItem(at: waiting)
    }
  }
}

/// Offers a version that `Scripts/install.py` left in the update folder. Downloads nothing.
@MainActor final class Updates: ObservableObject {
  static let failed = "updateFailed"
  /// The version that is ready.
  @Published private(set) var ready: String?
  let folder: UpdateFolder
  var restarting = false
  var defaults = UserDefaults.standard
  var quit: () -> Void = { NSApp.terminate(nil) }
  var open: (URL) -> Void = Updates.openAgain
  var whole: @Sendable (UpdateFolder) -> Bool = { $0.isWhole() }
  private var startedWell: () -> Bool = { false }
  private var timer: Timer?, looking: Task<Void, Never>?, tidied = false
  /// Each copy is about 2 GB, so its signature is read once.
  private var checked: (copy: UpdateFolder.Copy, whole: Bool)?

  init(root: URL, app: URL = Bundle.main.bundleURL) {
    folder = UpdateFolder(root: root.appendingPathComponent("Update", isDirectory: true), app: app)
  }
  /// Only the one running OpenCapture calls this. Without it, quitting changes nothing.
  func begin(startedWell: @escaping () -> Bool) {
    self.startedWell = startedWell
    let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick() }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
    tick()
  }
  func tick() {
    if !tidied, startedWell() {
      tidied = true
      let folder = folder
      Task.detached(priority: .utility) { folder.tidy() }
    }
    guard looking == nil else { return }
    looking = Task {
      await look()
      looking = nil
    }
  }
  func look() async {
    let folder = folder, known = checked, whole = whole
    checked = await Task.detached(priority: .utility) {
      guard let copy = folder.find() else { return nil }
      if let known, known.copy == copy { return known }
      return (copy, whole(folder))
    }.value
    let found = checked?.whole == true ? checked?.copy.version : nil
    if ready != found { ready = found }
  }
  /// The last thing before OpenCapture ends, when everything is saved and the models have stopped.
  func finish() async {
    guard let timer else { return }
    timer.invalidate()
    self.timer = nil
    await looking?.value
    await look()
    let folder = folder
    let switched = ready != nil ? await Task.detached { folder.swap() }.value : false
    guard restarting else { return }
    if !switched { defaults.set(true, forKey: Self.failed) }
    open(folder.app)
  }
  /// Opens the app once this one is gone.
  nonisolated private static func openAgain(_ app: URL) {
    let wait = Process()
    wait.executableURL = URL(fileURLWithPath: "/bin/sh")
    wait.arguments = [
      "-c",
      "n=0; while kill -0 \"$1\" 2>/dev/null && [ $n -lt 300 ]; do sleep 0.1; n=$((n+1)); done; exec /usr/bin/open \"$2\"",
      "sh", "\(ProcessInfo.processInfo.processIdentifier)", app.path,
    ]
    try? wait.run()
  }
}

extension Studio {
  func beginUpdates() {
    if updates.defaults.bool(forKey: Updates.failed) {
      updates.defaults.removeObject(forKey: Updates.failed)
      message = "OpenCapture could not switch to the new version, so this is still the old one. Nothing was lost."
    }
    updates.begin { [weak self] in self?.ready == true }
  }
  /// Something that a restart would end or lose.
  var holdsWork: Bool {
    let blank = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    return phase != .idle || !jobs.isEmpty || openingMicrophone || cancelling || asking || pasting || afterPaste != nil
      || snapState != .off || snapAsks || demo != nil || adding || working || changes > 0
      || noting || !blank || !unsaved.isEmpty || installing != nil || setup != nil || touring
      // A waiting prompt is only safe when it is also in the Drive.
      || shelf != nil && !keepsPrompts
  }
  /// The version to offer now.
  var offersUpdate: String? { holdsWork ? nil : updates.ready }
  func restartToUpdate() {
    guard offersUpdate != nil else { return }
    updates.restarting = true
    updates.quit()
  }
}

extension View {
  /// Text in a field that is not saved yet, so no restart is offered.
  func unsaved(_ name: String, _ waiting: Bool, _ s: Studio) -> some View {
    onChange(of: waiting, initial: true) { _, waiting in
      if waiting { s.unsaved.insert(name) } else if s.unsaved.contains(name) { s.unsaved.remove(name) }
    }.onDisappear { s.unsaved.remove(name) }
  }
}

// MARK: The button

enum UpdateWords {
  static let button = "Update ready, restart", menu = "Update Ready, Restart"
  static let tip = "OpenCapture closes and opens again with the new version"
}
/// In the menu bar panel. Not there when there is nothing to do.
struct UpdateRow: View {
  @ObservedObject var s: Studio
  @ObservedObject var updates: Updates
  init(s: Studio) { (self.s, updates) = (s, s.updates) }
  var body: some View {
    if let version = s.offersUpdate {
      Button {
        s.restartToUpdate()
      } label: {
        HStack(spacing: 7) {
          Image(systemName: "arrow.triangle.2.circlepath")
          Text(UpdateWords.button)
          Spacer(minLength: 0)
          Text(version).fontWeight(.medium).opacity(0.7)
        }.font(.system(size: 12, weight: .semibold)).foregroundStyle(paleInk)
          .padding(.horizontal, 9).frame(height: 30)
          .background(paleFill, in: RoundedRectangle(cornerRadius: 8))
          .contentShape(RoundedRectangle(cornerRadius: 8))
      }.buttonStyle(.plain).tip(UpdateWords.tip)
    }
  }
}
/// At the top of the page in the window.
struct UpdateBanner: View {
  @ObservedObject var s: Studio
  @ObservedObject var updates: Updates
  init(s: Studio) { (self.s, updates) = (s, s.updates) }
  var body: some View {
    if let version = s.offersUpdate {
      HStack(spacing: 10) {
        Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(amber)
        Text("\(BrandMark.name) \(version) is on this Mac.")
        Spacer()
        Button(UpdateWords.button) { s.restartToUpdate() }.buttonStyle(.look(.main, small: true))
          .help(UpdateWords.tip)
      }.padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8).onCard(10)
        .padding(.horizontal, 24).padding(.top, 16)
    }
  }
}
