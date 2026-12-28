import SwiftUI
import Testing

@testable import Studio

struct MarkTests {
  /// Is the place cut from the outline's own space still filled at this height?
  private func filled(_ x: CGFloat, _ y: CGFloat, height: CGFloat) -> Bool {
    let scale = height / 502
    let path = Mark().path(in: CGRect(x: 4 * scale, y: 4 * scale, width: height, height: height))
    return path.cgPath.contains(CGPoint(x: x * scale, y: y * scale), using: .winding)
  }
  @Test func wavesAreCutThroughAndSmallSizesHaveOne() {
    // Two waves: the first is cut, the body between them is not, and the point stays.
    #expect(!filled(147, 147, height: 17) && !filled(270, 270, height: 17))
    #expect(filled(202, 202, height: 17) && filled(10, 10, height: 17))
    // One wave at the size of the widget.
    #expect(!filled(167, 167, height: 11) && filled(270, 270, height: 11))
    #expect(filled(10, 10, height: 11))
  }
}
