import SwiftUI

enum CaptureMode: String, CaseIterable {
  case speech = "Speech", magic = "Highlight", snap = "Screen"
}
/// Speech, highlighting and the screen as drawn shapes, in the current foreground style.
struct ModeIcon: View {
  let mode: CaptureMode
  var size: CGFloat = 18
  /// For places that have room for a square only: the eyes are made as wide as it, no wider.
  var square = false
  /// The eyes shut.
  var closed = false
  /// The eyes are wider than high, 28 by 20. The others are square.
  var frame: CGSize {
    guard mode == .snap else { return CGSize(width: size, height: size) }
    let width = square ? size : size * 1.5
    return CGSize(width: width, height: width * 20 / 28)
  }
  var body: some View {
    ZStack {
      switch mode {
      case .speech:
        Drawing(box: 20, draw: Self.talking).stroke(style: line)
      case .magic:
        Drawing(box: 20, draw: Self.pointer).fill()
        Drawing(box: 20, draw: Self.pointer).stroke(style: line)
        Drawing(box: 20, draw: Self.sparkles).fill()
      case .snap:
        Drawing(box: 28, high: 20, draw: Self.brows).stroke(style: line)
        if closed {
          Drawing(box: 28, high: 20, draw: Self.shut).stroke(style: line)
        } else {
          Drawing(box: 28, high: 20, draw: Self.eyes).stroke(style: line)
          Drawing(box: 28, high: 20, draw: Self.pupils).fill()
        }
      }
    }.frame(width: frame.width, height: frame.height)
      // The others keep their square, so a row of them stays level.
      .frame(height: square ? size : nil).accessibilityHidden(true)
  }
  /// One line weight for all three: 1.5 in 20, never thinner than 1.3 points, so it stays readable.
  private var line: StrokeStyle {
    let high = mode == .snap ? frame.height : size
    return StrokeStyle(lineWidth: max(1.3, high * 1.5 / 20), lineCap: .round, lineJoin: .round)
  }
  /// What you say: a face from the side, close up. Nose and upper lip, then lower lip and chin,
  /// with the mouth open between them and two sound waves leaving it.
  nonisolated private static func talking(_ p: inout Path) {
    p.move(3.6, 1.5)
    p.curve(5.4, 4.6, 12.2, 6, 11.8, 8.6)
    p.curve(11.6, 10, 9.6, 9.8, 8.6, 9.6)
    p.quad(10.6, 11.6, 7, 11.4)
    p.move(7, 14.6)
    p.quad(10.4, 14.2, 9, 15.8)
    p.curve(10.6, 17.4, 9, 18.8, 6.6, 18.5)
    p.line(2.4, 17.6)
    for (radius, half) in [(3.8, 34.0), (7.6, 38)] {
      let center = CGPoint(x: 10, y: 13), angle = Angle.degrees(half).radians
      p.move(center.x + radius * cos(angle), center.y - radius * sin(angle))
      p.addArc(
        center: center, radius: radius, startAngle: .degrees(-half), endAngle: .degrees(half),
        clockwise: false)
    }
  }
  /// What you see: a face zoomed in on its eyes.
  nonisolated private static func brows(_ p: inout Path) {
    p.move(2.4, 5.4)
    p.quad(6.8, 1.8, 11.6, 4.4)
    p.move(25.6, 5.4)
    p.quad(21.2, 1.8, 16.4, 4.4)
  }
  nonisolated private static func eyes(_ p: inout Path) {
    for x in [7.2, 20.8] as [CGFloat] {
      let y: CGFloat = 11.8
      p.move(x - 5.2, y)
      p.curve(x - 2.808, y - 5.848, x + 2.808, y - 5.848, x + 5.2, y)
      p.curve(x + 2.808, y + 5.848, x - 2.808, y + 5.848, x - 5.2, y)
      p.closeSubpath()
    }
  }
  nonisolated private static func pupils(_ p: inout Path) {
    for x in [7.6, 21.2] as [CGFloat] {
      p.addEllipse(in: CGRect(x: x - 2.1, y: 11.6 - 2.1, width: 4.2, height: 4.2))
    }
  }
  nonisolated private static func shut(_ p: inout Path) {
    p.move(2.5, 10.8)
    p.quad(7.2, 14.75, 11.9, 10.8)
    p.move(16.1, 10.8)
    p.quad(20.8, 14.75, 25.5, 10.8)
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
/// A path drawn in a box of `box` units wide, square unless `high` says otherwise, scaled to the
/// space it gets.
private struct Drawing: Shape {
  let box: CGFloat
  var high: CGFloat? = nil
  let draw: @Sendable (inout Path) -> Void
  func path(in rect: CGRect) -> Path {
    var path = Path()
    draw(&path)
    return path.applying(
      CGAffineTransform(translationX: rect.minX, y: rect.minY)
        .scaledBy(x: rect.width / box, y: rect.height / (high ?? box)))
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
