import AppKit
import SwiftUI

/// Which of the two looks the window has. Dark is the standard one.
enum Appearance: String, Codable, CaseIterable {
  case dark = "Dark", light = "Light", mac = "Match Mac"
  /// Nil follows the Mac.
  var scheme: ColorScheme? { self == .mac ? nil : self == .light ? .light : .dark }
  var native: NSAppearance? {
    self == .mac ? nil : NSAppearance(named: self == .light ? .aqua : .darkAqua)
  }
}

// MARK: Colors

/// One color for each look, as 0xRRGGBB.
private func tone(_ dark: Int, _ light: Int, _ darkAlpha: Double = 1, _ lightAlpha: Double = 1) -> Color {
  func color(_ hex: Int, _ alpha: Double) -> NSColor {
    NSColor(
      srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
      blue: Double(hex & 255) / 255, alpha: alpha)
  }
  let (night, day) = (color(dark, darkAlpha), color(light, lightAlpha))
  return Color(
    nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day })
}
/// Behind everything: the title bar and the rail.
let backdrop = tone(0x0D100F, 0xE6EAE7)
/// The page itself.
let paper = tone(0x151817, 0xF6F8F6)
let cardFill = tone(0x1C201F, 0xFFFFFF)
/// Quiet buttons, keycaps and what is chosen.
let raised = tone(0x262B29, 0xE8EDE9)
/// The page that is open on the rail, and the one chosen of a few.
let railChosen = tone(0x262B29, 0xFFFFFF)
let rule = tone(0xECF4EF, 0x14201A, 0.085, 0.11)
let strongRule = tone(0xECF4EF, 0x14201A, 0.16, 0.2)
let ink = tone(0xF0F3F0, 0x161B19)
let muted = tone(0xA0A8A3, 0x545D58)
let dim = tone(0x87908B, 0x67706B)
/// Color means something: live, waiting for you, or stop.
let liveGreen = tone(0xA9E8B6, 0x1F7A48)
let amber = tone(0xEBB973, 0x8F5A0B)
let alarm = tone(0xFF6E68, 0xC2332C)
/// The one light button of a card, dark in the light look.
let pale = tone(0xEDF1EC, 0x1B211F)
let onPale = tone(0x141817, 0xF6F8F6)

// MARK: Parts

extension Font {
  static let pageTitle = Font.system(size: 24, weight: .semibold)
  static let heading = Font.system(size: 14, weight: .semibold)
  static let words = Font.system(size: 13)
  static let small = Font.system(size: 12)
}

/// A card with a hairline edge.
struct Card<Content: View>: View {
  var padding: CGFloat = 16
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 12) { content }.padding(padding)
      .frame(maxWidth: .infinity, alignment: .topLeading).onCard()
  }
}
extension View {
  func onCard(_ radius: CGFloat = 13) -> some View {
    background(cardFill, in: RoundedRectangle(cornerRadius: radius))
      .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(rule).allowsHitTesting(false))
  }
}
/// Rows in one card with a hairline between them.
struct RowCard<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Group(subviews: content) { rows in
        ForEach(rows) { row in
          row.padding(.horizontal, 15).padding(.vertical, 10).frame(minHeight: 48)
          if row.id != rows.last?.id { Hairline() }
        }
      }
    }.onCard()
  }
}
struct Hairline: View {
  var body: some View { Rectangle().fill(rule).frame(height: 1).accessibilityHidden(true) }
}
struct Keycap: View {
  let name: String
  init(_ name: String) { self.name = name }
  var body: some View {
    Text(name).font(.system(size: 11.5)).tracking(0.7).foregroundStyle(muted).lineLimit(1).fixedSize()
      .padding(.horizontal, 6).padding(.vertical, 2)
      .background(raised, in: RoundedRectangle(cornerRadius: 5))
  }
}
struct Dot: View {
  let color: Color
  init(_ color: Color) { self.color = color }
  var body: some View { Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true) }
}

