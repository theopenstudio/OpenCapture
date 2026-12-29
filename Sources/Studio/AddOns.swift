import Combine
import CryptoKit
import Security
import SwiftUI

/// A local add-on: an app of its own in the AddOns folder.
struct AddOn: Identifiable, Equatable, Sendable {
  let app: URL, name: String, executable: String, symbol: String, detail: String
  var id: URL { app }

  static func read(_ app: URL) -> AddOn? {
    guard let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
      let version = info["OpenCaptureAddOn"] as? NSNumber,
      CFGetTypeID(version) == CFNumberGetTypeID(), !CFNumberIsFloatType(version), version == 1,
      let name = info["CFBundleName"] as? String, !name.isEmpty,
      let executable = info["CFBundleExecutable"] as? String, !executable.isEmpty,
      !executable.contains("/"), executable != "..", executable != "."
    else { return nil }
    let symbol = (info["OpenCaptureAddOnSymbol"] as? String).flatMap {
      NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil ? nil : $0
    }
    return AddOn(
      app: app, name: name, executable: executable, symbol: symbol ?? "puzzlepiece.extension",
      detail: info["OpenCaptureAddOnDetail"] as? String ?? "")
  }
  /// Where a link really leads. Nil when that is outside the folder.
  static func resolved(_ url: URL, in folder: URL) -> URL? {
    let real = url.resolvingSymlinksInPath()
    return real.path.hasPrefix(folder.resolvingSymlinksInPath().path + "/") ? real : nil
  }
  static func found(in folder: URL) -> [AddOn] {
    let names = (try? Files.fm.contentsOfDirectory(atPath: folder.path)) ?? []
    return names.filter { $0.hasSuffix(".app") }.sorted().compactMap {
      let app = folder.appendingPathComponent($0)
      return resolved(app, in: folder) == nil ? nil : read(app)
    }
  }
}

/// Only an add-on signed with the certificate that signed the running app is started.
enum AddOnSignature {
  /// Nil for an ad-hoc or unsigned build, which therefore starts no add-on.
  static let own: String? = {
    var running: SecCode?, code: SecStaticCode?
    guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
      SecCodeCopyStaticCode(running, [], &code) == errSecSuccess, let code
    else { return nil }
    return leaf(code)
  }()
  static func code(_ url: URL) -> SecStaticCode? {
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess else { return nil }
    return code
  }
  static func leaf(_ code: SecStaticCode) -> String? {
    var info: CFDictionary?
    let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
    guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess,
      let all = info as? [String: Any],
      let first = (all[kSecCodeInfoCertificates as String] as? [SecCertificate])?.first
    else { return nil }
    return Insecure.SHA1.hash(data: SecCertificateCopyData(first) as Data)
      .map { String(format: "%02x", $0) }.joined()
  }
  /// Reads every file of the app, so not for the main thread.
  static func isSigned(_ app: URL, by leaf: String?) -> Bool {
    var requirement: SecRequirement?
    guard let leaf, let code = code(app),
      SecRequirementCreateWithString("certificate leaf = H\"\(leaf)\"" as CFString, [], &requirement)
        == errSecSuccess
    else { return false }
    let flags = SecCSFlags(
      rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
    return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
  }
}

/// One running copy of an add-on.
protocol AddOnProcess {
  var bundleURL: URL? { get }
  var isTerminated: Bool { get }
  @discardableResult func terminate() -> Bool
}
extension NSRunningApplication: AddOnProcess {}

/// What starting add-ons asks of macOS. Tests give their own, and start no app.
@MainActor protocol AddOnSystem {
  var apps: [any AddOnProcess] { get }
  func open(_ app: URL, arguments: [String], newInstance: Bool) async
}

struct AddOnWorkspace: AddOnSystem {
  var apps: [any AddOnProcess] { NSWorkspace.shared.runningApplications }
  /// An app of its own to macOS, with its own permissions. A running one gets a reopen event,
  /// unless a new instance is asked for: an old one that is still closing must not take its place.
  func open(_ app: URL, arguments: [String], newInstance: Bool) async {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.addsToRecentItems = false
    configuration.createsNewApplicationInstance = newInstance
    configuration.arguments = arguments
    _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
  }
}

@MainActor final class AddOns: ObservableObject {
  /// Those that passed the check. One that ended stays, so a click can start it again.
  @Published private(set) var list: [AddOn] = []
  private var starting: Set<URL> = [], wanted: Set<URL> = []
  private var stopped = false
  private let folder: URL
  private let system: any AddOnSystem
  private let trusted: @Sendable (URL) -> Bool

  init(
    root: URL, system: (any AddOnSystem)? = nil,
    trusted: @escaping @Sendable (URL) -> Bool = {
      AddOnSignature.isSigned($0, by: AddOnSignature.own)
    }
  ) {
    folder = root.appendingPathComponent("AddOns", isDirectory: true)
    (self.system, self.trusted) = (system ?? AddOnWorkspace(), trusted)
  }

