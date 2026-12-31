import AppKit

/// A control of its own so even a recording with no glow can change source.
@MainActor final class AreaSwitch: NSObject {
  static let size: CGFloat = 24
  private(set) var panel: NSPanel?
  private let unseen: Bool
  var onSwitch: () -> Void = {}
  var windows: [CGWindowID] { [panel?.captureID].compactMap { $0 } }

  init(unseen: Bool = false) { self.unseen = unseen }

  static func place(on area: CGRect, visible: [CGRect]) -> CGRect? {
    let pieces = visible.map { area.intersection($0) }.filter { !$0.isNull && !$0.isEmpty }
    guard let piece = pieces.max(by: { ($0.maxY, $0.width) < ($1.maxY, $1.width) }),
      let screen = visible.first(where: { $0.contains(piece) })
    else { return nil }
    let x = min(screen.maxX - size, max(screen.minX, piece.maxX - size - 5))
    let y = min(screen.maxY - size, max(screen.minY, area.maxY - size / 2))
    return CGRect(x: x.rounded(), y: y.rounded(), width: size, height: size)
  }

  func show(_ frame: CGRect?) {
    guard let frame else {
      panel?.orderOut(nil)
      return
    }
    let panel = self.panel ?? make()
    self.panel = panel
    if panel.frame != frame { panel.setFrame(frame, display: false) }
    if !unseen, !panel.isVisible { panel.orderFrontRegardless() }
  }

  @objc private func pressed() { onSwitch() }

  private func make() -> NSPanel {
    let panel = AreaSwitchPanel(
      contentRect: CGRect(x: 0, y: 0, width: Self.size, height: Self.size),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue - 1)
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.canHide = false
    panel.animationBehavior = .none
    panel.sharingType = .none
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

    let button = AreaSwitchButton(frame: CGRect(origin: .zero, size: panel.frame.size))
    button.imagePosition = .imageOnly
    button.isBordered = false
    button.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
    button.contentTintColor = .white
    button.wantsLayer = true
    button.layer?.cornerRadius = Self.size / 2
    button.layer?.backgroundColor = NSColor(srgbRed: 0.17, green: 0.18, blue: 0.19, alpha: 1).cgColor
    button.layer?.borderWidth = 1
    button.layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
    button.toolTip = "Change recording area or window"
    button.setAccessibilityElement(true)
    button.setAccessibilityLabel("Change recording area or window")
    button.setAccessibilityHelp("Hides the current source and lets you select a new one while recording continues.")
    button.target = self
    button.action = #selector(pressed)
    panel.contentView = button
    return panel
  }
}

private final class AreaSwitchPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

private final class AreaSwitchButton: NSButton {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
}
