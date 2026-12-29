import CoreGraphics

/// The guided tour, as rules: which steps there are, what finishes each one, and when it goes on
/// or ends by itself. No views and no windows, so all of it is tested without a display.
public enum TourStep: String, CaseIterable, Sendable {
  case talk, bar, snap, show, paste, ready
}

/// A permission a step cannot do without.
public enum TourNeed: String, Sendable {
  case microphone = "Microphone", accessibility = "Accessibility", screen = "Screen Recording"
  public var reason: String {
    switch self {
    case .microphone: "OpenCapture needs the microphone to hear you."
    case .accessibility: "Accessibility lets OpenCapture notice your shortcuts."
    case .screen: "Screen Recording lets OpenCapture picture what you point at."
    }
  }
}

/// What this Mac has allowed, and which shortcuts are set.
public struct TourFacts: Equatable, Sendable {
  public var microphone, accessibility, screen: Bool
  public var highlightKey, snapKey, pasteKey: Bool
  public init(
    microphone: Bool = true, accessibility: Bool = true, screen: Bool = true,
    highlightKey: Bool = true, snapKey: Bool = true, pasteKey: Bool = true
  ) {
    (self.microphone, self.accessibility, self.screen) = (microphone, accessibility, screen)
    (self.highlightKey, self.snapKey, self.pasteKey) = (highlightKey, snapKey, pasteKey)
  }
}

extension TourStep {
  func exists(_ facts: TourFacts) -> Bool {
    switch self {
    case .snap: facts.snapKey
    case .show: facts.highlightKey
    case .paste: facts.pasteKey
    case .talk, .bar, .ready: true
    }
  }
  /// The first one that is still missing.
  public func need(_ facts: TourFacts) -> TourNeed? {
    let wanted: [TourNeed] =
      switch self {
      case .talk, .bar: [.microphone, .accessibility]
      case .snap: [.accessibility, .screen]
      case .show: [.microphone, .accessibility, .screen]
      case .paste: [.accessibility]
      case .ready: []
      }
    return wanted.first {
      switch $0 {
      case .microphone: !facts.microphone
      case .accessibility: !facts.accessibility
      case .screen: !facts.screen
      }
    }
  }
}

/// Something the person did.
public enum TourEvent: Equatable, Sendable {
  /// A practice take became words. Hands-free is how the bar starts one.
  case spoke(handsFree: Bool, pictures: Int)
  case snapped
  case pasted
}

public enum TourChange: Equatable, Sendable {
  case moved(TourStep)
  case ended
}

/// Where the spotlight is.
public enum TourTarget: Equatable, Sendable {
  case textBox, picture, bar, menuIcon
}

public struct Tour: Equatable, Sendable {
  public static let settle = 1.2, look = 2.6, offersAfter = 60.0, givesUp = 180.0, closes = 8.0
  public let steps: [TourStep]
  public private(set) var place = 0
  private var workedAt: Double?
  /// The last time something happened.
  private var since: Double
  /// Skip is shown more clearly.
  public private(set) var offersSkip = false

