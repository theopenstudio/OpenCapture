import AVFoundation
import AppKit
import DictationCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate,
  NSMenuDelegate
{
  let studio: Studio
  let usage = UsageMonitor()
  init(studio: Studio) {
    self.studio = studio
    super.init()
  }
  var item: NSStatusItem!, window: NSWindow!, hud: NSPanel!
  private var dockFrame: NSRect?
  func makeStatusMenu() -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for (name, action, key) in [
      ("Open OpenSpeech", #selector(openStudio), ""),
      ("Start / finish dictation", #selector(toggle), ""),
      ("Paste Back", #selector(recall), ""),
      ("Bring Back Last Prompt", #selector(bringBack), ""),
      ("Settings…", #selector(settings), ""),
      ("Undo Last Paste", #selector(undoLastPaste), ""),
      ("Quit OpenSpeech", #selector(quit), "q"),
    ] {
      let entry = NSMenuItem(title: name, action: action, keyEquivalent: key)
      entry.target = self
      menu.addItem(entry)
    }
    menu.item(withTitle: "Undo Last Paste")?.isHidden = true
    menu.item(withTitle: "Bring Back Last Prompt")?.isHidden = true
    return menu
  }
  static let recentTag = 71
  /// Rebuilds the last three dictations below Paste Back. A click copies one.
  func refreshRecents(in menu: NSMenu) {
    for old in menu.items where old.tag == Self.recentTag { menu.removeItem(old) }
    let recent = studio.library.entries.prefix(3)
    let paste = menu.indexOfItem(withTitle: "Paste Back")
    guard !recent.isEmpty, paste >= 0 else { return }
    let rows = recent.map { entry in
      let words = entry.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      let row = NSMenuItem(
        title: words.count > 44 ? words.prefix(43) + "…" : words,
        action: #selector(copyRecent), keyEquivalent: "")
      row.toolTip = entry.text.count > 1200 ? entry.text.prefix(1200) + "…" : entry.text
      row.representedObject = entry.id
      return row
    }
    let more = NSMenuItem(title: "See History…", action: #selector(history), keyEquivalent: "")
    let section =
      [.separator(), .sectionHeader(title: "Click to Copy")] + rows + [more, .separator()]
    for (offset, row) in section.enumerated() {
      row.tag = Self.recentTag
      if row.action != nil { row.target = self }
      menu.insertItem(row, at: paste + 1 + offset)
    }
  }
  func addUsageMeter(to menu: NSMenu) {
    let view = NSHostingView(rootView: UsageMeterView(monitor: usage))
    view.frame.size = view.fittingSize
    let entry = NSMenuItem()
    entry.view = view
    menu.addItem(.separator())
    menu.addItem(entry)
    menu.delegate = self
  }
  func menuNeedsUpdate(_ menu: NSMenu) { refreshRecents(in: menu) }
  func menuWillOpen(_ menu: NSMenu) { usage.menu(open: true) }
  func menuDidClose(_ menu: NSMenu) { usage.menu(open: false) }
  func applicationDidFinishLaunching(_ note: Notification) {
    guard hud == nil else { return }
    if let id = Bundle.main.bundleIdentifier,
      let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: {
        $0.processIdentifier != getpid() && !$0.isTerminated
      })
    {
      other.activate(options: [])
      NSApp.terminate(nil)
      return
    }
    NSApp.setActivationPolicy(.accessory)
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = NSImage(
      systemSymbolName: "waveform", accessibilityDescription: "OpenSpeech")
    let menu = makeStatusMenu()
    item.menu = menu
    let mainMenu = NSMenu()
    let appItem = NSMenuItem()
    let editItem = NSMenuItem()
    mainMenu.addItem(appItem)
    mainMenu.setSubmenu((menu.copy() as! NSMenu), for: appItem)
    addUsageMeter(to: menu)
    usage.start()
    let edit = NSMenu(title: "Edit")
    for (name, action, key) in [
      ("Undo", "undo:", "z"), ("Cut", "cut:", "x"), ("Copy", "copy:", "c"),
      ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a"),
    ] { edit.addItem(withTitle: name, action: NSSelectorFromString(action), keyEquivalent: key) }
    mainMenu.addItem(editItem)
    mainMenu.setSubmenu(edit, for: editItem)
    let windowMenu = NSMenu(title: "Window")
    windowMenu.addItem(
      withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let windowItem = NSMenuItem()
    mainMenu.addItem(windowItem)
    mainMenu.setSubmenu(windowMenu, for: windowItem)
    NSApp.mainMenu = mainMenu
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 930, height: 650),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    window.title = "OpenSpeech"
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.contentView = NSHostingView(rootView: StudioView(s: studio))
    window.center()
    window.setFrameAutosaveName("OpenSpeechStudio")
    hud = DockPanel(
      contentRect: NSRect(x: 0, y: 0, width: 340, height: 60),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    hud.isOpaque = false
    hud.backgroundColor = .clear
    hud.hasShadow = false
    hud.isFloatingPanel = true
    hud.level = .floating
    hud.hidesOnDeactivate = false
    hud.becomesKeyOnlyIfNeeded = true
    hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    hud.acceptsMouseMovedEvents = true
    let hosting = WidgetHost(rootView: Indicator(s: studio))
    hosting.onHover = { [weak self] hover in self?.studio.hoverWidget(hover) }
    hud.contentView = hosting
    studio.onOpenStudio = { [weak self] page in
      self?.studio.page = page
      self?.openStudio()
    }
    studio.onHUD = { [weak self] show in self?.presentHUD(show) }
    studio.onDockCheck = { [weak self] in self?.followDock() }
    studio.onMenu = { [weak self] in
      guard let self else { return }
      if self.item.isVisible != self.studio.showsMenuIcon { self.item.isVisible = self.studio.showsMenuIcon }
      self.item.button?.image = NSImage(
        systemSymbolName: self.studio.phase == .recording && !self.studio.cancelling
          ? "waveform.circle.fill" : "waveform",
        accessibilityDescription: "OpenSpeech")
      self.item.menu?.item(withTitle: "Paste Back")?.isEnabled =
        self.studio.shelf != nil || !self.studio.library.entries.isEmpty
      self.item.menu?.item(withTitle: "Bring Back Last Prompt")?.isHidden =
        self.studio.pastedShelf == nil
      if let undo = self.item.menu?.item(withTitle: "Undo Last Paste") {
        undo.isHidden = self.studio.remaining == 0
      }
    }
    studio.ownWindows = { [weak self] in
      self.map { [CGWindowID($0.hud.windowNumber)] } ?? []
    }
    let returning = studio.defaults.bool(forKey: "hasOpenedStudio")
    studio.launch()
    studio.startSetup(returning: returning)
    item.isVisible = studio.showsMenuIcon
    presentHUD(true)
    NotificationCenter.default.addObserver(
      self, selector: #selector(reposition),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(reposition), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
    if studio.setup != nil || !returning || !studio.access || !studio.mic {
      openStudio()
      UserDefaults.standard.set(true, forKey: "hasOpenedStudio")
    }
    let args = CommandLine.arguments
    if args.contains("--setup") {
      studio.page = .settings
      openStudio()
      let requestKeyboard = {
        self.studio.refreshPermissions()
        if !self.studio.access {
          self.studio.permissions("Accessibility")
        } else if !self.studio.keysReady {
          self.studio.permissions("Keyboard")
        }
      }
      if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
        AVCaptureDevice.requestAccess(for: .audio) { _ in
          DispatchQueue.main.async { requestKeyboard() }
        }
      } else {
        requestKeyboard()
      }
    }
    if let i = args.firstIndex(of: "--check-window"), args.count > i + 1 {
      let directory = URL(fileURLWithPath: args[i + 1])
      Task {
        while studio.warming { try? await Task.sleep(nanoseconds: 100_000_000) }
        openStudio()
        try? await Task.sleep(nanoseconds: 350_000_000)
        if let view = window.contentView,
          let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        {
          view.cacheDisplay(in: view.bounds, to: bitmap)
          try? bitmap.representation(using: .png, properties: [:])?.write(
            to: directory.appendingPathComponent("window.png"))
        }
        studio.refreshPermissions()
        try? Verification.write(
          [
            "models_ready": studio.ready, "mic": studio.mic, "accessibility": studio.access,
            "global_shortcuts": studio.keysReady, "message": studio.message,
            "window_visible": window.isVisible,
          ], directory.appendingPathComponent("launch.json"))
      }
    }
  }
  @objc func reposition() { presentHUD(true) }
  /// macOS sends no notification when the Dock changes display or size.
  func followDock() {
    if Dock.frame() != dockFrame { reposition() }
  }
  func presentHUD(_ visible: Bool) {
    let size: NSSize
    if studio.phase == .idle, studio.pasting {
      size = NSSize(width: 130, height: 42)
    } else if studio.showsShelf, let shelf = studio.shelf {
      size = ShelfBox.size(shelf)
    } else if studio.phase == .idle, studio.receipt.isEmpty, studio.previewText.isEmpty,
      studio.shelf != nil
    {
      size = NSSize(width: 190, height: 42)
    } else if studio.phase == .idle, studio.receipt == Studio.promptPasted {
      size = NSSize(width: 250, height: 42)
    } else if studio.phase == .idle, !studio.previewText.isEmpty {
      let lines = max(1, min(4, Int(ceil(Double(studio.previewText.count) / 43))))
      size = NSSize(width: 330, height: CGFloat(70 + lines * 17))
    } else if studio.phase == .idle, studio.receipt.isEmpty {
      size =
        studio.widgetHovered
        ? NSSize(width: 134, height: 40) : NSSize(width: 54, height: 20)
    } else if studio.phase == .idle && studio.receipt == "Pasted" {
      size = NSSize(width: 96, height: 40)
    } else if studio.cancelling {
      size = NSSize(width: 252, height: 42)
    } else if studio.asking {
      size = TransformBox.size(studio.ask)
    } else if studio.phase == .recording || studio.phase == .paused {
      size = NSSize(
        width: studio.agentTake
          ? (studio.recordingLocked ? 294 : 258) : studio.recordingLocked ? 244 : 181, height: 42)
    } else {
      // Long receipts, such as what to do next, need more room.
      let room = studio.phase == .idle ? max(240, CGFloat(studio.receipt.count) * 7 + 60) : 178
      size = NSSize(width: room, height: 42)
    }
    let screen =
      NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
      ?? NSScreen.main
    if let screen {
      dockFrame = Dock.frame()
      hud.setFrame(
        WidgetPlace.frame(
          size, screen: screen.frame, visible: screen.visibleFrame, dock: dockFrame), display: true)
    }
    let typing = studio.asking && !studio.cancelling
    // The shelf takes the keyboard only when its words are clicked.
    let editable = typing || studio.showsShelf
    if let panel = hud as? DockPanel, panel.takesTyping != editable {
      panel.takesTyping = editable
      // Ordering out hands the keyboard back to the app in front.
      if !editable { panel.orderOut(nil) }
      panel.orderFrontRegardless()
      if typing { panel.makeKey() }
      return
    }
    hud.orderFrontRegardless()
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  @objc func openStudio() {
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  @objc func bringBack() { studio.bringBack() }
  @objc func undoLastPaste() { studio.undo() }
  @objc func copyRecent(_ sender: NSMenuItem) {
    if let id = sender.representedObject as? UUID { studio.copy(id) }
  }
  @objc func history() {
    studio.page = .history
    openStudio()
  }
  @objc func settings() {
    studio.page = .settings
    openStudio()
  }
  @objc func toggle() { studio.act(.toggle) }
  @objc func recall() { studio.act(.recall) }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    openStudio()
    return true
  }
  func windowWillClose(_ notification: Notification) {
    studio.stopLearning()
    // Closing the window means "enough", unless OpenSpeech cannot work yet.
    if let step = studio.setup, step != .permissions { studio.endSetup() }
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    Task {
      await studio.shutdown()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}
@main struct OpenSpeechMain {
  @MainActor static func main() async {
    let args = Array(CommandLine.arguments.dropFirst())
    if args.first == "--verify-desktop" {
      do {
        try await DesktopCheck.run(args)
        exit(0)
      } catch {
        if args.count >= 4 {
          try? Verification.write(
            ["completed": false, "reason": error.localizedDescription],
            URL(fileURLWithPath: args[3]))
        }
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
      }
    }
    if args.first == "--compare-speech" {
      do {
        try await CohereComparison.run(args)
        exit(0)
      } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
      }
    }
    if args.first == "--benchmark" || args.first == "--verify-workflow" {
      do {
        try await Verification.run(args)
        exit(0)
      } catch {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        exit(1)
      }
    }
    let app = NSApplication.shared
    let delegate = AppDelegate(studio: Studio())
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
}
