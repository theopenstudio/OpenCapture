import SwiftUI

enum CaptureMode: String, CaseIterable {
  case speech = "Speech", magic = "Highlight", snap = "Screen"
}
/// Speech, highlighting and the screen as drawn shapes, in the current foreground style.
struct ModeIcon: View {
  let mode: CaptureMode
  var size: CGFloat = 18
  var body: some View {
    ZStack {
      switch mode {
      case .speech:
        Drawing(box: 20, draw: Self.mouth).stroke(style: line(20))
      case .magic:
        Drawing(box: 20, draw: Self.pointer).fill()
        Drawing(box: 20, draw: Self.pointer).stroke(style: line(20))
        Drawing(box: 20, draw: Self.sparkles).fill()
      case .snap:
        Drawing(box: 16, draw: Self.viewfinder).stroke(style: line(16))
      }
    }.frame(width: size, height: size).accessibilityHidden(true)
  }
  /// The mockup's line is 1.5 in 20. It never gets thinner than 1.3 points, so it stays readable.
  private func line(_ box: CGFloat) -> StrokeStyle {
    StrokeStyle(
      lineWidth: max(1.3, size * 1.5 / 20 * (box == 16 ? 1.1 : 1)), lineCap: .round,
      lineJoin: .round)
  }
  /// A talking mouth, open, with two sound waves rising from it.
  nonisolated private static func mouth(_ p: inout Path) {
    p.move(2.5, 13.4)
    p.curve(4.6, 11.5, 6.5, 10.5, 8, 10.5)
    p.curve(8.8, 10.5, 9.4, 10.8, 10, 11.2)
    p.curve(10.6, 10.8, 11.2, 10.5, 12, 10.5)
    p.curve(13.5, 10.5, 15.4, 11.5, 17.5, 13.4)
    p.curve(15.4, 16.6, 12.8, 18.2, 10, 18.2)
    p.curve(7.2, 18.2, 4.6, 16.6, 2.5, 13.4)
    p.closeSubpath()
    p.move(5, 13.4)
    p.curve(6.8, 12.6, 13.2, 12.6, 15, 13.4)
    p.curve(13.2, 16.6, 6.8, 16.6, 5, 13.4)
    p.closeSubpath()
    p.move(7.5, 7.4)
    p.quad(10, 5.3, 12.5, 7.4)
    p.move(5.3, 4.5)
    p.quad(10, 0.8, 14.7, 4.5)
  }
  nonisolated private static func pointer(_ p: inout Path) {
    p.move(7.6, 7.6)
    p.line(17, 11.3)
    p.line(12.9, 12.9)
    p.line(11.3, 17)
    p.closeSubpath()
  }
  nonisolated private static func sparkles(_ p: inout Path) {
    for (x, y, q) in [(4.0, 4.0, 3.2), (13.5, 3.6, 2.4), (3.8, 13.5, 2.4)] {
      p.move(x, y - q)
      p.quad(x, y, x + q, y)
      p.quad(x, y, x, y + q)
      p.quad(x, y, x - q, y)
      p.quad(x, y, x, y - q)
      p.closeSubpath()
    }
  }
  nonisolated private static func viewfinder(_ p: inout Path) {
    for corner in [
      [(2.0, 5.0), (2.0, 2.0), (5.0, 2.0)], [(11, 2), (14, 2), (14, 5)],
      [(14, 11), (14, 14), (11, 14)], [(5, 14), (2, 14), (2, 11)],
    ] {
      p.move(corner[0].0, corner[0].1)
      p.line(corner[1].0, corner[1].1)
      p.line(corner[2].0, corner[2].1)
    }
    p.addEllipse(in: CGRect(x: 6.2, y: 6.2, width: 3.6, height: 3.6))
  }
}
/// The widget's settings: two sliders.
struct SettingsIcon: View {
  var size: CGFloat = 15
  var body: some View {
    Drawing(box: 16) { p in
      for (from, to, y) in [(2.0, 9.0, 5.0), (13, 14, 5), (2, 3, 11), (7, 14, 11)] {
        p.move(from, y)
        p.line(to, y)
      }
      p.addEllipse(in: CGRect(x: 9.2, y: 3.2, width: 3.6, height: 3.6))
      p.addEllipse(in: CGRect(x: 3.2, y: 9.2, width: 3.6, height: 3.6))
    }.stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
      .frame(width: size, height: size).accessibilityHidden(true)
  }
}
/// A prompt that is being held.
struct TrayIcon: View {
  var size: CGFloat = 18
  var body: some View {
    Drawing(box: 20) { p in
      p.move(5, 4)
      p.line(15, 4)
      p.line(17.5, 10.5)
      p.line(17.5, 15)
      p.quad(17.5, 16.5, 16, 16.5)
      p.line(4, 16.5)
      p.quad(2.5, 16.5, 2.5, 15)
      p.line(2.5, 10.5)
      p.closeSubpath()
      p.move(4.6, 10.3)
      p.line(7.5, 10.3)
      p.curve(7.5, 13.6, 12.5, 13.6, 12.5, 10.3)
      p.line(15.4, 10.3)
      p.line(13.9, 5.7)
      p.line(6.1, 5.7)
      p.closeSubpath()
    }.fill(style: FillStyle(eoFill: true)).frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}
/// A path drawn in a square of `box` units, scaled to the space it gets.
private struct Drawing: Shape {
  let box: CGFloat
  let draw: @Sendable (inout Path) -> Void
  func path(in rect: CGRect) -> Path {
    var path = Path()
    draw(&path)
    return path.applying(
      CGAffineTransform(translationX: rect.minX, y: rect.minY)
        .scaledBy(x: rect.width / box, y: rect.height / box))
  }
}
extension Path {
  fileprivate mutating func move(_ x: CGFloat, _ y: CGFloat) { move(to: CGPoint(x: x, y: y)) }
  fileprivate mutating func line(_ x: CGFloat, _ y: CGFloat) { addLine(to: CGPoint(x: x, y: y)) }
  fileprivate mutating func quad(_ cx: CGFloat, _ cy: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
  }
  fileprivate mutating func curve(
    _ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat, _ x: CGFloat, _ y: CGFloat
  ) {
    addCurve(
      to: CGPoint(x: x, y: y), control1: CGPoint(x: ax, y: ay), control2: CGPoint(x: bx, y: by))
  }
}
