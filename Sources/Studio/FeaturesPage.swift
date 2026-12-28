import AVFoundation
import AppKit
import SwiftUI

/// The `?` next to a page's title. It opens the feature that explains the page.
struct PageHelp: View {
  @ObservedObject var s: Studio
  var body: some View {
    if s.page != .features {
      Button {
        s.explain(s.page.feature)
      } label: {
        Image(systemName: "questionmark.circle").font(.system(size: 17)).foregroundStyle(fern)
          .frame(width: 32, height: 32).contentShape(Rectangle())
      }.buttonStyle(.plain).help("How \(s.page.rawValue) works")
        .accessibilityLabel("How \(s.page.rawValue) works")
    }
  }
}

/// Everything OpenSpeech can do, from FeatureCatalog.
struct FeaturesPage: View {
  @ObservedObject var s: Studio
  @ObservedObject var demos: DemoStore
  @ViewState var search: String
  init(s: Studio, search: String = "") {
    self.s = s
    demos = s.demos
    _search = ViewState(initialValue: search)
  }
  var body: some View {
    let keys = s.featureKeys
    let typed = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let found = typed.isEmpty ? FeatureCatalog.all : FeatureCatalog.find(typed, keys: keys)
    VStack(alignment: .leading, spacing: 12) {
      TextField("Search features", text: $search).textFieldStyle(.roundedBorder)
        .controlSize(.large).padding(.horizontal, 24)
      ScrollViewReader { scroll in
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            if found.isEmpty {
              Text("Nothing found. Try other words.").foregroundStyle(muted).padding(.top, 8)
            }
            ForEach(FeatureTopic.allCases, id: \.self) { topic in
              let here = found.filter { $0.topic == topic }
              if !here.isEmpty { group(topic, here, keys) }
            }
          }.padding(.horizontal, 24).padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { reveal(scroll, in: found, at: .top) }
        .onChange(of: s.openFeature) { reveal(scroll, in: found) }
      }
    }.padding(.top, 20)
  }
  /// Something else asked for a feature, so a search must not hide it. A row that was clicked
  /// moves only as far as it has to.
  private func reveal(_ scroll: ScrollViewProxy, in found: [Feature], at anchor: UnitPoint? = nil) {
    guard let slug = s.openFeature else { return }
    if !found.contains(where: { $0.slug == slug }) { search = "" }
    // After the row has its new height.
    DispatchQueue.main.async { scroll.scrollTo(slug, anchor: anchor) }
  }
  private func group(_ topic: FeatureTopic, _ features: [Feature], _ keys: [String: String])
    -> some View
  {
    VStack(alignment: .leading, spacing: 8) {
      Text(topic.rawValue.uppercased())
        .font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1.15)
        .foregroundStyle(muted).accessibilityAddTraits(.isHeader)
      VStack(spacing: 0) {
        ForEach(features) { feature in
          if feature.slug != features[0].slug { Divider().overlay(rule) }
          FeatureRow(s: s, feature: feature, clip: demos.clips[feature.slug], keys: keys)
            .id(feature.slug)
        }
      }.background(Color.white.opacity(0.48)).clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(rule).allowsHitTesting(false))
    }
  }
}