  func start() async {
    let folder = folder
    let found = await Task.detached { AddOn.found(in: folder) }.value
    for addOn in found { await launch(addOn) }
  }

  func open(_ addOn: AddOn) async {
    if !starting.contains(addOn.id), let app = AddOn.resolved(addOn.app, in: folder),
      !running(app).isEmpty
    {
      return await system.open(app, arguments: arguments(open: true), newInstance: false)
    }
    // It ended by itself, or is about to start.
    wanted.insert(addOn.id)
    await launch(addOn)
  }

  /// Asks each to end, and does not wait: a quit or an update is never held up.
  func stop() {
    stopped = true
    for addOn in list {
      if let app = AddOn.resolved(addOn.app, in: folder) { running(app).forEach { $0.terminate() } }
    }
  }

  /// The running copies of exactly this bundle. Another copy elsewhere is not ours.
  private func running(_ app: URL) -> [any AddOnProcess] {
    system.apps.filter {
      !$0.isTerminated && $0.bundleURL?.resolvingSymlinksInPath().path == app.path
    }
  }
  private func arguments(open: Bool) -> [String] {
    ["--add-on", "\(getpid())"] + (open ? ["--open"] : [])
  }
  /// The bundle to start, checked now: the files may not be the ones seen before.
  private func checked(_ addOn: AddOn) async -> URL? {
    let folder = folder, trusted = trusted
    return await Task.detached { () -> URL? in
      guard let app = AddOn.resolved(addOn.app, in: folder), trusted(app) else { return nil }
      return app
    }.value
  }

  private func launch(_ addOn: AddOn) async {
    guard starting.insert(addOn.id).inserted else { return }
    defer {
      starting.remove(addOn.id)
      wanted.remove(addOn.id)
    }
    let app = await checked(addOn)
    guard !stopped else { return }
    guard let app else { return list.removeAll { $0.id == addOn.id } }
    if !list.contains(addOn) { list.append(addOn) }
    let open = wanted.contains(addOn.id)
    await system.open(app, arguments: arguments(open: open), newInstance: true)
    if stopped { running(app).forEach { $0.terminate() } }
  }
}

extension Studio {
  /// Keeps the widget's buttons to the list, and lets them open an add-on.
  func follow(_ source: AddOns) {
    addOnWatch = source.$list.sink { [weak self] in self?.addOns = $0 }
    openAddOn = { addOn in Task { await source.open(addOn) } }
  }
  /// The widget closes, and the app in front keeps the focus.
  func openFromWidget(_ addOn: AddOn) {
    if showsQuickSettings { stopLearning() }
    showsQuickSettings = false
    hoverWidget(false)
    openAddOn(addOn)
  }
}

/// The round button beside the pill that opens one add-on.
struct AddOnCircle: View {
  let addOn: AddOn
  var lit = false
  let open: () -> Void
  static let small: CGFloat = 36, gap: CGFloat = 6
  var body: some View {
    Button(action: open) {
      Image(systemName: addOn.symbol).font(.system(size: 15, weight: .medium))
        .foregroundStyle(.white.opacity(0.85))
        .frame(width: Self.small, height: Self.small)
        .background(.white.opacity(lit ? 0.12 : 0), in: Circle())
        .background(night, in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.17)))
        .contentShape(Circle())
    }.buttonStyle(.plain).accessibilityLabel("Open \(addOn.name)")
  }
}

/// The tray's row for each add-on. Nothing at all without one.
struct AddOnRows: View {
  @ObservedObject var addOns: AddOns
  let leave: (@escaping @MainActor () -> Void) -> Void

  var body: some View {
    ForEach(addOns.list) { addOn in
      Button {
        leave { Task { await addOns.open(addOn) } }
      } label: {
        HStack(spacing: 7) {
          Image(systemName: addOn.symbol).font(.system(size: 12, weight: .semibold))
          Text(addOn.name).fontWeight(.semibold).lineLimit(1).layoutPriority(1)
          Text(addOn.detail).foregroundStyle(.white.opacity(0.62)).lineLimit(1)
          Spacer(minLength: 0)
          Text("Open").fontWeight(.semibold).foregroundStyle(paleFill).fixedSize()
        }.font(.system(size: 12)).padding(.horizontal, 9).frame(height: 30)
          .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
          .contentShape(RoundedRectangle(cornerRadius: 8))
      }.buttonStyle(.plain)
        .tip("Open \(addOn.name)")
        .accessibilityLabel(
          "Open \(addOn.name)" + (addOn.detail.isEmpty ? "" : ", \(addOn.detail)"))
    }
  }
}
