import AVFoundation
import AppKit
import DictationCore
import SwiftUI

/// The first page: what needs you, what is running, what was just captured, and the day.
struct HomePage: View {
  @ObservedObject var s: Studio
  @ObservedObject var snaps: SnapStore
  @ObservedObject var prompts: PromptStore
  @ObservedObject var drafts: DraftStore
  @ObservedObject var names: CaptureNames
  let select: (UUID) -> Void
  /// Only for tests. The real one follows the clock.
  var fixedNow: Date?
  @ViewState private var suggested = Memo<Int, [Term]>()
  @ViewState private var wide = true
  init(s: Studio, now: Date? = nil, select: @escaping (UUID) -> Void) {
    (self.s, snaps, prompts, drafts, names) = (s, s.snaps, s.prompts, s.drafts, s.names)
    (fixedNow, self.select) = (now, select)
  }
  var body: some View {
    TimelineView(.periodic(from: .now, by: 30)) { clock in
      page(fixedNow ?? clock.date)
    }.onAppear {
      snaps.reload()
      prompts.reload()
    }
  }
  private func page(_ now: Date) -> some View {
    let all = CaptureList.make(
      entries: s.library.entries, snaps: snaps.snaps, held: s.shelf, last: s.pastedShelf,
      kept: prompts.prompts, limit: 400)
    let today = all.filter { Calendar.current.isDate($0.made, inSameDayAs: now) }
    let needs = HomeFacts.needs(
      mic: s.mic, access: s.access, keys: s.keysReady, model: !s.ready && !s.warming,
      drafts: drafts.drafts.filter { $0.id != s.salvaging?.id }, held: s.shelf,
      suggestions: suggested(s.libraryVersion) { HomeFacts.suggestions(s.library) },
      clearing: s.library.preferences.holdNoticed != true && s.hasCapturesFromBefore
        ? s.library.preferences.holds : nil)
    let running = NowCard.running(s)
    return ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 9) {
          HStack(spacing: 8) {
            (Text(HomeFacts.greeting(now) + " ").foregroundStyle(ink)
              + Text(status(needs)).foregroundStyle(dim))
              .font(.system(size: 26, weight: .semibold)).tracking(-0.5).lineLimit(1)
              .minimumScaleFactor(0.7)
            PageHelp(s: s)
          }
          HStack(spacing: 20) {
            if !needs.isEmpty { count(amber, needs.count == 1 ? "1 needs you" : "\(needs.count) need you") }
            if running > 0 { count(liveGreen, "\(running) happening now") }
            count(dim, today.isEmpty ? "Nothing captured yet today" : "\(today.count) captured today")
          }
        }.padding(.bottom, 8)
        HStack(spacing: 12) {
          ForEach(CaptureMode.allCases, id: \.self) { Starter(s: s, mode: $0, wide: wide) }
        }
        cards(all, needs)
        DayStrip(s: s, names: names, items: today, now: now)
      }.padding(.horizontal, wide ? 34 : 24).padding(.vertical, wide ? 30 : 24)
    }.onGeometryChange(for: Bool.self) { $0.size.width >= 940 } action: { wide = $0 }
  }
  @ViewBuilder private func cards(_ all: [Capture], _ needs: [HomeNeed]) -> some View {
    let need = NeedsCard(s: s, drafts: drafts, needs: needs)
    let done = JustCaptured(s: s, names: names, items: Array(all.prefix(5)), select: select)
    if wide {
      HStack(alignment: .top, spacing: 14) {
        need.frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity).layoutPriority(0)
        NowCard(s: s).frame(width: 262).frame(maxHeight: .infinity)
        done.frame(width: 322).frame(maxHeight: .infinity)
      }.fixedSize(horizontal: false, vertical: true)
    } else {
      HStack(alignment: .top, spacing: 14) {
        VStack(spacing: 14) {
          need
          NowCard(s: s).frame(maxHeight: .infinity)
        }.frame(minWidth: 0, maxWidth: .infinity)
        done.frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
      }.fixedSize(horizontal: false, vertical: true)
    }
  }
  private func count(_ color: Color, _ text: String) -> some View {
    HStack(spacing: 7) {
      Dot(color)
      Text(text).foregroundStyle(muted)
    }.accessibilityElement(children: .combine)
  }
  private func status(_ needs: [HomeNeed]) -> String {
    if s.snapState == .filming { return "Recording the screen." }
    if s.cancelling { return "Keep this recording?" }
    switch s.phase {
    case .recording: return s.openingMicrophone ? "Starting the microphone." : "Listening."
    case .paused: return "Paused."
    case .transcribing: return "Writing down your words."
    case .cleaning: return "Cleaning up your words."
    case .idle:
      if s.warming { return "Warming up." }
      if case .permission = needs.first { return "Finish setup." }
      return s.ready ? "Ready to dictate." : "The speech model did not load."
    }
  }
}

