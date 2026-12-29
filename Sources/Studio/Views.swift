import AppKit
import DictationCore
import SwiftUI

typealias ViewState<Value> = SwiftUI.State<Value>

func timeText(_ seconds: Double) -> String {
  String(format: "%d:%02d", Int(max(0, seconds)) / 60, Int(max(0, seconds)) % 60)
}

/// Redraws its content when drafts come or go.
private struct DraftWatch<Content: View>: View {
  @ObservedObject var store: DraftStore
  @ViewBuilder let content: (Int) -> Content
  var body: some View { content(store.drafts.count) }
}

/// The window: a title bar with search, a rail of pages, and the page on its own sheet.
struct StudioView: View {
  static let bar: CGFloat = 48, rail: CGFloat = 60
  @ObservedObject var s: Studio
  @ViewState private var selectedEntry: UUID?
  @ViewState var searching = false
  /// Only for pictures of the window. Home follows the clock.
  var homeNow: Date?
  private var scheme: ColorScheme? { (s.library.preferences.appearance ?? .dark).scheme }
  var body: some View {
    Group {
      if s.setup != nil {
        SetupView(s: s).background(paper)
      } else {
        studio
      }
    }.foregroundStyle(ink).font(.words).tint(ink).preferredColorScheme(scheme)
      .frame(minWidth: 790, minHeight: 545)
  }
  private var studio: some View {
    VStack(spacing: 0) {
      titleBar
      HStack(spacing: 0) {
        rail
        VStack(alignment: .leading, spacing: 0) {
          UpdateBanner(s: s)
          if !s.message.isEmpty { banner }
          page.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .environment(\.searching, searching)
        }.background(paper).clipShape(UnevenRoundedRectangle(topLeadingRadius: 14))
          .overlay {
            UnevenRoundedRectangle(topLeadingRadius: 14).strokeBorder(rule)
              .padding(.trailing, -1).padding(.bottom, -1).allowsHitTesting(false)
          }
      }
    }.background(backdrop).overlay(alignment: .top) {
      if searching {
        ZStack(alignment: .top) {
          Color.black.opacity(0.28).contentShape(Rectangle()).onTapGesture { searching = false }
            .accessibilityHidden(true)
          SearchPanel(s: s, open: $searching).padding(.top, 8)
        }
      }
    }.ignoresSafeArea()
  }
  private var titleBar: some View {
    ZStack {
      HStack(spacing: 8) {
        BrandMark()
        Text(BrandMark.name).font(.system(size: 13, weight: .semibold))
        Text(BrandMark.line).font(.system(size: 12)).foregroundStyle(muted)
        Spacer()
      }.padding(.leading, 86).accessibilityElement(children: .combine)
      GeometryReader { box in
        // In the middle, unless that is where the name is.
        let x = max(246, (box.size.width - SearchBar.width) / 2)
        SearchBar(open: $searching).frame(width: min(SearchBar.width, box.size.width - x - 16))
          .offset(x: x, y: (Self.bar - 30) / 2)
      }
    }.frame(height: Self.bar)
  }
  private var rail: some View {
    VStack(spacing: 6) {
      DraftWatch(store: s.drafts) { count in
        // Only when there is something in it, so nobody has to wonder about an empty one.
        ForEach(Page.main.filter { $0 != .drafts || count > 0 || s.page == .drafts }, id: \.self) {
          RailButton(s: s, page: $0, count: $0 == .drafts ? count : 0)
        }
      }
      Spacer(minLength: 0)
      ForEach(Page.foot, id: \.self) { RailButton(s: s, page: $0, count: 0) }
    }.padding(.top, 8).padding(.bottom, 14).frame(width: Self.rail)
  }
  private var banner: some View {
    HStack(spacing: 10) {
      Image(systemName: "info.circle").foregroundStyle(amber)
      Text(s.message).textSelection(.enabled)
      Spacer()
      Button {
        s.message = ""
      } label: {
        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 22, height: 22)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).foregroundStyle(muted).help("Close").accessibilityLabel("Close this message")
    }.padding(.horizontal, 14).padding(.vertical, 9)
      .background(amber.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(amber.opacity(0.4)))
      .padding(.horizontal, 24).padding(.top, 16)
  }
  @ViewBuilder private var page: some View {
    switch s.page {
    case .desk: HomePage(s: s, now: homeNow, select: openEntry)
    case .drive: DrivePage(s: s, edit: openEntry)
    case .history: History(s: s, selected: $selectedEntry)
    case .drafts: DraftsPage(s: s)
    case .dictionary: Vocabulary(s: s)
    case .settings: Options(s: s)
    case .features: FeaturesPage(s: s)
    case .feedback: FeedbackPage(s: s)
    }
  }
  private func openEntry(_ id: UUID) {
    selectedEntry = id
    s.page = .history
  }
}
extension EnvironmentValues {
  /// The search is open over the page, so Esc and the arrows are for the search.
  @Entry var searching = false
}
extension Page {
  static let main: [Page] = [.desk, .drive, .history, .drafts, .dictionary, .features]
  static let foot: [Page] = [.feedback, .settings]
}
private struct RailButton: View {
  @ObservedObject var s: Studio
  let page: Page, count: Int
  @ViewState private var hovering = false
  var body: some View {
    let on = s.page == page
    Button {
      s.stopLearning()
      s.page = page
    } label: {
      Image(systemName: page.icon).font(.system(size: 15, weight: .medium))
        .foregroundStyle(on ? ink : hovering ? muted : dim).frame(width: 38, height: 38)
        .background(on ? railChosen : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
          if count > 0 {
            Text("\(count)").font(.system(size: 10, weight: .semibold)).foregroundStyle(paper)
              .padding(.horizontal, 3).frame(minWidth: 15, minHeight: 15)
              .background(amber, in: Capsule()).offset(x: -1, y: 2)
          }
        }.contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { hovering = $0 }.help(page.rawValue)
      .accessibilityLabel(count > 0 ? "\(page.rawValue), \(count)" : page.rawValue)
      .accessibilityAddTraits(on ? .isSelected : [])
  }
}
