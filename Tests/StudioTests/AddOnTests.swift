import AppKit
import SwiftUI
import Testing

@testable import Studio

/// Stands in for macOS: no app is ever started.
@MainActor private final class FakeSystem: AddOnSystem {
  final class Copy: AddOnProcess {
    let bundleURL: URL?
    var isTerminated = false, asked = false
    init(_ url: URL) { bundleURL = url }
    func terminate() -> Bool {
      (asked, isTerminated) = (true, true)
      return true
    }
  }
  var copies: [Copy] = []
  var opened: [(app: URL, arguments: [String], new: Bool)] = []
  /// Held back, as macOS takes a moment to start an app.
  var holds = false
  var apps: [any AddOnProcess] { copies }
  func open(_ app: URL, arguments: [String], newInstance: Bool) async {
    opened.append((app, arguments, newInstance))
    while holds { try? await Task.sleep(nanoseconds: 10_000_000) }
    if newInstance || !copies.contains(where: { $0.bundleURL == app && !$0.isTerminated }) {
      copies.append(Copy(app))
    }
  }
}

extension AddOn {
  /// Made up, for the widget: nothing is read or started.
  static func named(_ name: String, _ symbol: String) -> AddOn {
    AddOn(
      app: URL(fileURLWithPath: "/nowhere/\(name).app"), name: name, executable: "run",
      symbol: symbol, detail: "")
  }
  static let example = named("Example", "star")
  static let second = named("Second", "bolt")
  static let third = named("Third", "leaf")
}

@MainActor struct AddOnTests {
  private let root = temporaryFolder().resolvingSymlinksInPath()
  private var folder: URL { root.appendingPathComponent("AddOns") }
  private let pid = "\(getpid())"

  @discardableResult private func bundle(
    _ name: String = "Sample", in place: URL? = nil, changes: [String: Any?] = [:]
  ) throws -> URL {
    let app = (place ?? folder).appendingPathComponent(name + ".app")
    let contents = app.appendingPathComponent("Contents")
    try FileManager.default.createDirectory(
      at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
    var info: [String: Any] = [
      "CFBundleName": name, "CFBundleExecutable": "run", "CFBundleIdentifier": "test.\(name)",
      "CFBundlePackageType": "APPL", "OpenCaptureAddOn": 1, "OpenCaptureAddOnSymbol": "star",
      "OpenCaptureAddOnDetail": "A short line",
    ]
    for (key, value) in changes { info[key] = value }
    try (info as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
    let run = contents.appendingPathComponent("MacOS/run")
    try Data("#!/bin/sh\nexit 0\n".utf8).write(to: run)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: run.path)
    return app
  }
  private func addOns(
    _ system: FakeSystem,
    trusted: @escaping @Sendable (URL) -> Bool = { _ in true }
  ) -> AddOns {
    AddOns(root: root, system: system, trusted: trusted)
  }

  @Test func readsTheInfoPlist() throws {
    let addOn = try #require(AddOn.read(try bundle()))
    #expect(addOn.name == "Sample" && addOn.executable == "run")
    #expect(addOn.symbol == "star" && addOn.detail == "A short line")
    let plain = try bundle(
      "Plain", changes: ["OpenCaptureAddOnSymbol": nil, "OpenCaptureAddOnDetail": nil])
    #expect(AddOn.read(plain)?.symbol == "puzzlepiece.extension" && AddOn.read(plain)?.detail == "")
    let odd = try bundle("Odd", changes: ["OpenCaptureAddOnSymbol": "no.such.symbol"])
    #expect(AddOn.read(odd)?.symbol == "puzzlepiece.extension")
    let refused: [[String: Any?]] = [
      ["OpenCaptureAddOn": nil], ["OpenCaptureAddOn": 2], ["OpenCaptureAddOn": "1"],
      ["OpenCaptureAddOn": true], ["OpenCaptureAddOn": 1.0], ["CFBundleName": nil],
      ["CFBundleExecutable": nil], ["CFBundleExecutable": "../run"],
    ]
    for (index, changes) in refused.enumerated() {
      let app = try bundle("Refused\(index)", changes: changes)
      #expect(AddOn.read(app) == nil, "\(changes)")
    }
  }

  @Test func noAddOnStartsNothingAndMakesNoFolder() async {
    let system = FakeSystem(), addOns = addOns(system)
    await addOns.start()
    #expect(addOns.list.isEmpty && system.opened.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: folder.path))
  }

  @Test func aLinkOutOfTheFolderIsRefused() async throws {
    let outside = try bundle("Outside", in: root.appendingPathComponent("Elsewhere"))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      at: folder.appendingPathComponent("Outside.app"), withDestinationURL: outside)
    #expect(AddOn.found(in: folder).isEmpty)
    let system = FakeSystem()
    await addOns(system).start()
    #expect(system.opened.isEmpty)
  }

