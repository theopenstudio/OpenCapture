import Foundation

/// What holding a record key does. Recording starts on the press. A tap leaves the video running, as
/// it always did. A hold ends it when the keys come up, unless Space locked it first.
public struct RecordHold {
  public enum Effect: Equatable, Sendable { case lock, finish, cancel }
  /// Letting go sooner is a tap. Pressing three keys and letting go takes most people up to a
  /// quarter of a second, and macOS repeats a key that is held after half a second at the
  /// soonest, so this sits between the two. It also leaves time for a first picture.
  public static let tap = 0.35
  private var chord: BindingKey?, began = 0.0
  /// Space or Escape, until they come up. Their repeats must not reach the app in front either.
  private var swallowed = Set<Int>()
  public init() {}
  /// The keys that are down now, while letting go of them still means something.
  public var held: BindingKey? { chord }

  /// A record key went down and Studio was told.
  public mutating func press(_ chord: BindingKey, at time: Double) {
    self.chord = chord
    began = time
  }
  /// True means the key was ours. The record key itself is swallowed by whoever saw it go down.
  public mutating func handle(_ event: KeyEvent, at time: Double, cancel: BindingKey = .escape)
    -> (Effect?, Bool)
  {
    switch event {
    case .down(let key, let mods, let repeated):
      if swallowed.contains(key) {
        // A new press means its release was never seen.
        if repeated { return (nil, true) }
        swallowed.remove(key)
      }
      guard let chord, !repeated, key != chord.key else { return (nil, false) }
      let own = BindingKey(mods & ~chord.mods, key)
      let effect: Effect
      if key == BindingKey.space {
        effect = .lock
      } else if own == .escape || cancel.isAllowed(for: .cancel) && own == cancel {
        effect = .cancel
      } else {
        return (nil, false)
      }
      swallowed.insert(key)
      self.chord = nil
      return (effect, true)
    case .up(let key):
      if swallowed.remove(key) != nil { return (nil, true) }
      return (key == chord?.key ? release(at: time) : nil, false)
    case .flags(let mods):
      // Any of its modifiers coming up lets go, also when the key itself is still down.
      guard let chord, mods & chord.mods != chord.mods else { return (nil, false) }
      return (release(at: time), false)
    case .pointer: return (nil, false)
    }
  }
  private mutating func release(at time: Double) -> Effect? {
    chord = nil
    return time - began >= Self.tap ? .finish : nil
  }
}

extension BindingKey {
  static let space = 49
}
