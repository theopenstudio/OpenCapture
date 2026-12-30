/// Hears where a sentence begins and ends, from how loud it is from moment to moment. It knows
/// nothing about audio, so it can be tried with made-up levels.
public struct SpeechEnd {
  public enum Event: Equatable {
    case began, ended
    /// What began turned out to be a steady noise, not somebody speaking.
    case noise
  }
  /// Speech is this far above the room, in dB, and it is over back near the room.
  static let above = 10.0, near = 6.0
  /// Quieter than this is never speech.
  static let quietest = -55.0
  /// A room is not taken to be quieter than `lowest`, nor, at the start, louder than `first`: the
  /// person may speak right away.
  static let lowest = -75.0, first = -50.0
  static let onset = 0.25, dip = 0.15, ending = 0.8
  /// A level that stays within `steady` dB this long is a fan or a hum.
  static let steadyFor = 1.5, steady = 4.0

  public private(set) var speaking = false
  private var floor: Double?
  private var last = 0.0, rose: Double?, loud = 0.0
  private var recent = [(time: Double, level: Double)]()

  public init() {}

  /// Seconds since something was last heard of the sentence that is being said.
  public var quiet: Double { speaking ? last - loud : 0 }

  /// `level` is in dBFS, and `time` is in seconds of sound, counted up.
  public mutating func hear(_ level: Double, at time: Double) -> Event? {
    let passed = max(0, time - last)
    last = time
    var room = floor ?? min(level, Self.first)
    // Down at once, up slowly, so it follows the room and hardly follows a voice.
    if level < room {
      room += (level - room) * 0.5
    } else {
      room = min(level, room + passed * (speaking ? 0.5 : 3))
    }
    room = max(room, Self.lowest)
    floor = room
    let high = level > max(room + Self.above, Self.quietest)
    recent.append((time, level))
    recent.removeAll { time - $0.time > Self.steadyFor + 0.2 }
    guard speaking else {
      if high {
        if rose == nil || time - loud > Self.dip { rose = time }
        loud = time
        if let rose, time - rose >= Self.onset {
          speaking = true
          return .began
        }
      } else if time - loud > Self.dip {
        rose = nil
      }
      return nil
    }
    let levels = recent.map(\.level)
    if let oldest = recent.first, time - oldest.time >= Self.steadyFor,
      let low = levels.min(), let top = levels.max(), top - low < Self.steady, high
    {
      floor = top
      (speaking, rose) = (false, nil)
      return .noise
    }
    if level > max(room + Self.near, Self.quietest) {
      loud = time
    } else if time - loud >= Self.ending {
      (speaking, rose) = (false, nil)
      return .ended
    }
    return nil
  }
}