/// Starts a capture with a click, and says how to do it with keys.
private struct Starter: View {
  @ObservedObject var s: Studio
  let mode: CaptureMode, wide: Bool
  @ViewState private var hovering = false
  private var keys: String? {
    switch mode {
    case .speech: return s.keys.bindings[.toggle]?.label
    case .magic: return s.agentShortcut?.label
    case .snap: return s.snapShortcut?.label
    }
  }
  private var allowed: Bool {
    guard s.phase == .idle, s.snapState == .off, !s.pasting else { return false }
    switch mode {
    case .speech: return s.ready
    case .magic: return s.ready && s.library.preferences.agentOff != true
    case .snap: return s.library.preferences.snapOff != true
    }
  }
  var body: some View {
    Button {
      switch mode {
      case .speech: s.act(.toggle)
      case .magic: s.agentGesture(.lock)
      case .snap: s.snap()
      }
    } label: {
      HStack(spacing: 12) {
        ModeIcon(mode: mode, size: 20).foregroundStyle(ink)
        VStack(alignment: .leading, spacing: 2) {
          Text(mode == .speech ? "Speak" : mode == .magic ? "Magic Capture" : "Screen Snap")
            .fontWeight(.semibold)
          if wide {
            Text(
              mode == .speech
                ? "Words where your cursor is"
                : mode == .magic ? "Talk and circle things" : "A picture or a video"
            ).font(.small).foregroundStyle(muted)
          }
        }.lineLimit(1)
        Spacer(minLength: 0)
        if let keys { Keycap(keys) }
      }.padding(.horizontal, 14).frame(height: wide ? 60 : 50).onCard()
        .background(hovering && allowed ? raised : .clear, in: RoundedRectangle(cornerRadius: 13))
        .contentShape(RoundedRectangle(cornerRadius: 13))
    }.buttonStyle(.plain).disabled(!allowed).onHover { hovering = $0 }
      .help(help)
  }
  private var help: String {
    guard let keys else { return "Click to start" }
    switch mode {
    case .speech: return "Click to start, or \(s.keys.usesHold ? "hold" : "tap") \(keys) in any app"
    case .magic: return "Click to start, or hold \(keys) in any app"
    case .snap: return "Click to start, or press \(keys) in any app"
    }
  }
}

// MARK: Needs you

