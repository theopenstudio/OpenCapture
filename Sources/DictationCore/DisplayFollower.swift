/// Which display a video shows. It follows the pointer, but only once the pointer has settled on
/// another display, so brushing an edge does not switch it.
public struct DisplayFollower: Equatable, Sendable {
  /// How long the pointer stays on another display before the video goes there, in seconds.
  public static let settle = 0.4
  public private(set) var display: UInt32
  private var next: UInt32?, since = 0.0

  public init(on display: UInt32) { self.display = display }

  /// Tells where the pointer is. Answers true once, when the video should go there.
  public mutating func see(_ pointer: UInt32?, at time: Double) -> Bool {
    guard let pointer, pointer != display else {
      next = nil
      return false
    }
    guard pointer == next else {
      (next, since) = (pointer, time)
      return false
    }
    guard time - since >= Self.settle else { return false }
    display = pointer
    next = nil
    return true
  }
}
