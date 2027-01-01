import AppKit
import SwiftUI

extension View {
  func dataRemovalAlert(_ pending: Binding<DataRemoval?>, studio: Studio) -> some View {
    alert(pending.wrappedValue?.title ?? "Delete?", isPresented: Binding(
      get: { pending.wrappedValue != nil }, set: { if !$0 { pending.wrappedValue = nil } }),
      presenting: pending.wrappedValue) { choice in
        Button("Cancel", role: .cancel) {}
        Button("Delete", role: .destructive) { studio.remove(choice) }
      } message: { choice in Text(choice.detail) }
  }
}

struct StoragePanel: View {
  @ObservedObject var s: Studio
  @ViewState private var usage = StorageUsage()
  @ViewState private var events = [DiagnosticLine]()
  @ViewState private var removal: DataRemoval?
  @ViewState private var refresh = 0
  /// A stricter choice that waits for a yes.
  @ViewState private var stricter: (limits: HoldRule.Limits, count: Int)?
  private func choose(_ limits: HoldRule.Limits) {
    if let count = s.askHolds(limits) { stricter = (limits, count) }
  }
  private var clearing: some View {
    let limits = s.library.preferences.holds
    return SettingGroup("Clearing", note: HoldWords.note) {
      limitRow(
        "Keep the newest",
        Binding(get: { limits.count }, set: { choose(.init(count: $0, days: limits.days)) }),
        HoldWords.countChoices.map { ($0, HoldWords.count($0)) })
      limitRow(
        "For at most",
        Binding(get: { limits.days }, set: { choose(.init(count: limits.count, days: $0)) }),
        HoldWords.dayChoices.map { ($0, HoldWords.days($0)) })
    }.alert(
      HoldWords.question(stricter?.count ?? 0),
      isPresented: Binding(get: { stricter != nil }, set: { if !$0 { stricter = nil } }),
      presenting: stricter
    ) { wanted in
      Button("Cancel", role: .cancel) {}
      Button("Move to Trash", role: .destructive) { s.setHolds(wanted.limits) }
    } message: { _ in
      Text("Pinned ones stay. You can put them back from the Trash.")
    }
  }
  /// The choices go under the name where the window is too narrow for both.
  private func limitRow(_ title: String, _ value: Binding<Int?>, _ options: [(Int?, String)]) -> some View {
    ViewThatFits(in: .horizontal) {
      SettingRow(title) { Choices(title, selection: value, options) }
      VStack(alignment: .leading, spacing: 8) {
        SettingLabel(title: title, detail: "", listed: true)
        Choices(title, selection: value, options)
      }
    }
  }
  private func size(_ bytes: Int) -> String {
    bytes == 0 ? "0 bytes" : ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
  }
  private func line(_ name: String, _ bytes: Int) -> some View {
    HStack {
      Text(name).foregroundStyle(muted)
      Spacer(minLength: 12)
      Text(size(bytes)).monospacedDigit()
    }.font(.words).accessibilityElement(children: .combine)
  }
  private func removes(_ name: String, _ detail: String, _ choice: DataRemoval, off: Bool) -> some View {
    SettingRow(name, detail, listed: false) {
      Button("Delete all…") { removal = choice }.buttonStyle(.danger).disabled(off)
        .accessibilityLabel("Delete all: \(name)")
    }
  }
  var body: some View {
    let entries = s.library.entries, learned = entries.filter(\.approved).count
    VStack(alignment: .leading, spacing: 24) {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Local storage").font(.heading).accessibilityAddTraits(.isHeader).id("Local storage")
            .background { Color.clear.preference(key: SettingTitles.self, value: ["Local storage"]) }
          Spacer()
          Button { refresh += 1 } label: { Image(systemName: "arrow.clockwise") }
            .buttonStyle(.look(.plain, small: true)).help("Refresh storage and logs")
            .accessibilityLabel("Refresh storage and logs")
        }
        Card {
          HStack {
            Text("Total file size").font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 12)
            Text(size(usage.total)).font(.system(size: 13, weight: .semibold)).monospacedDigit()
          }.accessibilityElement(children: .combine)
          Hairline()
          line("Retained audio", usage.recordings)
          line("History, dictionary, settings and feedback", usage.library)
          line("Diagnostic logs", usage.logs)
          line("Temporary audio", usage.temporary)
          line("Magic Captures", usage.prompts)
          line("Snaps", usage.snaps)
          line("Drafts", usage.drafts)
          line("Feature demos", usage.demos)
          line("Installed and bundled models", usage.models)
        }
      }
      clearing
      SettingGroup("Delete") {
        removes(
          "Retained audio", "The sound you kept. The words stay", .allAudio,
          off: usage.recordings == 0 || !s.canChangeData)
        removes(
          "Dictations",
          "\(entries.count) saved, \(learned) approved as training examples", .allEntries,
          off: (entries.isEmpty && usage.recordings == 0) || !s.canChangeData)
        removes(
          "Drafts", "Recordings that wait to be turned into something", .allDrafts,
          off: s.drafts.drafts.isEmpty || !s.canChangeData)
      }
      SettingGroup(
        "Diagnostics",
        note:
          "Logs hold timing, model, permissions, errors and paste outcomes. Never your words, the clipboard or audio. A log starts over at 512 KiB, and one older file is kept."
      ) {
        SettingSwitch(
          "Keep local diagnostic logs", "They help to find out what went wrong",
          isOn: Binding(
            get: { s.library.preferences.diagnosticLogging ?? true },
            set: {
              s.library.preferences.diagnosticLogging = $0
              s.save()
            }))
        SettingRow("Log files", "Only on this Mac", listed: false) {
          Button("Show log files") { NSWorkspace.shared.open(s.diagnostics.directory) }
            .buttonStyle(.quiet).disabled(usage.logs == 0)
          Button("Clear logs…") { removal = .logs }.buttonStyle(.danger).disabled(usage.logs == 0)
        }
        if !events.isEmpty {
          DisclosureGroup {
            VStack(alignment: .leading, spacing: 5) {
              ForEach(Array(events.enumerated()), id: \.offset) { _, event in
                HStack(alignment: .top) {
                  Text(event.time.formatted(date: .omitted, time: .standard)).foregroundStyle(muted)
                  Text(event.event.rawValue)
                  Spacer()
                  Text(
                    [event.outcome, event.milliseconds.map { "\($0) ms" }].compactMap { $0 }
                      .joined(separator: ", ")
                  ).foregroundStyle(muted)
                }.font(.system(size: 11.5, design: .monospaced))
              }
            }.padding(.top, 8)
          } label: {
            Text("Recent events").font(.system(size: 13, weight: .medium))
          }
        }
      }
    }.dataRemovalAlert($removal, studio: s)
      .task(id: [refresh, s.dataRevision]) {
        let root = s.root, resources = s.resources, diagnostics = s.diagnostics
        let prompts = s.shelfFolder.root, snaps = s.snaps.snaps.map(\.url)
        let result = await Task.detached(priority: .utility) {
          (StorageUsage.measure(root: root, resources: resources, prompts: prompts, snaps: snaps), diagnostics.recent())
        }.value
        guard !Task.isCancelled else { return }
        usage = result.0
        events = result.1
      }
  }
}