private struct FeatureRow: View {
  @ObservedObject var s: Studio
  let feature: Feature, clip: DemoClip?, keys: [String: String]
  private var open: Bool { s.openFeature == feature.slug }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        s.openFeature = open ? nil : feature.slug
      } label: {
        HStack(spacing: 12) {
          Group {
            switch feature.icon {
            case .symbol(let name): Image(systemName: name).font(.system(size: 15))
            case .mode(let mode): ModeIcon(mode: mode, size: 19)
            }
          }.foregroundStyle(fern).frame(width: 24)
          Text(feature.title).font(.system(size: 14, weight: open ? .semibold : .medium))
            .multilineTextAlignment(.leading)
          Spacer(minLength: 8)
          if clip != nil {
            Image(systemName: "play.rectangle").foregroundStyle(muted).help("Has a demo")
          }
          Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
            .foregroundStyle(muted).rotationEffect(.degrees(open ? 180 : 0))
        }.padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 46)
          .contentShape(Rectangle())
      }.buttonStyle(.plain)
        .accessibilityLabel(feature.title + (clip == nil ? "" : ", has a demo"))
        .accessibilityValue(open ? "Open" : "Closed")
      if open { details.padding(.leading, 50).padding(.trailing, 18).padding(.bottom, 18) }
    }
  }
  private var details: some View {
    VStack(alignment: .leading, spacing: 12) {
      words(feature.summary)
      if !feature.highlights.isEmpty {
        VStack(alignment: .leading, spacing: 6) {
          ForEach(feature.highlights, id: \.self) { line in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              Circle().fill(fern.opacity(0.6)).frame(width: 4, height: 4).offset(y: -3)
              words(line)
            }
          }
        }
      }
      Text(feature.age).font(.caption).foregroundStyle(muted)
      if let clip { DemoPlayer(s: s, clip: clip).id(clip.made) }
      HStack(spacing: 8) {
        // Already there: this is the Features page.
        if let page = feature.destination, page != .features {
          Button("Take me there") { s.goTo(page, section: feature.section) }
        }
        if s.demo?.feature == feature.slug {
          ProgressView().controlSize(.small)
          Text(s.demo?.state == .saving ? "Saving the demo" : "Recording the demo")
            .font(.callout).foregroundStyle(muted)
        } else {
          Button {
            s.recordDemo(feature)
          } label: {
            Label(clip == nil ? "Record a demo" : "Record again", systemImage: "record.circle")
          }.disabled(s.demo != nil)
            .help("Films this whole screen until you click Finish. The clip stays on this Mac.")
        }
      }.controlSize(.large)
    }
  }
  private func words(_ text: String) -> some View {
    let filled = FeatureCatalog.fill(text, keys)
    return Text((try? AttributedString(markdown: filled)) ?? AttributedString(filled))
      .font(.system(size: 13)).lineSpacing(3).textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// A demo clip, playing where it is explained.
private struct DemoPlayer: View {
  @ObservedObject var s: Studio
  let clip: DemoClip
  @ViewState private var poster: NSImage?
  @ViewState private var player: AVQueuePlayer?
  @ViewState private var looper: AVPlayerLooper?
  @ViewState private var playing = false
  @ViewState private var sound = false
  @ViewState private var copied = false
  private static let widest = NSSize(width: 460, height: 300)
  var body: some View {
    let size = fitted
    VStack(alignment: .leading, spacing: 8) {
      ZStack {
        Color.black
        if let poster { Image(nsImage: poster).resizable().scaledToFit() }
        if let player { PlayerSurface(player: player) }
      }.frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(rule).allowsHitTesting(false))
        .contentShape(Rectangle())
        .onTapGesture { play(!playing) }
        .onDrag { NSItemProvider(contentsOf: clip.url) ?? NSItemProvider() }
        .accessibilityElement().accessibilityLabel("Demo clip").accessibilityAddTraits(.isButton)
        .overlay(alignment: .bottomLeading) {
          HStack(spacing: 6) {
            control(playing ? "pause.fill" : "play.fill", playing ? "Pause" : "Play") {
              play(!playing)
            }
            control(sound ? "speaker.wave.2.fill" : "speaker.slash.fill",
              sound ? "Turn the sound off" : "Turn the sound on"
            ) {
              sound.toggle()
              player?.isMuted = !sound
            }
          }.padding(8)
        }
      HStack(spacing: 8) {
        Button(copied ? "Copied" : "Copy") { copied = s.copyDemo(clip) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([clip.url]) }
        Button("Delete") { s.deleteDemo(clip) }.help("Moves the clip to the Trash")
      }.controlSize(.large)
    }
    .task {
      let maker = AVAssetImageGenerator(asset: AVURLAsset(url: clip.url))
      maker.appliesPreferredTrackTransform = true
      maker.maximumSize = CGSize(width: 1000, height: 1000)
      if let image = try? await maker.image(at: .zero).image {
        poster = NSImage(cgImage: image, size: .zero)
      }
    }
    .onAppear {
      let queue = AVQueuePlayer()
      queue.isMuted = true
      looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: clip.url))
      player = queue
      play(!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    .onDisappear {
      player?.pause()
      looper?.disableLooping()
      (player, looper, playing) = (nil, nil, false)
    }
    // A closed window keeps its views, and the clip would go on playing in it.
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) {
      if ($0.object as? NSWindow)?.canBecomeMain == true { play(false) }
    }
    // A loop left running would be in the next demo, and heard in the next recording.
    .onChange(of: s.demo != nil || s.phase != .idle) { _, busy in if busy { play(false) } }
  }
  private var fitted: NSSize {
    guard let real = poster?.size, real.width > 0, real.height > 0 else {
      return NSSize(width: Self.widest.width, height: 288)
    }
    let scale = min(Self.widest.width / real.width, Self.widest.height / real.height)
    return NSSize(width: (real.width * scale).rounded(), height: (real.height * scale).rounded())
  }
  private func play(_ on: Bool) {
    playing = on
    if on { player?.play() } else { player?.pause() }
  }
  private func control(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: icon).font(.system(size: 12)).foregroundStyle(.white)
        .frame(width: 32, height: 32).background(.black.opacity(0.6), in: Circle())
        .contentShape(Circle())
    }.buttonStyle(.plain).help(name).accessibilityLabel(name)
  }
}
private struct PlayerSurface: NSViewRepresentable {
  let player: AVPlayer
  /// Clicks and drags belong to the view around it.
  final class Surface: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }
  func makeNSView(context: Context) -> NSView {
    let view = Surface()
    let layer = AVPlayerLayer(player: player)
    layer.videoGravity = .resizeAspect
    view.layer = layer
    view.wantsLayer = true
    return view
  }
  func updateNSView(_ view: NSView, context: Context) {
    (view.layer as? AVPlayerLayer)?.player = player
  }
}
