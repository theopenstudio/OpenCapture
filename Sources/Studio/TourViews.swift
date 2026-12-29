import AppKit
import DictationCore
import SwiftUI

/// What the dim layer draws, in its own places: counted from the top left of its display.
@MainActor final class TourStage: ObservableObject {
  /// Zero when there is nothing to light.
  @Published var hole = CGRect.zero
  /// Goes up with every click on the dimmed area.
  @Published var pulse = 0
  var reducesMotion = false
}

// MARK: The dim layer

/// Everything but a rounded hole. It glides when the hole moves.
struct HoleShape: Shape {
  var hole: CGRect
  var radius: CGFloat
  var animatableData: AnimatablePair<
    AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>
  > {
    get { .init(.init(hole.origin.x, hole.origin.y), .init(hole.size.width, hole.size.height)) }
    set {
      hole = CGRect(
        x: newValue.first.first, y: newValue.first.second, width: newValue.second.first,
        height: newValue.second.second)
    }
  }
  func path(in rect: CGRect) -> Path {
    var path = Path(rect)
    if hole.width > 1, hole.height > 1 {
      let round = min(radius, hole.width / 2, hole.height / 2)
      path.addRoundedRect(in: hole, cornerSize: CGSize(width: round, height: round))
    }
    return path
  }
}

/// The dark see-through layer with a soft-edged spotlight.
struct TourDimView: View {
  static let dark = 0.58
  private static let rings = 8, step: CGFloat = 2
  @ObservedObject var stage: TourStage
  @ViewState private var flash = 0.0
  var body: some View {
    let hole = stage.hole
    // Stacked, so the edge of the hole is soft without a blur that costs a whole screen.
    let each = 1 - pow(1 - Self.dark, 1 / Double(Self.rings))
    ZStack(alignment: .topLeading) {
      ForEach(0..<Self.rings, id: \.self) { ring in
        let out = CGFloat(ring) * Self.step
        HoleShape(
          hole: hole.width > 1 ? hole.insetBy(dx: -out, dy: -out) : .zero, radius: 14 + out
        ).fill(.black.opacity(each), style: FillStyle(eoFill: true))
      }
      if hole.width > 1 {
        RoundedRectangle(cornerRadius: min(16, hole.height / 2))
          .strokeBorder(.white.opacity(0.28 + 0.72 * flash), lineWidth: 1.5 + 3 * flash)
          .frame(width: hole.width + 4 + 14 * flash, height: hole.height + 4 + 14 * flash)
          .position(x: hole.midX, y: hole.midY)
      }
    }.animation(stage.reducesMotion ? nil : .easeInOut(duration: 0.45), value: hole)
      .contentShape(Rectangle())
      // A click on the dark does nothing but point at what to do.
      .onTapGesture { stage.pulse += 1 }
      .onChange(of: stage.pulse) {
        flash = 1
        withAnimation(.easeOut(duration: stage.reducesMotion ? 1.2 : 0.6)) { flash = 0 }
      }
      .accessibilityHidden(true)
  }
}

// MARK: The card

/// The keys of a shortcut, lit while they are held.
struct TourKeys: View {
  let chord: BindingKey
  let held: Int
  let keyDown: Bool
  /// The key itself, without the held ones that are already drawn.
  static func plainKey(_ chord: BindingKey) -> String? {
    chord.key.map { BindingKey(0, $0).label }
  }
  var body: some View {
    HStack(spacing: 6) {
      ForEach(
        [(1, "⌃", "control"), (2, "⌥", "option"), (4, "⇧", "shift"), (8, "⌘", "command"), (16, "fn", "fn")]
          .filter { chord.mods & $0.0 != 0 }, id: \.0
      ) { bit, symbol, name in
        cap(down: held & bit != 0) {
          VStack(spacing: 2) {
            Text(symbol).font(.system(size: 18, weight: .medium))
            Text(name).font(.system(size: 9.5))
          }.frame(width: 52)
        }
      }
      if let label = Self.plainKey(chord) {
        cap(down: keyDown) {
          Text(label).font(.system(size: 17, weight: .medium)).padding(.horizontal, 12)
            .frame(minWidth: 44)
        }
      }
    }.accessibilityElement(children: .ignore).accessibilityLabel(chord.label)
      .accessibilityValue(held & chord.mods == chord.mods && chord.mods != 0 ? "held" : "")
  }
  private func cap<Content: View>(down: Bool, @ViewBuilder _ content: () -> Content) -> some View {
    content().frame(height: 46).foregroundStyle(down ? onPale : ink)
      .background(down ? pale : raised, in: RoundedRectangle(cornerRadius: 9))
      .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(strongRule))
  }
}

