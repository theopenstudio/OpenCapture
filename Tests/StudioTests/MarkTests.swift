import SwiftUI
import Testing

@testable import Studio

struct MarkTests {
  @Test(arguments: [11, 14, 17, 18] as [CGFloat])
  func oneSolidShapeWithAPointAtItsTopLeft(height: CGFloat) {
    let path = Mark().path(in: CGRect(x: 0, y: 0, width: height, height: height)).cgPath
    func filled(_ x: CGFloat, _ y: CGFloat) -> Bool {
      path.contains(CGPoint(x: x * height, y: y * height), using: .winding)
    }
    // The point, and nothing in the three corners that are round.
    #expect(filled(0.03, 0.03))
    #expect(!filled(0.97, 0.03) && !filled(0.03, 0.97) && !filled(0.97, 0.97))
    // Solid all the way from the point to the far side.
    for step in 1...8 { #expect(filled(CGFloat(step) / 10, CGFloat(step) / 10)) }
  }
}