/// Buttons in the window. `main` is the light one, and a card has at most one.
struct LookButton: ButtonStyle {
  enum Kind { case main, quiet, plain, danger }
  var kind = Kind.quiet, small = false
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    LookButtonBody(kind: kind, small: small, enabled: enabled, configuration: configuration)
  }
}
private struct LookButtonBody: View {
  let kind: LookButton.Kind, small: Bool, enabled: Bool
  let configuration: ButtonStyle.Configuration
  @ViewState private var hovering = false
  var body: some View {
    configuration.label.font(.system(size: small ? 12 : 12.5, weight: .medium)).lineLimit(1).fixedSize()
      .foregroundStyle(kind == .main ? onPale : kind == .danger ? alarm : kind == .plain ? muted : ink)
      .padding(.horizontal, kind == .plain ? 6 : small ? 10 : 13).frame(height: small ? 26 : 30)
      .background(back, in: RoundedRectangle(cornerRadius: small ? 7 : 8))
      .contentShape(RoundedRectangle(cornerRadius: 8))
      .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.7 : 1)
      .onHover { hovering = $0 }
  }
  private var back: Color {
    let over = hovering && enabled
    switch kind {
    case .main: return pale.opacity(over ? 0.88 : 1)
    case .plain: return over ? raised : .clear
    default: return over ? strongRule : raised
    }
  }
}
extension ButtonStyle where Self == LookButton {
  static var main: LookButton { LookButton(kind: .main) }
  static var quiet: LookButton { LookButton() }
  static var plainText: LookButton { LookButton(kind: .plain) }
  static var danger: LookButton { LookButton(kind: .danger) }
  static func look(_ kind: LookButton.Kind, small: Bool = false) -> LookButton {
    LookButton(kind: kind, small: small)
  }
}
/// A switch in the colors of the window.
struct LookSwitch: ToggleStyle {
  @Environment(\.isEnabled) private var enabled
  func makeBody(configuration: Configuration) -> some View {
    let on = configuration.isOn
    Button {
      configuration.isOn.toggle()
    } label: {
      HStack(spacing: 14) {
        configuration.label.frame(maxWidth: .infinity, alignment: .leading)
        Capsule(style: .circular).fill(on ? pale : raised).frame(width: 36, height: 21)
          .overlay(alignment: on ? .trailing : .leading) {
            Circle().fill(on ? paper : muted).frame(width: 17, height: 17).padding(2)
          }
          .overlay(Capsule(style: .circular).strokeBorder(rule))
      }.contentShape(Rectangle())
    }.buttonStyle(.plain).opacity(enabled ? 1 : 0.45)
      .accessibilityAddTraits(.isToggle).accessibilityValue(on ? "On" : "Off")
  }
}
/// A few choices next to each other.
struct Choices<Value: Hashable>: View {
  let name: String
  @Binding var selection: Value
  let options: [(Value, String)]
  @Environment(\.isEnabled) private var enabled
  init(_ name: String, selection: Binding<Value>, _ options: [(Value, String)]) {
    (self.name, _selection, self.options) = (name, selection, options)
  }
  var body: some View {
    HStack(spacing: 0) {
      ForEach(options, id: \.0) { value, title in
        let on = value == selection
        Button {
          selection = value
        } label: {
          Text(title).font(.system(size: 12.5, weight: on ? .medium : .regular))
            .foregroundStyle(on ? ink : muted).lineLimit(1).fixedSize()
            .padding(.horizontal, 11).frame(height: 25)
            .background(on ? railChosen : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(name): \(title)")
          .accessibilityAddTraits(on ? .isSelected : [])
      }
    }.padding(2).background(backdrop, in: RoundedRectangle(cornerRadius: 8)).opacity(enabled ? 1 : 0.45)
      .accessibilityElement(children: .contain).accessibilityLabel(name)
  }
}
/// The box people type in.
struct FieldBox: ViewModifier {
  var height: CGFloat? = 32
  func body(content: Content) -> some View {
    content.textFieldStyle(.plain).font(.words).padding(.horizontal, 10).frame(height: height)
      .background(backdrop, in: RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(rule).allowsHitTesting(false))
  }
}
extension View {
  func fieldBox(height: CGFloat? = 32) -> some View { modifier(FieldBox(height: height)) }
}
struct SearchField: View {
  let prompt: String
  @Binding var text: String
  var body: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(dim)
      TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(dim))
      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(dim)
        }.buttonStyle(.plain).accessibilityLabel("Clear search")
      }
    }.fieldBox()
  }
}
/// The name of a page, its `?`, and what it offers at the right.
struct PageHead<Trailing: View>: View {
  @ObservedObject var s: Studio
  var detail = ""
  @ViewBuilder var trailing: Trailing
  var body: some View {
    HStack(spacing: 10) {
      Text(s.page.rawValue).font(.pageTitle).tracking(-0.3)
      if !detail.isEmpty { Text(detail).font(.words).foregroundStyle(muted).lineLimit(1) }
      PageHelp(s: s)
      Spacer(minLength: 12)
      trailing
    }
  }
}
extension PageHead where Trailing == EmptyView {
  init(s: Studio, detail: String = "") { self.init(s: s, detail: detail) { EmptyView() } }
}