private struct TourCardBox<Content: View>: View {
  @ViewBuilder var content: Content
  var body: some View {
    VStack(alignment: .leading, spacing: 12) { content }.padding(18)
      .frame(width: TourCardView.width, alignment: .leading)
      .background(cardFill, in: RoundedRectangle(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(strongRule).allowsHitTesting(false))
      .foregroundStyle(ink).font(.words)
  }
}

/// Asked once, of someone who already uses the app.
struct TourAskView: View {
  @ObservedObject var s: Studio
  var body: some View {
    TourCardBox {
      HStack(spacing: 9) {
        BrandMark(height: 15)
        Text("See how it works?").font(.heading).accessibilityAddTraits(.isHeader)
      }
      Text("About a minute and a half.").foregroundStyle(muted)
      HStack(spacing: 8) {
        Spacer()
        Button("Not now") { s.declineTour() }.buttonStyle(.plainText)
        Button("Show me") { s.startTour() }.buttonStyle(.main)
      }
    }
  }
}

/// Next to the spotlight: what to do now.
struct TourCardView: View {
  static let width: CGFloat = 330
  @ObservedObject var s: Studio
  /// For pictures: the moment of "Show me" to draw.
  var demoTime: Double?

  var body: some View {
    if let tour = s.tour {
      TimelineView(.animation(minimumInterval: 1.0 / 30, paused: s.demoStarted == nil || demoTime != nil)) {
        _ in card(tour, demo(tour.step))
      }
    }
  }
  private func demo(_ step: TourStep) -> TourDemo? {
    s.demoMoment(step, demoTime)
  }
  private func card(_ tour: Tour, _ demo: TourDemo?) -> some View {
    let step = tour.step
    let need = step.need(s.tourFacts)
    return TourCardBox {
      header(tour)
      if need == nil {
        Text(s.tourSentence(step)).lineSpacing(3).foregroundStyle(muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let need {
        VStack(alignment: .leading, spacing: 8) {
          Text(need.reason).fixedSize(horizontal: false, vertical: true)
          if need == .screen {
            Text("macOS may reopen OpenCapture. You will come back to this step.").font(.small)
              .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
          }
          Button("Allow") { s.tourAllow(need) }.buttonStyle(.main)
            .accessibilityLabel("Allow \(need.rawValue)")
        }
      } else {
        chords(step, demo)
        status(tour)
      }
      if !s.tourHint.isEmpty, !tour.worked {
        Text(s.tourHint).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
      }
      if tour.offersSkip { Text("Stuck? You can skip this one.").foregroundStyle(amber) }
      buttons(tour, need: need)
    }.accessibilityElement(children: .contain)
      .accessibilityLabel("Tour, step \(tour.place + 1) of \(tour.steps.count): \(TourWords.title(step))")
  }
  private func header(_ tour: Tour) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 5) {
        ForEach(0..<tour.steps.count, id: \.self) { i in
          Capsule().fill(i <= tour.place ? pale : raised).frame(width: 18, height: 4)
        }
        Spacer()
      }.accessibilityHidden(true)
      HStack(spacing: 8) {
        Text(TourWords.title(tour.step)).font(.system(size: 20, weight: .semibold)).tracking(-0.3)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        if tour.worked {
          Label("That’s it", systemImage: "checkmark").fontWeight(.semibold).foregroundStyle(liveGreen)
        }
      }
    }
  }
  @ViewBuilder private func chords(_ step: TourStep, _ demo: TourDemo?) -> some View {
    let chords = s.tourChords(step)
    if !chords.isEmpty {
      HStack(spacing: 10) {
        ForEach(Array(chords.enumerated()), id: \.offset) { index, chord in
          if index > 0 { Text("+").foregroundStyle(muted).accessibilityLabel("then also") }
          let lit = demo.map { index == 0 ? $0.keys : $0.highlight }
          TourKeys(
            chord: chord, held: lit.map { $0 ? chord.mods : 0 } ?? s.heldModifiers,
            keyDown: lit ?? s.heldKey)
        }
      }
    }
  }
  @ViewBuilder private func status(_ tour: Tour) -> some View {
    let words = statusWords(tour)
    if !words.isEmpty {
      HStack(spacing: 8) {
        Dot(s.phase == .idle && !s.ready ? amber : liveGreen)
        Text(words).fontWeight(.medium)
      }.accessibilityElement(children: .combine)
    }
  }
  private func statusWords(_ tour: Tour) -> String {
    guard tour.step != .ready, tour.step != .snap, tour.step != .paste else { return "" }
    if s.warming { return "Getting ready…" }
    if !s.ready { return "The models need attention. Skip this for now." }
    switch s.phase {
    case .recording, .paused: return "Listening"
    case .transcribing, .cleaning: return "Writing"
    case .idle: return ""
    }
  }
  private func buttons(_ tour: Tour, need: TourNeed?) -> some View {
    HStack(spacing: 6) {
      if tour.step == .ready {
        Spacer()
        Button("Done") { s.endTour() }.buttonStyle(.main)
      } else {
        Button("Show me") { s.showTourDemo() }.buttonStyle(.quiet)
          .disabled(s.phase != .idle || s.snapState != .off)
          .accessibilityLabel("Show me how this step goes")
        Spacer()
        Button("Skip") { s.skipTourStep() }
          .buttonStyle(LookButton(kind: tour.offersSkip ? .main : .plain))
          .accessibilityLabel("Skip this step")
        Button("End tour") { s.endTour() }.buttonStyle(.plainText)
      }
    }
  }
}