  // MARK: The signature

  private func codesign(_ app: URL) throws {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    p.arguments = ["--force", "--sign", "-", app.path]
    p.standardError = FileHandle.nullDevice
    try p.run()
    p.waitUntilExit()
    #expect(p.terminationStatus == 0)
  }
  private func leaf(_ app: URL) -> String? {
    AddOnSignature.code(app).flatMap(AddOnSignature.leaf)
  }
  private let someone = String(repeating: "ab", count: 20)

  @Test func unsignedAndAdHocAreRefused() throws {
    let app = try bundle()
    #expect(!AddOnSignature.isSigned(app, by: someone))
    try codesign(app)
    #expect(leaf(app) == nil)
    #expect(!AddOnSignature.isSigned(app, by: someone))
    #expect(!AddOnSignature.isSigned(app, by: nil))
  }

  /// The tests are ad-hoc signed, like a build made without a certificate.
  @Test func anAppWithoutACertificateStartsNothing() async throws {
    try codesign(try bundle())
    #expect(AddOnSignature.own == nil)
    let system = FakeSystem()
    let addOns = AddOns(root: root, system: system)
    await addOns.start()
    #expect(addOns.list.isEmpty && system.opened.isEmpty)
  }

  private static let installed = URL(fileURLWithPath: "/Applications/OpenCapture.app")
  /// The one signed app at hand. It is read, and a clone of it is what gets changed.
  @Test(.enabled(if: AddOnSignature.code(installed).flatMap(AddOnSignature.leaf) != nil))
  func theSameCertificateIsAcceptedUntilAFileChanges() throws {
    let certificate = try #require(leaf(Self.installed))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let app = folder.appendingPathComponent("Clone.app")
    try FileManager.default.copyItem(at: Self.installed, to: app)
    #expect(AddOnSignature.isSigned(app, by: certificate))
    #expect(!AddOnSignature.isSigned(app, by: someone))
    let file = app.appendingPathComponent("Contents/Resources/DefaultModel.txt")
    var bytes = try Data(contentsOf: file)
    bytes.append(0x20)
    try bytes.write(to: file)
    #expect(!AddOnSignature.isSigned(app, by: certificate))
  }

  // MARK: Start, open, stop

  @Test func startsOpensAndStartsAgain() async throws {
    let app = try bundle()
    let system = FakeSystem(), addOns = addOns(system)
    await addOns.start()
    let addOn = try #require(addOns.list.first)
    #expect(system.opened.map(\.arguments) == [["--add-on", pid]])
    #expect(system.opened.first?.app.path == app.path)
    await addOns.open(addOn)
    #expect(system.opened.map(\.new) == [true, false] && system.copies.count == 1)
    // It ended by itself: the row stays, and nothing starts it until a click.
    system.copies[0].isTerminated = true
    #expect(addOns.list == [addOn] && system.opened.count == 2)
    await addOns.open(addOn)
    #expect(system.opened.last?.arguments == ["--add-on", pid, "--open"])
    #expect(system.opened.last?.new == true && system.copies.count == 2)
  }

  @Test func oneThatNoLongerPassesIsNotStartedAgain() async throws {
    let app = try bundle()
    let system = FakeSystem()
    let marker = app.appendingPathComponent("Contents/changed")
    let addOns = addOns(system) {
      !FileManager.default.fileExists(atPath: $0.path + "/Contents/changed")
    }
    await addOns.start()
    let addOn = try #require(addOns.list.first)
    system.copies[0].isTerminated = true
    try Data().write(to: marker)
    await addOns.open(addOn)
    #expect(system.opened.count == 1 && addOns.list.isEmpty)
  }

  @Test func startsItsOwnAndStopAsksEveryOneOfOursWithoutWaiting() async throws {
    let app = try bundle()
    let system = FakeSystem(), addOns = addOns(system)
    // One still closing from before a restart, and a copy of the same name elsewhere.
    let old = FakeSystem.Copy(app)
    let other = FakeSystem.Copy(root.appendingPathComponent("Elsewhere/Sample.app"))
    system.copies = [old, other]
    await addOns.start()
    #expect(system.opened.map(\.new) == [true] && system.copies.count == 3)
    addOns.stop()
    #expect(old.asked && system.copies[2].asked && !other.asked)
  }

  private func until(_ ready: () -> Bool) async throws {
    for _ in 0..<500 where !ready() { try await Task.sleep(nanoseconds: 10_000_000) }
    #expect(ready())
  }

