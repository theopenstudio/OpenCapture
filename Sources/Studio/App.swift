import AVFoundation
import AppKit
import DictationCore
import SwiftUI

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate,
  NSMenuDelegate, NSPopoverDelegate
{
  let studio: Studio
  let usage = UsageMonitor()
  private(set) lazy var addOns = AddOns(root: studio.root)
  init(studio: Studio) {
    self.studio = studio
    super.init()
  }
  var item: NSStatusItem!, window: NSWindow!, hud: NSPanel!
  private var dockFrame: NSRect?
  var statusMenu: NSMenu?
  private var cameraShelf: CameraShelf?
  private var demoBar: DemoBar?
  private var faceBubble: FaceBubble?
  private let recordingGlow = RecordingGlow(), areaLayer = AreaLayer(), areaSwitch = AreaSwitch()
  var tourLayer: TourLayer?
  private var tray: NSPopover?
  private(set) var newsWindow: WhatsNewWindow?
  /// The window was asked for during the tour. What is new waits until the app comes back.
  private var newsWaits = false
  /// Who had the keyboard when the tray opened.
  private var previousApp: NSRunningApplication?
  private var outsideClicks: Any?
  static let snapTag = 72, speechTag = 73
  static let iconTip = "OpenCapture: everything you captured, newest first"
  static let menuTips = [
    UpdateWords.menu: UpdateWords.tip,
    "Open OpenCapture": "Open the OpenCapture window",
    "Speech": "Dictate hands-free, or finish and insert the words",
    "Screen": "Record the display the pointer is on, or finish the video",
    "Take a Picture…": "Of an area, a window or the whole screen",
    "Paste Back": "Paste the waiting prompt, or the last thing you said",
    "Bring Back Last Prompt": "Hold the last prompt again, to edit or paste it",
    "Show Snaps in Finder": "Open the folder your snaps are in",
    "Give Feedback…": "Leave an idea or a problem",
    WhatsNew.menu: "What changed in recent versions",
    "Settings…": "Shortcuts, permissions and everything else",
    "Undo Last Paste": "Take the last pasted words out again",
    "Quit OpenCapture": "Shortcuts stop working until you open it again",
  ]
  func makeStatusMenu() -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for (name, action, key) in [
      (UpdateWords.menu, #selector(restartToUpdate), ""),
      ("Open OpenCapture", #selector(openStudio), ""),
      ("Speech", #selector(toggle), ""),
      ("Screen", #selector(recordScreen), ""),
      ("Take a Picture…", #selector(snap), ""),
      ("Paste Back", #selector(recall), ""),
      ("Bring Back Last Prompt", #selector(bringBack), ""),
      ("Show Snaps in Finder", #selector(showSnaps), ""),
      ("Give Feedback…", #selector(giveFeedback), ""),
      ("Settings…", #selector(settings), ""),
      (WhatsNew.menu, #selector(whatsNew), ""),
      ("Undo Last Paste", #selector(undoLastPaste), ""),
      ("Quit OpenCapture", #selector(quit), "q"),
    ] {
      let entry = NSMenuItem(title: name, action: action, keyEquivalent: key)
      entry.target = self
      entry.toolTip = Self.menuTips[name]
      menu.addItem(entry)
    }
    menu.item(withTitle: "Speech")?.tag = Self.speechTag
    menu.item(withTitle: "Screen")?.tag = Self.snapTag
    menu.item(withTitle: UpdateWords.menu)?.isHidden = true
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
    more.toolTip = "Open every dictation"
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
  func menuNeedsUpdate(_ menu: NSMenu) {
    refreshRecents(in: menu)
    menu.item(withTitle: UpdateWords.menu)?.isHidden = studio.offersUpdate == nil
  }
  func menuWillOpen(_ menu: NSMenu) { usage.menu(open: true) }
  func menuDidClose(_ menu: NSMenu) { usage.menu(open: false) }
  /// The icon and the menu follow what the app is doing.
  func updateStatus() {
    let speaking = studio.phase == .recording || studio.phase == .paused
    // A part of a recording ends with the eyes in the pill. Finish is for all of it.
    let filming = studio.snapState == .filming && !speaking
    if let item {
      // While a video is recording the icon is there to stop it, even if it is usually hidden.
      let visible = studio.showsMenuIcon || filming
      if item.isVisible != visible { item.isVisible = visible }
      let hearing = studio.phase == .recording && !studio.cancelling
      item.button?.image =
        filming || hearing
        ? NSImage(
          systemSymbolName: filming ? "stop.circle.fill" : "waveform.circle.fill",
          accessibilityDescription: filming ? "Finish video" : BrandMark.name) : Mark.menuIcon
      item.button?.toolTip = filming ? "Finish the video" : Self.iconTip
    }
    statusMenu?.item(withTag: Self.snapTag)?.title =
      filming ? "Finish Video" : !speaking ? "Screen" : studio.eyesOpen ? "Finish Recording" : "Add the Screen"
    statusMenu?.item(withTag: Self.speechTag)?.title = speaking ? "Finish Speech" : "Speech"
    statusMenu?.item(withTitle: "Paste Back")?.isEnabled =
      studio.shelf != nil || !studio.library.entries.isEmpty
    statusMenu?.item(withTitle: "Bring Back Last Prompt")?.isHidden = studio.pastedShelf == nil
    statusMenu?.item(withTitle: "Undo Last Paste")?.isHidden = studio.remaining == 0
    // The snap shortcut works with the tray open. It should not be in the way.
    if studio.snapState == .picking { closeTray(back: true) }
  }
  enum StatusClick: Equatable { case tray, menu, finishVideo }
  static func click(secondary: Bool, filming: Bool) -> StatusClick {
    secondary ? .menu : filming ? .finishVideo : .tray
  }
  @objc func statusClicked() {
    let event = NSApp.currentEvent
    let secondary =
      event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
    switch Self.click(secondary: secondary, filming: studio.snapState == .filming && studio.phase == .idle) {
    case .menu: showStatusMenu()
    case .finishVideo: studio.finishSnap()
    case .tray: tray?.isShown == true ? closeTray(back: true) : openTray()
    }
  }
  private func showStatusMenu() {
    closeTray(back: true)
    // Set only for this click, so a left click stays the tray's.
    item.menu = statusMenu
    item.button?.performClick(nil)
    item.menu = nil
  }
  private func openTray() {
    guard let button = item.button else { return }
    stopWatchingClicks()
    studio.snaps.reload()
    let front = NSWorkspace.shared.frontmostApplication
    previousApp = front?.processIdentifier == getpid() ? nil : front
    let popover = NSPopover()
    popover.behavior = .transient
    popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    popover.appearance = NSAppearance(named: .darkAqua)
    popover.delegate = self
    let view = TrayView(s: studio, usage: usage, addOns: addOns) { [weak self] back in
      self?.closeTray(back: back)
    }
      .fixedSize()
      .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak popover] size in
        popover?.contentSize = size
      }
    // Buttons answer the first click, although OpenCapture is not the app in front.
    let host = WidgetHost(rootView: view)
    host.sizingOptions = []
    host.frame.size = NSHostingView(rootView: view).fittingSize
    let controller = NSViewController()
    controller.view = host
    popover.contentViewController = controller
    popover.contentSize = host.frame.size
    tray = popover
    usage.menu(open: true)
    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    // A transient popover misses clicks in other apps while ours is not the active one.
    outsideClicks = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        // The keyboard goes where they clicked, not where it was.
        self?.previousApp = nil
        self?.closeTray(back: false)
      }
    }
  }
  /// `back` returns the keyboard to the app that had it, if clicking the tray took it.
  private func closeTray(back: Bool) {
    guard let tray, tray.isShown else { return }
    if !back { previousApp = nil }
    tray.performClose(nil)
    if back, NSApp.isActive, window?.isKeyWindow != true { previousApp?.activate() }
  }
  private func stopWatchingClicks() {
    if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
    outsideClicks = nil
  }
  func popoverDidClose(_ notification: Notification) {
    // One that was still fading out when the next opened is not ours to tidy.
    guard notification.object as? NSPopover === tray else { return }
    stopWatchingClicks()
    tray = nil
    usage.menu(open: false)
    // Esc closes it without asking us. Do not keep the keyboard with no window to type in.
    DispatchQueue.main.async { [weak self] in
      if NSApp.isActive, NSApp.keyWindow == nil { self?.previousApp?.activate() }
    }
  }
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
    item.button?.image = Mark.menuIcon
    item.button?.toolTip = Self.iconTip
    let menu = makeStatusMenu()
    statusMenu = menu
    item.button?.target = self
    item.button?.action = #selector(statusClicked)
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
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
    window = StudioWindow(studio: studio)
    window.delegate = self
    window.center()
    window.setFrameAutosaveName("OpenSpeechStudio")
    let dock = DockPanel(
      contentRect: NSRect(x: 0, y: 0, width: 340, height: 60),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    dock.menuForRightClick = { [weak self] in self?.studio.widgetMenu() }
    hud = dock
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
    studio.noteHasKeyboard = { [weak self] in self?.hud.isKeyWindow ?? false }
    studio.noteAsideHasKeyboard = { [weak self] in
      self?.noteShown == true && self?.notePanel.isKeyWindow == true
    }
    studio.releaseNoteKeyboard = { [weak self] in self?.releaseNoteKeyboard() ?? false }
    studio.onDockCheck = { [weak self] in self?.followDock() }
    studio.onMenu = { [weak self] in self?.updateStatus() }
    studio.snapPicker = SnapPicker()
    let film = SnapFilm()
    film.microphone = { [weak studio] in studio?.library.preferences.microphone?.id }
    studio.snapFilm = film
    studio.watchClicks = { tell in
      let monitor = NSEvent.addGlobalMonitorForEvents(
        matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
      ) { tell(NSEvent.mouseLocation, $0.buttonNumber) }
      return { monitor.map(NSEvent.removeMonitor) }
    }
    let faceCamera = FaceCamera()
    faceCamera.chosen = { [weak studio] in studio?.library.preferences.camera?.id }
    studio.faceSource = faceCamera
    let bubble = FaceBubble()
    faceBubble = bubble
    studio.onFace = { bubble.show($0) }
    studio.areaLayer = areaLayer
    studio.onAreaSwitch = { [weak self] in self?.areaSwitch.show($0) }
    areaSwitch.onSwitch = { [weak studio] in studio?.switchArea() }
    studio.onGlow = { [weak self] in self?.recordingGlow.show($0) }
    studio.snapPicture = SnapCapture.picture
    setUpDemos()
    studio.ownWindows = { [weak self] in
      guard let self else { return [] }
      var windows = [self.hud.captureID].compactMap(\.self) + (self.cameraShelf?.windows ?? [])
      if self.noteShown, let note = self.notePanel.captureID { windows.append(note) }
      windows += self.demoBar?.windows ?? []
      windows += self.faceBubble?.windows ?? []
      windows += self.recordingGlow.windows + self.areaLayer.windows + self.areaSwitch.windows
      windows += self.studio.highlight.hint.windows
      if let tip = Tips.shared.window { windows.append(tip) }
      if let tray = self.tray?.contentViewController?.view.window?.captureID {
        windows.append(tray)
      }
      return windows
    }
    // Over the widget the pointer is choosing something, not circling it.
    studio.trail.isOurs = { [weak self] in
      guard let self else { return false }
      if self.noteShown, self.notePanel.frame.contains($0) { return true }
      guard self.hud.isVisible, self.hud.frame.contains($0) else { return false }
      return self.studio.recordingLocked || self.studio.snapState == .filming
    }
    studio.highlight.hint.isOurs = { [weak self] in
      if self?.noteShown == true, self?.notePanel.frame.contains($0) == true { return true }
      guard let hud = self?.hud, hud.isVisible else { return false }
      return hud.frame.contains($0)
    }
    studio.trail.opened = { [weak film] in film?.windowsChanged() }
    ScreenContent.line = { [weak studio] in
      guard let studio, studio.phase == .idle else { return [] }
      return Set(studio.trail.windows)
    }
    let returning = studio.defaults.bool(forKey: "hasOpenedStudio")
    studio.launch()
    studio.onWhatsNew = { [weak self] in self?.showNews($0, news: $1) }
    // Before anything marks this as someone who has been here.
    studio.beginWhatsNew(returning: returning)
    ScreenContent.shared.changed = { [weak film] in film?.windowsChanged() }
    ScreenContent.shared.follow { [weak studio] in studio?.screenAllowed() == true }
    cameraShelf = CameraShelf(studio: studio)
    // After the other windows, so it adds its own to what snaps leave out.
    tourLayer = TourLayer(
      studio, bar: { [weak self] in self?.hud },
      icon: { [weak self] in
        guard let item = self?.item, item.isVisible else { return nil }
        return item.button?.window?.frame
      },
      stepAside: { [weak self] in
        self?.closeTray(back: false)
        self?.window.orderOut(nil)
      },
      activate: { NSApp.activate(ignoringOtherApps: true) })
    studio.startSetup(returning: returning)
    studio.beginUpdates()
    studio.addOns = addOns
    Task { await addOns.start() }
    item.isVisible = studio.showsMenuIcon
    presentHUD(true)
    NotificationCenter.default.addObserver(
      self, selector: #selector(reposition),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(reposition), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
    if studio.setup != nil || !studio.touring && (!returning || !studio.access || !studio.mic) {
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
  private func setUpDemos() {
    let bar = DemoBar(studio: studio)
    demoBar = bar
    let film = SnapFilm()
    film.showsWidget = true
    studio.demoFilm = film
    studio.demoDisplay = {
      NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        ?? NSScreen.main
    }
    studio.onDemo = { screen in
      if let screen { bar.show(on: screen) } else { bar.hide() }
      return bar.windows
    }
    studio.onStepAside = { [weak self] in
      guard let window = self?.window, window.isVisible else { return }
      window.orderOut(nil)
      // The keyboard goes back to the app behind it, which still owns the menu bar.
      if let app = NSWorkspace.shared.menuBarOwningApplication,
        app.processIdentifier != getpid()
      {
        app.activate()
      }
    }
  }
  @objc func reposition() { presentHUD(true) }
  /// macOS sends no notification when the Dock changes display or size.
  func followDock() {
    if Dock.frame() != dockFrame { reposition() }
  }
  func presentHUD(_ visible: Bool) {
    presentPill()
    presentNote()
  }
  private func presentPill() {
    // Out of the way while the person chooses what to snap.
    if studio.snapState == .picking { return hud.orderOut(nil) }
    let size = WidgetSize.of(studio)
    // In the tour the bar stays on its display, where the spotlight can find it.
    let screen =
      tourLayer?.screen
      ?? NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
      ?? NSScreen.main
    defer { if tourLayer?.screen != nil { tourLayer?.follow() } }
    if let screen {
      dockFrame = Dock.frame()
      hud.setFrame(
        WidgetPlace.frame(
          size, screen: screen.frame, visible: screen.visibleFrame, dock: dockFrame), display: true)
    }
    let typing = studio.asking && !studio.cancelling || studio.adding
      || WidgetSize.shows(studio) == .note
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
  /// The feedback box while the pill is busy: a panel of its own, just above the pill.
  private(set) lazy var notePanel: DockPanel = {
    let panel = DockPanel(
      contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isFloatingPanel = true
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.becomesKeyOnlyIfNeeded = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    panel.takesTyping = true
    return panel
  }()
  private(set) var noteShown = false
  private func presentNote() {
    // Not over the picker. It comes up as soon as that is done.
    guard studio.noting, studio.noteAside, studio.snapState != .picking else {
      guard noteShown else { return }
      noteShown = false
      notePanel.orderOut(nil)
      notePanel.contentView = nil
      return
    }
    let size = NoteBox.size(studio.noteDraft), pill = hud.frame
    var frame = NSRect(
      x: (pill.midX - size.width / 2).rounded(), y: pill.maxY + 4, width: size.width,
      height: size.height)
    let under = NSPoint(x: pill.midX, y: pill.minY)
    if let screen = NSScreen.screens.first(where: { $0.frame.contains(under) }) {
      frame.origin.y = min(frame.origin.y, screen.visibleFrame.maxY - size.height)
    }
    if !noteShown {
      noteShown = true
      notePanel.contentView = WidgetHost(rootView: NoteAside(s: studio))
    }
    notePanel.setFrame(frame, display: true)
    notePanel.orderFrontRegardless()
    if studio.noteWantsKeyboard {
      studio.noteWantsKeyboard = false
      notePanel.makeKey()
    }
  }
  /// Before words go into the app in front, the box lets go of the keyboard. It stays on screen,
  /// and a click on it types into it again.
  private func releaseNoteKeyboard() -> Bool {
    var panels = [DockPanel]()
    if noteShown { panels.append(notePanel) }
    if studio.noting, !studio.noteAside, let pill = hud as? DockPanel { panels.append(pill) }
    var had = false
    for panel in panels where panel.isKeyWindow {
      had = true
      panel.takesTyping = false
      // Ordering out hands the keyboard back to the app in front.
      panel.orderOut(nil)
      panel.orderFrontRegardless()
      panel.takesTyping = true
    }
    return had
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  @objc func openStudio() {
    if studio.touring { newsWaits = true }
    // Asking for the window ends the tour, which would cover it.
    if studio.tour != nil { studio.endTour() }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    // After the window, so what is new is in front of it.
    DispatchQueue.main.async { [weak self] in self?.cameForward() }
  }
  func applicationDidBecomeActive(_ notification: Notification) {
    // A click in the menu bar panel is for the panel, not for reading.
    DispatchQueue.main.async { [weak self] in
      if self?.tray?.isShown != true { self?.cameForward() }
    }
  }
  func applicationDidResignActive(_ notification: Notification) { newsWaits = false }
  private func cameForward() {
    if NSApp.isActive, !newsWaits { studio.showNewsIfDue() }
  }
  private func showNews(_ releases: [Release], news: Bool) {
    newsWindow?.close()
    let next = WhatsNewWindow(studio: studio, releases: releases, news: news)
    next.center()
    newsWindow = next
    // Somebody asked for it from the menu bar, so it comes forward.
    if !news { NSApp.activate(ignoringOtherApps: true) }
    next.makeKeyAndOrderFront(nil)
  }
  @objc func whatsNew() { studio.showWhatsNew() }
  @objc func bringBack() { studio.bringBack() }
  /// While filming this item reads Finish Video.
  @objc func recordScreen() { studio.record() }
  @objc func snap() { studio.snap() }
  @objc func showSnaps() { studio.revealSnap(nil) }
  @objc func undoLastPaste() { studio.undo() }
  @objc func copyRecent(_ sender: NSMenuItem) {
    if let id = sender.representedObject as? UUID { studio.copy(id) }
  }
  @objc func history() {
    studio.page = .history
    openStudio()
  }
  @objc func giveFeedback() { studio.openNote() }
  @objc func settings() {
    studio.page = .settings
    openStudio()
  }
  @objc func toggle() { studio.act(.toggle) }
  @objc func recall() { studio.act(.recall) }
  @objc func restartToUpdate() { studio.restartToUpdate() }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    openStudio()
    return true
  }
  /// In full screen macOS would keep our empty toolbar over the search bar.
  func window(
    _ window: NSWindow, willUseFullScreenPresentationOptions options: NSApplication.PresentationOptions = []
  ) -> NSApplication.PresentationOptions { options.union([.fullScreen, .autoHideMenuBar, .autoHideToolbar]) }
  func windowWillClose(_ notification: Notification) {
    studio.stopLearning()
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    addOns.stop()
    Task {
      await studio.shutdown()
      // Files still on their way to the Trash get there.
      await studio.snaps.moved()
      await studio.updates.finish()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
}
@main struct OpenCaptureMain {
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