// MARK: The practice window

/// A text box and a picture of a cup. Everything the tour asks for happens here.
struct TourPracticeView: View {
  @ObservedObject var s: Studio
  var body: some View {
    ZStack(alignment: .topLeading) {
      HStack(spacing: 9) {
        BrandMark(height: 15)
        Text("Practice").font(.heading).accessibilityAddTraits(.isHeader)
        Spacer()
        Text("Nothing here goes into another app.").font(.small).foregroundStyle(muted)
      }.padding(.horizontal, 20).frame(width: TourWindow.size.width, height: 52)
      picture.place(TourWindow.picture)
      words.place(TourWindow.textBox)
    }.frame(width: TourWindow.size.width, height: TourWindow.size.height, alignment: .topLeading)
      .background(paper, in: RoundedRectangle(cornerRadius: 16))
      .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(strongRule).allowsHitTesting(false))
      .overlay(shade)
      .foregroundStyle(ink).font(.words)
  }
  /// The part to look at, or nil when the thing to look at is somewhere else.
  private var lit: CGRect? {
    guard let tour = s.tour else { return nil }
    // Both the circled cup and the words that came with it.
    if tour.step == .show, tour.worked { return CGRect(origin: .zero, size: TourWindow.size) }
    return switch tour.target {
    case .textBox: TourWindow.textBox.insetBy(dx: -6, dy: -6)
    case .picture: TourWindow.picture.insetBy(dx: -6, dy: -6)
    case .bar, .menuIcon: nil
    }
  }
  /// The window is above the dim layer, so it carries its own share of the spotlight.
  private var shade: some View {
    let hole = lit ?? CGRect(x: TourWindow.size.width / 2, y: TourWindow.size.height / 2, width: 0, height: 0)
    return ZStack(alignment: .topLeading) {
      HoleShape(hole: hole, radius: 14).fill(.black.opacity(0.5), style: FillStyle(eoFill: true))
      if hole.width > 1, hole.width < TourWindow.size.width {
        RoundedRectangle(cornerRadius: 14).strokeBorder(highlightGreen, lineWidth: 2)
          .frame(width: hole.width, height: hole.height).position(x: hole.midX, y: hole.midY)
      }
    }.clipShape(RoundedRectangle(cornerRadius: 16))
      .animation(s.reducesMotion ? nil : .easeInOut(duration: 0.45), value: hole)
      .allowsHitTesting(false).accessibilityHidden(true)
  }
  private var picture: some View {
    ZStack(alignment: .bottomTrailing) {
      // A picture, so it looks the same in light and dark.
      Image(systemName: "cup.and.saucer.fill").font(.system(size: 76))
        .foregroundStyle(Color(white: 0.1)).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.92), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("A picture of a cup")
      if let taken = s.practice.pictures.first {
        Image(nsImage: taken).resizable().scaledToFit().frame(maxWidth: 130, maxHeight: 76)
          .padding(4).background(cardFill, in: RoundedRectangle(cornerRadius: 7))
          .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(highlightGreen, lineWidth: 2))
          .padding(10).accessibilityLabel("The picture you took")
      }
    }
  }
  private var words: some View {
    Text(s.practice.text.isEmpty ? "Your words appear here." : s.practice.text)
      .font(.system(size: 15)).lineSpacing(4)
      .foregroundStyle(s.practice.text.isEmpty ? dim : ink)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .textSelection(.enabled).padding(14)
      .background(backdrop, in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(rule).allowsHitTesting(false))
      .accessibilityLabel("Practice text box")
  }
}