/// The mark, in one color. The name is here too, so both change in one place.
struct BrandMark: View {
  static let name = "OpenCapture"
  var height: CGFloat = 14
  var body: some View {
    Mark().frame(width: height * Mark.shape, height: height).accessibilityHidden(true)
  }
}
/// One shape that speaks and points: a point at its top left, and waves leaving it, cut out.
/// `Scripts/icon.swift` draws the same shape for the app icon.
struct Mark: Shape {
  /// Width for each point of height.
  static let shape = box.width / box.height
  private static let outline: CGPath = {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 30, y: 5))
    path.addCurve(
      to: CGPoint(x: 268, y: 22), control1: CGPoint(x: 118, y: 10), control2: CGPoint(x: 190, y: 22))
    path.addCurve(
      to: CGPoint(x: 506, y: 264), control1: CGPoint(x: 404, y: 22), control2: CGPoint(x: 506, y: 128))
    path.addCurve(
      to: CGPoint(x: 264, y: 506), control1: CGPoint(x: 506, y: 400), control2: CGPoint(x: 400, y: 506))
    path.addCurve(
      to: CGPoint(x: 22, y: 268), control1: CGPoint(x: 128, y: 506), control2: CGPoint(x: 22, y: 404))
    path.addCurve(
      to: CGPoint(x: 5, y: 30), control1: CGPoint(x: 22, y: 190), control2: CGPoint(x: 10, y: 118))
    path.addCurve(
      to: CGPoint(x: 30, y: 5), control1: CGPoint(x: 4, y: 12), control2: CGPoint(x: 12, y: 4))
    path.closeSubpath()
    return path
  }()
  private static let box = outline.boundingBoxOfPath
  /// The outline without its waves. Each wave is a ring around a center beyond the point.
  private static func cut(_ waves: [(radius: CGFloat, width: CGFloat)]) -> CGPath {
    waves.reduce(outline) { left, wave in
      let ring = CGPath(
        ellipseIn: CGRect(
          x: -10 - wave.radius, y: -10 - wave.radius, width: wave.radius * 2,
          height: wave.radius * 2), transform: nil)
      return left.subtracting(
        ring.copy(strokingWithWidth: wave.width, lineCap: .butt, lineJoin: .miter, miterLimit: 10))
    }
  }
  private static let twoWaves = cut([(222, 46), (396, 38)])
  private static let oneWave = cut([(250, 64)])
  func path(in rect: CGRect) -> Path {
    let scale = min(rect.width / Self.box.width, rect.height / Self.box.height)
    // Under about 14 points two waves run together, so the mark has one.
    let cut = Self.box.height * scale < 13 ? Self.oneWave : Self.twoWaves
    return Path(cut).applying(
      CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: scale, y: scale)
        .translatedBy(x: -Self.box.midX, y: -Self.box.midY))
  }
  /// For the menu bar, which colors it.
  @MainActor static let menuIcon: NSImage = {
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: true) { all in
      NSGraphicsContext.current?.cgContext.addPath(Mark().path(in: all.insetBy(dx: 1, dy: 1)).cgPath)
      NSColor.black.setFill()
      NSGraphicsContext.current?.cgContext.fillPath()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = BrandMark.name
    return image
  }()
}
