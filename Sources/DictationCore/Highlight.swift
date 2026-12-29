import CoreGraphics

/// The key that highlights while it is held during a recording. Only modifiers, so holding it
/// types nothing.
public enum HighlightShortcut {
  /// ⇧
  public static let standard = BindingKey(4)
  /// The modifiers of the keys that start, lock and finish a recording. Those are down already
  /// while somebody holds them to talk.
  public static func recording(_ bindings: [Action: BindingKey]) -> Int {
    (bindings[.toggle]?.mods ?? 0) | (bindings[.lock]?.mods ?? 0)
  }
  public static func isFree(_ key: BindingKey, _ bindings: [Action: BindingKey]) -> Bool {
    key.key == nil && key.mods != 0 && key.mods & recording(bindings) == 0
  }
  /// The person's own key, or else ⇧, or the first modifier the recording keys leave free.
  public static func resolve(chosen: BindingKey?, bindings: [Action: BindingKey]) -> BindingKey? {
    ([chosen, standard].compactMap { $0 } + [1, 2, 8, 16].map { BindingKey($0) })
      .first { isFree($0, bindings) }
  }
}

/// Follows the highlight key. It only watches: every key still goes where it was going.
public struct HighlightHold {
  private var mods = 0, counts = false, spent = false
  public private(set) var isOn = false
  public init() {}
  /// Nil when nothing changed. `beside` are the modifiers held to talk. `keeps` is for a key that
  /// belongs to the recording itself, such as Space to go hands-free.
  public mutating func handle(
    _ event: KeyEvent, key: BindingKey?, beside: Int, recording: Bool, keeps: Bool = false
  ) -> Bool? {
    guard let key = key?.mods, key != 0 else { return reset() ? false : nil }
    let was = mods & key == key
    switch event {
    case .flags(let next):
      if next & key != key {
        (counts, spent) = (false, false)
      } else if !was {
        // Pressed before the recording it belongs to something else, such as ⌃⌥⌘D.
        counts = recording
      }
      mods = next
    // Typing and ⇧ with an arrow are for the app in front, until the key comes up.
    case .down: if was, !keeps { spent = true }
    // A click or a scroll goes to the app in front too, and highlighting goes on: people click
    // while they show something. Before a recording it is another app's shortcut.
    case .pointer: if was, !recording { spent = true }
    case .up: break
    }
    let on = counts && !spent && mods & ~(key | beside) == 0
    guard on != isOn else { return nil }
    isOn = on
    return on
  }
  /// Holding the keys to talk started a recording. A highlight key that went down before or
  /// together with them counts too. True when it is on now.
  public mutating func began(key: BindingKey?, beside: Int) -> Bool {
    guard let key = key?.mods, key != 0, mods & key == key, !spent, !isOn,
      mods & ~(key | beside) == 0
    else { return false }
    (counts, isOn) = (true, true)
    return true
  }
  /// True when it was on.
  public mutating func reset() -> Bool {
    let was = isOn
    self = HighlightHold()
    return was
  }
}

/// Two quick taps of the highlight key ask for a picture. A tap is clean: short, with nothing typed,
/// clicked or scrolled around it, and no other modifier but the ones held to talk. So a capital
/// letter, a ⇧click and ⇧ with an arrow never ask. Like the hold, it only watches.
public struct HighlightTaps {
  public static let press = 0.25, apart = 0.4
  private var mods = 0, down: Double?, tapped: Double?
  public init() {}
  /// True when this was the second tap. `beside` are the modifiers held to talk.
  public mutating func handle(
    _ event: KeyEvent, at time: Double, key: BindingKey?, beside: Int, recording: Bool
  ) -> Bool {
    switch event {
    case .flags(let next):
      let was = mods
      mods = next
      guard let key = key?.mods, key != 0, recording, next & ~(key | beside) == 0 else {
        spoil()
        return false
      }
      let held = was & key == key, holds = next & key == key
      if holds, !held {
        down = time
        if let first = tapped, time - first > Self.apart { tapped = nil }
      } else if held, !holds, let began = down {
        down = nil
        guard time - began <= Self.press else {
          tapped = nil
          return false
        }
        if tapped != nil {
          tapped = nil
          return true
        }
        tapped = time
      }
      return false
    // Typing, clicking and scrolling are for the app in front.
    case .down, .pointer: spoil()
    case .up: break
    }
    return false
  }
  private mutating func spoil() { (down, tapped) = (nil, nil) }
  public mutating func reset() { self = HighlightTaps() }
}

/// When the tray of captures opens over the small stack, and when it closes again.
public struct TrayHover {
  public static let opens = 0.15, closes = 0.3
  public private(set) var isOpen = false
  /// Clicked, so it stays until the next click.
  public private(set) var isPinned = false
  private var inside = false
  /// When to look again. Nil when nothing is waiting.
  public private(set) var due: Double?
  public init() {}
  public mutating func pointer(inside next: Bool, at now: Double) {
    guard next != inside else { return }
    inside = next
    if next { due = isOpen ? nil : now + Self.opens } else {
      due = isOpen && !isPinned ? now + Self.closes : nil
    }
  }
  public mutating func click() {
    isPinned.toggle()
    isOpen = isPinned
    due = nil
  }
  /// `held` while something is dragged out of it or chosen in it.
  public mutating func look(at now: Double, held: Bool) {
    guard let due, now >= due - 0.001 else { return }
    if inside {
      isOpen = true
      self.due = nil
    } else if held {
      self.due = now + Self.closes
    } else {
      isOpen = false
      self.due = nil
    }
  }
}

/// When the note about the highlight key shows: once the pointer clearly goes somewhere, until it
/// has been still for a moment.
public struct HighlightNote {
  public static let far: CGFloat = 40, rest = 1.5
  /// Less than this is a hand that rests on the mouse.
  private static let still: CGFloat = 3
  private var from: CGPoint?, last = CGPoint.zero, moved = 0.0
  public private(set) var shows = false
  public init() {}
  public mutating func see(_ point: CGPoint, at time: Double, wanted: Bool) -> Bool {
    guard wanted, var start = from else {
      self = HighlightNote()
      if wanted { (from, last, moved) = (point, point, time) }
      return false
    }
    // It counts as a new move from where the pointer rested.
    if time - moved >= Self.rest { (shows, start) = (false, last) }
    if hypot(point.x - last.x, point.y - last.y) >= Self.still { (last, moved) = (point, time) }
    if hypot(point.x - start.x, point.y - start.y) >= Self.far { shows = true }
    from = start
    return shows
  }
  /// A tip just below and to the right of the pointer, clear of the arrow and of what it points
  /// at. At the right or the foot of the display it goes to the other side. Always whole on the
  /// display. y goes up.
  public static func place(_ size: CGSize, pointer: CGPoint, screen: CGRect) -> CGRect {
    let edge: CGFloat = 4, right: CGFloat = 12, below: CGFloat = 18, beyond: CGFloat = 8
    var x = pointer.x + right, y = pointer.y - below - size.height
    if x + size.width > screen.maxX - edge { x = pointer.x - beyond - size.width }
    if y < screen.minY + edge { y = pointer.y + beyond }
    return CGRect(
      x: max(screen.minX + edge, min(x, screen.maxX - edge - size.width)),
      y: max(screen.minY + edge, min(y, screen.maxY - edge - size.height)),
      width: size.width, height: size.height)
  }
}