struct FeedbackPage: View {
  @ViewState private var receipts: [UUID: FeedbackReceipt] = [:]
  @ViewState private var previous = Set<String>()
  @AppStorage("seenFeedbackFixes") private var seen = ""
  @ObservedObject var s: Studio
  @ViewState private var draft = ""
  @ViewState private var category = "Idea"
  @ViewState private var removal: DataRemoval?
  var body: some View {
    let notes = s.library.feedback ?? []
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        PageHead(s: s)
        Card {
          Text("Leave a note about OpenCapture, here, or with the light bulb in the widget or the menu bar. Notes are saved on this Mac.")
            .font(.words).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
          Choices("Category", selection: $category, ["Idea", "Problem", "Other"].map { ($0, $0) })
          TextEditor(text: $draft).font(.words).scrollContentBackground(.hidden)
            .padding(.vertical, 8).padding(.horizontal, 5).frame(height: 110)
            .background(backdrop, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(rule).allowsHitTesting(false))
            .accessibilityLabel("Feedback note").unsaved("feedback", !draft.isEmpty, s)
          HStack(spacing: 12) {
            if draft.count > 3500 {
              Text("\(draft.count) of 4000 characters").font(.small).monospacedDigit()
                .foregroundStyle(draft.count > 4000 ? alarm : muted)
            }
            Spacer()
            Button("Save feedback") { if s.note(draft, category: category) { draft = "" } }
              .buttonStyle(.main)
              .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.count > 4000)
          }
        }
        let fixes = notes.filter { receipts[$0.id]?.shipped == true && !previous.contains($0.id.uuidString) }
        if !fixes.isEmpty {
          SettingGroup("Fixed since your last visit") {
            ForEach(fixes) { note in
              Text(note.text).lineLimit(2).font(.words)
              Text(receipts[note.id]?.label ?? "").font(.small).foregroundStyle(dim)
            }
          }
        }
        if !notes.isEmpty {
          SettingGroup("Your notes") {
            ForEach(notes) { note in
              HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                  HStack(spacing: 8) {
                    Text(note.category).font(.system(size: 13, weight: .medium))
                    Text(note.date.formatted(date: .abbreviated, time: .shortened)).font(.small)
                      .foregroundStyle(dim)
                  }
                  let receipt = receipts[note.id]
                  HStack {
                    Text(receipt?.label ?? "Saved locally")
                    if let owner = receipt?.owner { Text("· " + owner) }
                    if let link = receipt?.link, let issue = receipt?.issue { Link(issue, destination: link) }
                  }.font(.small).foregroundStyle(muted)
                  if let reason = receipt?.reason { Text(reason).font(.small).foregroundStyle(dim) }
                  Text(note.text).font(.words).foregroundStyle(muted).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Button { removal = .note(note.id) } label: { Image(systemName: "trash") }
                  .buttonStyle(.look(.plain, small: true)).help("Delete feedback")
                  .accessibilityLabel("Delete this note")
              }
            }
          }
        }
      }.frame(maxWidth: 760, alignment: .leading).padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
    }.foregroundStyle(ink).dataRemovalAlert($removal, studio: s)
      .task {
        previous = Set(seen.components(separatedBy: ","))
        let file = s.root.appendingPathComponent("feedback-results.json")
        while !Task.isCancelled {
          if let report = FeedbackReceipt.read(file) {
            receipts = report
            seen = (s.library.feedback ?? []).filter { report[$0.id]?.shipped == true }
              .map { $0.id.uuidString }.joined(separator: ",")
          }
          do { try await Task.sleep(for: .seconds(15)) } catch { return }
        }
      }
  }
}