  @Test func quittingWhileOneStartsStillEndsIt() async throws {
    try bundle()
    let system = FakeSystem(), addOns = addOns(system)
    system.holds = true
    let starting = Task { await addOns.start() }
    try await until { !system.opened.isEmpty }
    addOns.stop()
    system.holds = false
    await starting.value
    #expect(system.copies.count == 1 && system.copies[0].asked)
  }

  // MARK: The tray

  private func tray(_ studio: Studio, _ addOns: AddOns?) -> NSHostingView<TrayView> {
    NSHostingView(
      rootView: TrayView(
        s: studio, usage: UsageMonitor(), scrolls: false, addOns: addOns, close: { _ in }))
  }

  @Test func theTrayGrowsOnlyWithAnAddOn() async throws {
    let studio = Studio(root: temporaryFolder())
    let addOns = addOns(FakeSystem())
    let plain = tray(studio, nil).fittingSize
    #expect(tray(studio, addOns).fittingSize == plain)
    try bundle()
    try bundle("A much longer add-on name", changes: [
      "OpenCaptureAddOnDetail": "And a detail that is far too long to fit on one line of the tray",
    ])
    await addOns.start()
    let host = tray(studio, addOns)
    #expect(host.fittingSize.width == plain.width && host.fittingSize.height > plain.height)
    // Set OPENCAPTURE_VIEW_CAPTURES to a folder to save a picture. Nothing appears on screen.
    guard let out = ProcessInfo.processInfo.environment["OPENCAPTURE_VIEW_CAPTURES"] else { return }
    host.frame.size = host.fittingSize
    host.layoutSubtreeIfNeeded()
    let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: image)
    try image.representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: out).appendingPathComponent("tray-add-ons.png"))
  }

  // MARK: The widget

  /// Where each button of the open widget really is, from the middle of the panel.
  private func buttons(_ s: Studio) throws -> (panel: NSSize, frames: [NSRect]) {
    let size = WidgetSize.of(s)
    let host = NSHostingView(rootView: Indicator(s: s))
    let window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: -4000, y: -4000), size: size),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.contentView = host
    defer { window.close() }
    host.frame = NSRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    func all(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + all($0) } }
    let frames = all(host).filter { $0 is PointerView }.map { $0.convert($0.bounds, to: host) }
    return (size, frames.sorted { $0.minX < $1.minX })
  }

  @Test(arguments: [false, true]) func everyButtonFitsAndThePillStaysPut(held: Bool) throws {
    let studio = Studio(root: temporaryFolder())
    studio.widgetHovered = true
    if held { studio.shelf = Shelf(text: "Why is this bar so low?") }
    // Without an add-on there is no round button, and the panel is as it always was.
    let plain = try buttons(studio), icons = plain.frames.count
    #expect(icons == (held ? 4 : 3) && plain.panel.width == (held ? 380 : 260))
    let all: [AddOn] = [.example, .second, .third]
    for count in 1...all.count {
      studio.addOns = Array(all.prefix(count))
      let shown = try buttons(studio)
      #expect(shown.frames.count == icons + count, "\(count)")
      #expect(count > 1 || shown.panel == plain.panel)
      for frame in shown.frames {
        #expect(frame.minX >= 0 && frame.maxX <= shown.panel.width, "\(count): \(frame)")
      }
      let grown = (shown.panel.width - plain.panel.width) / 2
      for (before, after) in zip(plain.frames, shown.frames) {
        #expect(abs(after.minX - grown - before.minX) < 1, "\(count)")
      }
      // Round, all one size, side by side with one gap, after the pill.
      let round = shown.frames.suffix(count)
      #expect(round.allSatisfy { $0.size == NSSize(width: 36, height: 36) })
      for (left, right) in zip(round, round.dropFirst()) {
        #expect(abs(right.minX - left.maxX - AddOnCircle.gap) < 1)
      }
    }
  }

  @Test func theWidgetFollowsTheListAndAClickOpensThatOne() async throws {
    try bundle("Example")
    try bundle("Second")
    let system = FakeSystem(), addOns = addOns(system)
    let studio = Studio(root: temporaryFolder())
    studio.follow(addOns)
    #expect(studio.addOns.isEmpty)
    await addOns.start()
    #expect(studio.addOns == addOns.list && studio.addOns.map(\.name) == ["Example", "Second"])
    studio.widgetHovered = true
    studio.openFromWidget(studio.addOns[1])
    #expect(!studio.widgetHovered && studio.phase == .idle)
    try await until { system.opened.count == 3 }
    #expect(system.opened.last?.app.path == addOns.list[1].app.path)
    #expect(system.opened.last?.new == false)
  }
}