  /// `saved` is the step macOS closed the app on.
  public init(_ facts: TourFacts, at now: Double, from saved: TourStep? = nil) {
    steps = TourStep.allCases.filter { $0.exists(facts) }
    since = now
    if let saved, let order = TourStep.allCases.firstIndex(of: saved) {
      let later = TourStep.allCases[order...]
      place = steps.firstIndex { later.contains($0) } ?? 0
    }
  }
  public var step: TourStep { steps[place] }
  public var worked: Bool { workedAt != nil }
  public var target: TourTarget {
    switch step {
    case .talk, .paste: .textBox
    case .bar: .bar
    // Then to the result, so the person sees where it went.
    case .snap: worked ? .bar : .picture
    case .show: .picture
    case .ready: .menuIcon
    }
  }
  public mutating func activity(at now: Double) {
    since = now
    offersSkip = false
  }
  /// True when this finished the step.
  public mutating func handle(_ event: TourEvent, at now: Double) -> Bool {
    activity(at: now)
    guard !worked else { return false }
    let done =
      switch (step, event) {
      case (.talk, .spoke): true
      case (.bar, .spoke(let handsFree, _)): handsFree
      case (.show, .spoke(_, let pictures)): pictures > 0
      case (.snap, .snapped), (.paste, .pasted): true
      default: false
      }
    if done { workedAt = now }
    return done
  }
  public mutating func skip(at now: Double) -> TourChange {
    guard place + 1 < steps.count else { return .ended }
    place += 1
    workedAt = nil
    activity(at: now)
    return .moved(step)
  }
  /// `busy` while something is being recorded, picked or worked on.
  public mutating func tick(at now: Double, busy: Bool) -> TourChange? {
    if step == .ready { return now - since >= Self.closes ? .ended : nil }
    if busy {
      activity(at: now)
      return nil
    }
    if let workedAt {
      let wait = step == .snap ? Self.look : Self.settle
      return now - workedAt >= wait - 0.001 ? skip(at: now) : nil
    }
    if now - since >= Self.givesUp { return .ended }
    offersSkip = now - since >= Self.offersAfter
    return nil
  }
}

/// What happens when the app opens.
public enum TourLaunch: Equatable, Sendable {
  case nothing, permissions, ask
  case resume(TourStep)
  /// `setupDone` and `savedSetup` belong to the permissions page. `returning` has opened the app before.
  public static func decide(
    returning: Bool, setupDone: Bool, savedSetup: String?, tourDone: Bool, savedStep: String?
  ) -> TourLaunch {
    if let step = savedStep.flatMap(TourStep.init) { return .resume(step) }
    if tourDone { return .nothing }
    if !setupDone, savedSetup == "permissions" { return .permissions }
    return returning ? .ask : .permissions
  }
}

/// The practice window: its size and where its parts are, counted from its top left.
public enum TourWindow {
  public static let size = CGSize(width: 520, height: 400)
  public static let picture = CGRect(x: 20, y: 56, width: 480, height: 184)
  public static let textBox = CGRect(x: 20, y: 256, width: 480, height: 124)
  /// In the middle, a little high, so the card fits above the bar. `screen` counts from the bottom.
  public static func frame(in screen: CGRect) -> CGRect {
    let y = min(screen.midY - size.height / 2 + 44, screen.maxY - size.height - 8)
    return CGRect(
      x: (screen.midX - size.width / 2).rounded(), y: max(screen.minY, y).rounded(),
      width: size.width, height: size.height)
  }
  /// A part on the screen.
  public static func place(_ part: CGRect, in window: CGRect) -> CGRect {
    CGRect(
      x: window.minX + part.minX, y: window.maxY - part.maxY, width: part.width, height: part.height)
  }
}

/// Where the card goes: next to the hole and over nothing that matters. y goes up.
public enum TourPlace {
  public static let gap: CGFloat = 18, edge: CGFloat = 12
  public static func card(_ size: CGSize, hole: CGRect?, avoid: [CGRect], screen: CGRect) -> CGRect {
    let room = screen.insetBy(dx: edge, dy: edge)
    func inside(_ x: CGFloat, _ y: CGFloat) -> CGRect {
      CGRect(
        x: max(room.minX, min(x, room.maxX - size.width)),
        y: max(room.minY, min(y, room.maxY - size.height)),
        width: size.width, height: size.height)
    }
    guard let hole else {
      return inside(screen.midX - size.width / 2, screen.midY - size.height / 2)
    }
    let taken = avoid + [hole]
    // Beside what the hole is part of, when it is part of something.
    let around = avoid.filter { $0.contains(hole) }.reduce(hole) { $0.union($1) }
    let candidates = [
      inside(hole.midX - size.width / 2, hole.maxY + gap),
      inside(around.maxX + gap, hole.midY - size.height / 2),
      inside(around.minX - gap - size.width, hole.midY - size.height / 2),
      inside(hole.midX - size.width / 2, hole.minY - gap - size.height),
      inside(around.midX - size.width / 2, around.minY - gap - size.height),
      inside(around.midX - size.width / 2, around.maxY + gap),
    ]
    return candidates.first { frame in !taken.contains { $0.intersects(frame) } }
      ?? inside(room.maxX - size.width, room.minY)
  }
}