extension View {
  /// At a part of the practice window, counted from its top left.
  fileprivate func place(_ part: CGRect) -> some View {
    frame(width: part.width, height: part.height).offset(x: part.minX, y: part.minY)
  }
}

// MARK: Show me

extension Studio {
  /// The moment of the demonstration on show, or nil when none runs.
  func demoMoment(_ step: TourStep, _ fixed: Double? = nil) -> TourDemo? {
    guard let time = fixed ?? demoStarted.map({ uptime - $0 }) else { return nil }
    return reducesMotion ? TourDemo.still(step, at: time) : TourDemo.frame(step, at: time)
  }
}

/// A drawn pointer and drawn results over the real things. Clicks pass through it.
struct TourDemoView: View {
  @ObservedObject var s: Studio
  /// What the spotlight is on, and the practice text box, in the places of the display.
  let target: CGRect, textBox: CGRect
  var demoTime: Double?

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 60, paused: demoTime != nil)) { _ in
      ZStack(alignment: .topLeading) {
        if let step = s.tour?.step, let demo = s.demoMoment(step, demoTime) { drawing(step, demo) }
      }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
  private func at(_ unit: CGPoint) -> CGPoint {
    CGPoint(x: target.minX + unit.x * target.width, y: target.minY + unit.y * target.height)
  }
  @ViewBuilder private func drawing(_ step: TourStep, _ demo: TourDemo) -> some View {
    if step == .snap, demo.drag > 0, !demo.result {
      let from = at(CGPoint(x: 0.3, y: 0.12)), to = at(CGPoint(x: 0.7, y: 0.88))
      let size = CGSize(width: (to.x - from.x) * demo.drag, height: (to.y - from.y) * demo.drag)
      Rectangle().fill(.white.opacity(0.18))
        .overlay(Rectangle().strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
        .frame(width: size.width, height: size.height).offset(x: from.x, y: from.y)
    }
    if step == .show, demo.circle > 0 {
      Path { path in
        let center = at(CGPoint(x: 0.5, y: 0.5))
        for i in 0...60 {
          let angle = demo.circle * Double(i) / 60 * 2 * .pi - .pi / 2
          let point = CGPoint(
            x: center.x + 0.17 * target.width * cos(angle),
            y: center.y + 0.42 * target.height * sin(angle))
          if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
      }.stroke(highlightGreen, style: StrokeStyle(lineWidth: 4, lineCap: .round))
    }
    if demo.result { result(step) }
    if let pointer = demo.pointer {
      let point = at(pointer)
      if demo.click {
        Circle().strokeBorder(highlightGreen, lineWidth: 3).frame(width: 34, height: 34)
          .position(point)
      }
      Image(systemName: "cursorarrow").font(.system(size: 30, weight: .medium))
        .foregroundStyle(.white).shadow(color: .black.opacity(0.7), radius: 2)
        .offset(x: point.x - 7, y: point.y - 4)
    }
  }
  @ViewBuilder private func result(_ step: TourStep) -> some View {
    switch step {
    case .talk: chip("Hello, this is me talking.").position(x: textBox.midX, y: textBox.midY)
    case .paste: chip("Hello, this is me talking.").position(x: textBox.midX, y: textBox.midY)
    case .bar: chip("Your words, typed for you.").position(x: target.midX, y: target.minY - 26)
    case .snap: chip("Picture copied").position(x: target.midX, y: target.midY)
    case .show: chip("Your words + the circled picture").position(x: textBox.midX, y: textBox.midY)
    case .ready: EmptyView()
    }
  }
  private func chip(_ text: String) -> some View {
    HStack(spacing: 8) {
      Text("Example").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
      Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
    }.lineLimit(1).fixedSize().padding(.horizontal, 14).frame(height: 36).onNight(10)
  }
}