private struct NeedsCard: View {
  @ObservedObject var s: Studio
  let drafts: DraftStore, needs: [HomeNeed]
  static let rows = 4
  @ViewState private var sure: UUID?
  var body: some View {
    Card {
      Text("Needs you").font(.heading)
      if let first = needs.first {
        lead(first)
        let rest = needs.dropFirst().prefix(Self.rows - 1)
        VStack(spacing: 0) {
          ForEach(Array(rest.enumerated()), id: \.element.id) { index, need in
            if index > 0 { Hairline() }
            line(need).frame(minHeight: 40)
          }
          let more = needs.count - 1 - rest.count
          if more > 0 {
            Hairline()
            Text("And \(more) more").foregroundStyle(muted).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
          }
        }
      } else {
        Text("Nothing. A recording you cancel or lose would wait here.").foregroundStyle(muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
  }
  private func lead(_ need: HomeNeed) -> some View {
    VStack(alignment: .leading, spacing: 11) {
      HStack(spacing: 12) {
        if case .draft(let draft) = need { picture(draft) }
        VStack(alignment: .leading, spacing: 2) {
          Text(title(need)).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
          Text(detail(need)).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
        }
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { buttons(need, main: true, links: true) }
        HStack(spacing: 8) { buttons(need, main: true) }
      }
    }.padding(13).frame(maxWidth: .infinity, alignment: .leading)
      .background(amber.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(amber.opacity(0.42)))
  }
  private func line(_ need: HomeNeed) -> some View {
    HStack(spacing: 10) {
      Text(title(need)).lineLimit(1).help(detail(need))
      Spacer(minLength: 6)
      buttons(need, main: false)
    }.padding(.horizontal, 2)
  }
  @ViewBuilder private func picture(_ draft: Draft) -> some View {
    if draft.kind != .speech, let image = drafts.thumbnail(draft) {
      Image(nsImage: image).resizable().aspectRatio(contentMode: .fill).frame(width: 64, height: 40)
        .clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
    } else {
      let levels = drafts.levels(draft)
      HStack(spacing: 2.5) {
        ForEach(Array(stride(from: 0, to: levels.count, by: 3)), id: \.self) { index in
          Capsule().fill(amber).frame(width: 2.5, height: 3 + levels[index] * 21)
        }
      }.frame(width: 72, height: 26).accessibilityHidden(true)
    }
  }
  @ViewBuilder private func buttons(_ need: HomeNeed, main: Bool, links: Bool = false) -> some View {
    let style = LookButton(kind: main ? .main : .quiet, small: !main)
    switch need {
    case .permission(let name, _, _): Button("Enable") { s.permissions(name) }.buttonStyle(style)
    case .model: Button("Try again") { s.warm() }.buttonStyle(style)
    case .draft(let draft):
      if main {
        Button(DraftWords.command(draft.kind)) { s.salvage(draft) }.buttonStyle(style)
          .disabled(!s.canSalvage).help(DraftWords.help(draft.kind))
        if sure == draft.id {
          Button("Keep") { sure = nil }.buttonStyle(.quiet)
          Button("Delete for good") { drafts.delete(draft) }.buttonStyle(.danger)
        } else {
          Button("Delete") { sure = draft.id }.buttonStyle(.quiet)
        }
        if links {
          Spacer(minLength: 0)
          Button("Open Drafts") { s.goTo(.drafts) }.buttonStyle(.plainText)
        }
      } else {
        Button("Open Drafts") { s.goTo(.drafts) }.buttonStyle(style)
      }
    case .prompt:
      if main {
        Button("Open it") { s.openShelf() }.buttonStyle(style).disabled(s.phase != .idle || s.pasting)
          .help("Shows it above the Dock, to add to it or drag it out")
      }
      Keycap(s.pasteLabel)
    case .clearing:
      Button("Open Settings") {
        s.goTo(.settings, section: SettingsSection.storage.rawValue, setting: "Clearing")
      }.buttonStyle(style)
      if main {
        Button("Got it") { s.noticedClearing() }.buttonStyle(.quiet)
      } else {
        Button {
          s.noticedClearing()
        } label: {
          Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
        }.buttonStyle(.look(.plain, small: true)).help("Got it").accessibilityLabel("Got it")
      }
    case .suggestion(let term):
      Button("Add to Dictionary") {
        s.library.terms.append(term)
        s.save()
      }.buttonStyle(style)
      Button {
        s.library.preferences.ignoredTerms = (s.library.preferences.ignoredTerms ?? []) + [HomeFacts.key(term)]
        s.save()
      } label: {
        Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
      }.buttonStyle(.look(.plain, small: true)).help("Don’t suggest this again")
        .accessibilityLabel("Don’t suggest \(term.written) again")
    }
  }
  private func title(_ need: HomeNeed) -> String {
    switch need {
    case .permission(_, let title, _): return title
    case .model: return "The speech model did not load"
    case .draft(let draft): return DraftWords.story(draft)
    case .prompt(let shelf):
      let count = shelf.shots.count
      return count == 0
        ? "A prompt is ready to paste"
        : "A prompt with \(count == 1 ? "a picture" : "\(count) pictures") is ready to paste"
    case .suggestion(let term): return "Always write “\(term.written)” this way?"
    case .clearing(let limits): return HoldWords.news(limits)
    }
  }
  private func detail(_ need: HomeNeed) -> String {
    switch need {
    case .permission(_, _, let detail): return detail
    case .model: return "Dictation waits for it."
    case .draft(let draft):
      let what = draft.kind == .video ? "of video" : "of speech"
      return "\(DraftWords.length(draft.seconds)) \(what), kept in Drafts for 7 days"
    case .prompt(let shelf): return shelf.words.isEmpty ? "No words" : shelf.words
    case .suggestion(let term): return "You corrected “\(term.spoken)” more than once"
    case .clearing: return "Old pictures, videos and Magic Captures go to the Trash. Pinned ones stay."
    }
  }
}
/// How a draft is described. The Drafts page and Home say the same.
enum DraftWords {
  static func story(_ draft: Draft) -> String {
    let what = draft.kind == .speech ? "recording" : draft.kind == .magic ? "Magic Capture" : "video"
    let when = SnapList.day(draft.made) == "Today"
      ? "at " + draft.made.formatted(date: .omitted, time: .shortened)
      : SnapList.day(draft.made) == "Yesterday" ? "yesterday" : "on " + SnapList.day(draft.made)
    switch draft.reason {
    case .cancelled: return "You cancelled a \(what) \(when)"
    case .noWords: return "No words were heard in a \(what) \(when)"
    case .interrupted: return "The microphone was lost in a \(what) \(when)"
    case .failed: return "A \(what) could not be written down \(when)"
    case .leftOpen: return "A \(what) was cut off \(when)"
    }
  }
  static func length(_ seconds: Double) -> String {
    let all = Int(seconds.rounded())
    return all < 60 ? "\(all) s" : all % 60 == 0 ? "\(all / 60) min" : "\(all / 60) min \(all % 60) s"
  }
  static func command(_ kind: Draft.Kind) -> String {
    switch kind {
    case .speech: return "Turn into words"
    case .magic: return "Turn into a prompt"
    case .video: return "Save the video"
    }
  }
  static func help(_ kind: Draft.Kind) -> String {
    switch kind {
    case .speech: return "Transcribe it, copy the words and add them to History"
    case .magic: return "Transcribe it and hold it with its pictures, ready to paste"
    case .video: return "Move it to your snaps"
    }
  }
}

// MARK: Happening now

private struct NowCard: View {
  @ObservedObject var s: Studio
  @ViewState private var microphone = ""
  @MainActor static func running(_ s: Studio) -> Int {
    [s.phase != .idle, s.snapState == .filming || s.snapState == .saving, s.installing != nil, s.warming,
     s.demo != nil].filter { $0 }.count
  }
  var body: some View {
    Card {
      Text("Happening now").font(.heading)
      if s.phase != .idle { recording }
      if s.snapState == .filming || s.snapState == .saving { video }
      if let id = s.installing {
        let model = s.models.first { $0.id == id }
        VStack(alignment: .leading, spacing: 9) {
          line("Downloading \(model?.name ?? "a model")", model?.size ?? "")
          BusyBar()
        }
      }
      if s.warming { line("Loading the models", "This takes a moment after a start.") }
      if s.demo != nil { line("Recording a demo", "Click Finish at the top of the screen.") }
      if Self.running(s) == 0 { Text("Nothing is running.").foregroundStyle(muted) }
      VStack(spacing: 0) {
        fact("Speech model", s.ready ? "Ready" : s.warming ? "Loading" : "Not loaded")
        if !microphone.isEmpty { fact("Microphone", microphone) }
        if !s.notice.isEmpty {
          Hairline()
          Text(s.notice).font(.small).foregroundStyle(muted).padding(.top, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      Spacer(minLength: 0)
    }.task(id: ["\(s.phase)", s.chosen(.microphone)?.id ?? "", s.inputs.macMicrophone, "\(s.inputs.microphones.count)"]) {
      microphone = (s.phase == .idle ? nil : s.recorder.microphone) ?? s.inputName(.microphone)
    }
  }
  private func line(_ title: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).fontWeight(.semibold).lineLimit(1)
      if !detail.isEmpty { Text(detail).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true) }
    }
  }
  private func fact(_ name: String, _ value: String) -> some View {
    VStack(spacing: 0) {
      Hairline()
      HStack(spacing: 10) {
        Text(name)
        Spacer(minLength: 0)
        Text(value).foregroundStyle(muted).truncationMode(.middle)
      }.lineLimit(1).frame(height: 36)
    }.accessibilityElement(children: .combine)
  }
  private var recording: some View {
    VStack(alignment: .leading, spacing: 11) {
      HStack(spacing: 10) {
        if s.phase == .recording || s.phase == .paused {
          HomeWave(meter: s.meter, active: s.phase == .recording && !s.cancelling)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(
            s.cancelling
              ? "Keep this recording?"
              : s.phase == .transcribing
                ? "Writing down your words"
                : s.phase == .cleaning
                  ? "Cleaning up" : s.phase == .paused ? "Paused" : s.agentTake ? "Magic Capture" : "Listening"
          ).fontWeight(.semibold)
          Text(timeText(Double(s.elapsedSeconds))).monospacedDigit().foregroundStyle(muted)
        }
      }
      // Two rows at most, because the card is narrow.
      HStack(spacing: 7) {
        if s.cancelling {
          Button(s.keepTitle) { s.keep() }.buttonStyle(.look(.main, small: true))
          Button("Save draft") { s.saveDraft() }.buttonStyle(.look(.quiet, small: true))
          Button("Discard") { s.discard() }.buttonStyle(.look(.danger, small: true))
        } else {
          if s.phase == .recording || s.phase == .paused {
            Button("Finish") { s.act(.toggle) }.buttonStyle(.look(.main, small: true))
            Button(s.phase == .paused ? "Resume" : "Pause") { s.act(.pause) }
              .buttonStyle(.look(.quiet, small: true))
          }
          Button("Cancel") { s.act(.cancel) }.buttonStyle(.look(.quiet, small: true))
        }
      }
    }
  }
  private var video: some View {
    VStack(alignment: .leading, spacing: 11) {
      line(
        s.snapState == .saving ? "Saving the video" : s.snapAsks ? "Keep this video?" : "Recording the screen",
        timeText(Double(s.snapSeconds)))
      if s.snapState == .filming {
        HStack(spacing: 7) {
          if s.snapAsks {
            Button(s.keepTitle) { s.keep() }.buttonStyle(.look(.main, small: true))
            Button("Save draft") { s.saveDraft() }.buttonStyle(.look(.quiet, small: true))
            Button("Discard") { s.discard() }.buttonStyle(.look(.danger, small: true))
          } else {
            Button("Finish") { s.finishSnap() }.buttonStyle(.look(.main, small: true))
            Button("Cancel") { s.cancelSnap() }.buttonStyle(.look(.quiet, small: true))
          }
        }
      }
    }
  }
}
private struct HomeWave: View {
  @ObservedObject var meter: LevelMeter
  let active: Bool
  var body: some View {
    HStack(spacing: 2.5) {
      ForEach(Array(meter.levels.suffix(12).enumerated()), id: \.offset) { _, level in
        Capsule().fill(active ? liveGreen : dim).frame(width: 2.5, height: 3 + (active ? level : 0) * 25)
      }
    }.frame(height: 28).accessibilityHidden(true)
  }
}
/// Work with no known end. macOS does not say how far a download is, so neither do we.
struct BusyBar: View {
  @Environment(\.accessibilityReduceMotion) private var still
  var body: some View {
    GeometryReader { box in
      TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { clock in
        let part = still ? 0.3 : clock.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
        Capsule().fill(liveGreen).frame(width: box.size.width * 0.36)
          .offset(x: box.size.width * (part * 1.36 - 0.36))
      }
    }.frame(height: 3).background(raised).clipShape(Capsule()).accessibilityHidden(true)
  }
}

// MARK: Just captured

private struct JustCaptured: View {
  @ObservedObject var s: Studio
  @ObservedObject var names: CaptureNames
  let items: [Capture]
  let select: (UUID) -> Void
  var body: some View {
    Card {
      HStack {
        Text("Just captured").font(.heading)
        Spacer()
        if !items.isEmpty {
          Button("See all") {
            s.driveItem = nil
            s.goTo(.drive)
          }.buttonStyle(.look(.plain, small: true)).padding(.vertical, -6).padding(.trailing, -6)
        }
      }
      if items.isEmpty {
        Text("What you say, circle, snap and film shows up here. It stays on this Mac.")
          .foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
      }
      VStack(spacing: 0) {
        ForEach(items) { item in
          Hairline()
          CaptureLine(s: s, names: names, item: item)
        }
      }
      Spacer(minLength: 0)
    }
  }
}
/// One capture on one line. A click opens it, and Copy shows when the pointer is on it.
struct CaptureLine: View {
  @ObservedObject var s: Studio
  @ObservedObject var names: CaptureNames
  let item: Capture
  @ViewState private var hovering = false
  @ViewState private var copied = false
  var body: some View {
    let row = HStack(spacing: 11) {
      Button {
        s.open(.capture(item.id))
      } label: {
        HStack(spacing: 11) {
          CaptureThumb(item: item).frame(width: 44, height: 30).clipShape(RoundedRectangle(cornerRadius: 6))
          Text(names.name(item)).lineLimit(1)
          Spacer(minLength: 0)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityAction(named: "Copy") { _ = DriveActions.copy(item, s) }
      if hovering || copied {
        Button(copied ? "Copied" : "Copy") {
          copied = DriveActions.copy(item, s)
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
        }.buttonStyle(.look(.quiet, small: true))
      } else {
        Text(SnapList.caption(item.made)).foregroundStyle(muted).lineLimit(1).fixedSize()
      }
    }.frame(height: 43).onHover { hovering = $0 }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("\(names.name(item)), \(DriveList.kind(item)), \(SnapList.caption(item.made))")
    if case .snap(let snap) = item { row.dragsSnap(snap) } else { row }
  }
}
/// The picture of a capture, or its icon when it has none.
struct CaptureThumb: View {
  let item: Capture
  @ViewState private var image: NSImage?
  init(item: Capture) {
    self.item = item
    _image = ViewState(initialValue: Self.file(item).flatMap(SnapPictures.ready))
  }
  static func file(_ item: Capture) -> Snap? {
    switch item {
    case .words: return nil
    case .snap(let snap): return snap
    case .prompt(let shelf, _): return shelf.shots.first.map(file)
    }
  }
  static func file(_ shot: Shot) -> Snap {
    Snap(
      url: shot.url, kind: Snap.Kind(rawValue: shot.url.pathExtension.lowercased()) ?? .picture,
      made: .distantPast)
  }
  var body: some View {
    raised.overlay {
      if let image {
        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
      } else {
        Image(systemName: item.fits(.words) ? "mic" : DriveList.icon(item)).font(.system(size: 12))
          .foregroundStyle(muted)
      }
    }.clipped().accessibilityHidden(true)
      .task(id: item.id) { if let file = Self.file(item) { image = await SnapPictures.load(file) } }
  }
}

// MARK: The day

/// Everything captured today, where it happened in the day.
private struct DayStrip: View {
  @ObservedObject var s: Studio
  @ObservedObject var names: CaptureNames
  let items: [Capture], now: Date
  private static let left: CGFloat = 74, top: CGFloat = 26, row: CGFloat = 38
  @ViewState private var width: CGFloat = 760
  @ViewState private var open: String?
  private enum Lane: String, CaseIterable { case words = "Words", magic = "Magic", snaps = "Snaps" }
  var body: some View {
    let span = DayPlan.span(items.map(\.made), now: now)
    let room = max(100, width - Self.left)
    let height = Self.top + Self.row * 3 + 6
    let at = { (hour: Double) in
      Self.left + CGFloat((hour - Double(span.lowerBound)) / Double(span.count - 1)) * room
    }
    let nowX = at(DayPlan.hour(now))
    Card {
      HStack {
        Text("Today").font(.heading)
        Spacer()
        Text(now.formatted(.dateTime.weekday(.wide).day().month(.wide))).font(.small).foregroundStyle(muted)
      }
      ZStack(alignment: .topLeading) {
        Later().stroke(rule, lineWidth: 1).frame(width: max(0, width - nowX), height: height - Self.top)
          .clipped().offset(x: nowX, y: Self.top)
        ForEach(DayPlan.labels(span, room: room), id: \.self) { hour in
          Rectangle().fill(rule).frame(width: 1, height: height - Self.top).offset(x: at(Double(hour)), y: Self.top)
          // The time now has its own label, and the two would cover each other.
          if !(nowX - 56..<nowX + 70).contains(at(Double(hour))) {
            Text(Self.label(hour)).font(.system(size: 11.5)).monospacedDigit().foregroundStyle(dim)
              .offset(x: at(Double(hour)), y: 4)
          }
        }
        Rectangle().fill(pale).frame(width: 1.5, height: height - 4).offset(x: nowX, y: 4)
        ForEach(Array(Lane.allCases.enumerated()), id: \.element) { index, lane in
          let y = Self.top + CGFloat(index) * Self.row + 4
          Text(lane.rawValue).foregroundStyle(muted).frame(height: 30).offset(y: y)
          ForEach(groups(lane, at, end: nowX - 4)) { group in
            Button {
              if group.items.count == 1 { s.open(.capture(group.id)) } else { open = group.id }
            } label: {
              mark(lane, group.items).frame(height: 30).contentShape(Rectangle())
            }.buttonStyle(.plain).help(title(group)).accessibilityLabel(title(group))
              .popover(isPresented: Binding(get: { open == group.id }, set: { if !$0 { open = nil } })) {
                ScrollView {
                  VStack(spacing: 0) {
                    ForEach(group.items.reversed()) { CaptureLine(s: s, names: names, item: $0) }
                  }.padding(.horizontal, 12).padding(.vertical, 6)
                }.frame(width: 320, height: min(300, CGFloat(group.items.count) * 43 + 12))
                  .foregroundStyle(ink).font(.words)
              }
              .offset(x: group.x, y: y)
          }
        }
        Text(now.formatted(date: .omitted, time: .shortened)).font(.system(size: 11.5, weight: .semibold))
          .monospacedDigit().foregroundStyle(onPale).fixedSize().padding(.horizontal, 7).frame(height: 18)
          .background(pale, in: RoundedRectangle(cornerRadius: 5))
          .alignmentGuide(.leading) { nowX + $0.width > width ? $0.width - nowX : -nowX }
          .offset(y: 3)
      }.frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
  }
  private static func label(_ hour: Int) -> String {
    let date = Calendar.current.date(bySettingHour: hour % 24, minute: 0, second: 0, of: Date()) ?? Date()
    return date.formatted(date: .omitted, time: .shortened)
  }
  private func groups(_ lane: Lane, _ at: (Double) -> CGFloat, end: CGFloat) -> [DayPlan.Group] {
    let mine = items.filter { item in
      switch item {
      case .words: return lane == .words
      case .prompt: return lane == .magic
      case .snap: return lane == .snaps
      }
    }.reversed()
    return DayPlan.groups(
      Array(mine), x: { at(DayPlan.hour($0.made)) },
      width: { Self.size(lane, $0) }, from: Self.left, to: end)
  }
  private func title(_ group: DayPlan.Group) -> String {
    group.items.count == 1
      ? "\(names.name(group.items[0])), \(SnapList.caption(group.items[0].made))"
      : "\(group.items.count) captures from \(SnapList.caption(group.items[0].made))"
  }
  /// More words, more bars. Their heights say nothing, so they come from the capture itself.
  private static func bars(_ items: [Capture]) -> Int {
    let seconds = items.reduce(0.0) { sum, item in
      if case .words(let entry) = item { return sum + entry.seconds }
      return sum
    }
    return min(24, 3 + Int(seconds / 8))
  }
  private static func size(_ lane: Lane, _ items: [Capture]) -> CGFloat {
    if lane == .words { return CGFloat(bars(items)) * 5 }
    return 32 + 18 * CGFloat(pictures(items).count - 1) + (items.count > 3 ? 24 : 0)
  }
  /// The newest three that have a picture, or the capture itself.
  private static func pictures(_ items: [Capture]) -> [Capture] {
    if items.count == 1, case .prompt(let shelf, _) = items[0], shelf.shots.count > 1 {
      return shelf.shots.prefix(3).map { .snap(CaptureThumb.file($0)) }
    }
    return Array(items.suffix(3))
  }
  @ViewBuilder private func mark(_ lane: Lane, _ items: [Capture]) -> some View {
    if lane == .words {
      let seed = items[0].id.utf8.map(Int.init)
      HStack(spacing: 2.5) {
        ForEach(0..<Self.bars(items), id: \.self) { index in
          Capsule().fill(muted).frame(width: 2.5, height: 5 + CGFloat(seed[index % seed.count] * (index + 3) % 17))
        }
      }
    } else {
      HStack(spacing: 5) {
        HStack(spacing: -14) {
          ForEach(Self.pictures(items)) { item in
            CaptureThumb(item: item).frame(width: 32, height: 22).clipShape(RoundedRectangle(cornerRadius: 5))
              .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(strongRule))
              .background(cardFill, in: RoundedRectangle(cornerRadius: 6).inset(by: -1.5))
          }
        }
        if items.count > 3 { Text("\(items.count)").font(.system(size: 11)).foregroundStyle(muted) }
      }
    }
  }
}
/// Slanted lines over the part of the day that has not come yet.
private struct Later: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    for x in stride(from: rect.minX - rect.height, to: rect.maxX, by: 11) {
      path.move(to: CGPoint(x: x, y: rect.maxY))
      path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
    }
    return path
  }
}