/// One moment of "Show me". A drawing: nothing is pressed, recorded or heard.
public struct TourDemo: Equatable, Sendable {
  /// The keys of the step are down, and the highlight key with them.
  public var keys = false, highlight = false
  /// Where the drawn pointer is, from 0 to 1 across what the spotlight is on, from the top left.
  public var pointer: CGPoint?
  public var click = false
  /// How far the drawn drag and circle have come, from 0 to 1.
  public var drag = 0.0, circle = 0.0
  public var result = false

  public static func length(_ step: TourStep) -> Double {
    switch step {
    case .talk: 3.6
    case .bar: 4.4
    case .snap: 4.2
    case .show: 5
    case .paste: 2.8
    case .ready: 0
    }
  }
  private static func part(_ t: Double, _ from: Double, _ to: Double) -> Double {
    min(1, max(0, (t - from) / (to - from)))
  }
  private static func along(_ a: CGPoint, _ b: CGPoint, _ part: Double) -> CGPoint {
    // Slow at both ends, as a hand moves.
    let eased = part * part * (3 - 2 * part)
    return CGPoint(x: a.x + (b.x - a.x) * eased, y: a.y + (b.y - a.y) * eased)
  }
  public static func frame(_ step: TourStep, at t: Double) -> TourDemo {
    var d = TourDemo()
    switch step {
    case .talk:
      d.keys = t >= 0.5 && t < 2.6
      d.result = t >= 2.9
    case .bar:
      d.pointer = along(CGPoint(x: 1.6, y: -1.4), CGPoint(x: 0.5, y: 0.6), part(t, 0.2, 1.4))
      d.click = t >= 1.4 && t < 1.8 || t >= 3.1 && t < 3.5
      d.result = t >= 3.6
    case .snap:
      let from = CGPoint(x: 0.3, y: 0.12), to = CGPoint(x: 0.7, y: 0.88)
      d.keys = t >= 0.4 && t < 1.4
      if t >= 1.2 {
        d.pointer = t < 2 ? along(CGPoint(x: 0.9, y: 0.5), from, part(t, 1.2, 2)) : along(from, to, part(t, 2, 3.4))
      }
      d.drag = part(t, 2, 3.4)
      d.result = t >= 3.5
    case .show:
      d.keys = t >= 0.4 && t < 4.2
      d.highlight = t >= 1.2 && t < 4.2
      d.circle = part(t, 1.8, 3.8)
      if t >= 1.2 {
        let angle = d.circle * 2 * .pi - .pi / 2
        d.pointer = CGPoint(x: 0.5 + 0.17 * cos(angle), y: 0.5 + 0.42 * sin(angle))
      }
      d.result = t >= 4.3
    case .paste:
      d.keys = t >= 0.5 && t < 1.5
      d.result = t >= 1.7
    case .ready: break
    }
    return d
  }
  /// For Reduce Motion: the keys, then the end of the move, then the result.
  public static func still(_ step: TourStep, at t: Double) -> TourDemo {
    let length = length(step)
    let shown: Double =
      switch step {
      case .talk: t < length * 0.75 ? 1 : length
      case .bar: t < length * 0.75 ? 1.6 : length
      case .snap: t < length * 0.45 ? 1 : t < length * 0.8 ? 3.4 : length
      case .show: t < length * 0.45 ? 1.4 : t < length * 0.8 ? 3.9 : length
      case .paste: t < length * 0.6 ? 1 : length
      case .ready: 0
      }
    return frame(step, at: shown)
  }
}
