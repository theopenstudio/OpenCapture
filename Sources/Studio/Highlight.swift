import AppKit
import SwiftUI

/// The green of the line, the closed circle and its number.
let highlightGreen = Color(red: 0.20, green: 0.84, blue: 0.45)

/// The switch for highlighting, right next to the pill. Green says it is on.
struct HighlightCircle: View {
  @ObservedObject var s: Studio
  let size: CGFloat
  var lit = false
  static let small: CGFloat = 36, gap: CGFloat = 6
  var body: some View {
    let on = s.highlightOn || s.highlightHeld
    Button {
      s.highlightOn.toggle()
    } label: {
      ModeIcon(mode: .magic, size: 18)
        .foregroundStyle(on ? AnyShapeStyle(night) : AnyShapeStyle(.white.opacity(0.85)))
        .frame(width: size, height: size)
        .background(.white.opacity(lit && !on ? 0.12 : 0), in: Circle())
        .background(on ? highlightGreen : night, in: Circle())
        .overlay(Circle().strokeBorder(.white.opacity(on ? 0.35 : 0.17)))
        .contentShape(Circle())
    }.buttonStyle(.plain).tip(on ? "Stop highlighting" : "Keep highlighting on")
      .accessibilityLabel("Highlight").accessibilityValue(on ? "On" : "Off")
      .accessibilityAddTraits(.isToggle)
  }
}
extension View {
  /// The pill stays in the middle, and the circle sits at its right.
  func besideHighlight(_ s: Studio) -> some View {
    overlay(alignment: .trailing) {
      HighlightCircle(s: s, size: WidgetSize.pill).offset(x: HighlightCircle.gap + WidgetSize.pill)
    }
  }
}

/// Large, right under the pointer while you record: which key highlights.
struct HighlightHint: View {
  let key: String
  static let names = ["⌃": "control", "⌥": "option", "⌘": "command", "⇧": "shift"]
  var body: some View {
    HStack(spacing: 10) {
      Text("Hold")
      HStack(spacing: 5) {
        Text(key).font(.system(size: 17, weight: .semibold))
        if let name = Self.names[key] { Text(name).font(.system(size: 14, weight: .medium)) }
      }.foregroundStyle(paleInk).padding(.horizontal, 11).frame(height: 32)
        .background(paleFill, in: RoundedRectangle(cornerRadius: 8))
        .background(Color(white: 0.55), in: RoundedRectangle(cornerRadius: 8).offset(y: 2.5))
        .padding(.bottom, 2)
      Text("to highlight")
    }.font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).lineLimit(1).fixedSize()
      .padding(.leading, 18).padding(.trailing, 20).frame(height: 56)
      .onNight(18)
  }
}
