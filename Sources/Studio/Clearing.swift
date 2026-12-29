import DictationCore
import Foundation

/// What clearing remembers, in `Hold.json` next to the pins.
struct HoldLedger: Codable, Equatable {
  /// When clearing first ran on this Mac.
  var since: Date
  /// What was moved to the Trash, and when. One that shows up again was put back, and stays.
  var cleared = [String: Date]()
  /// How long an entry is remembered after its capture is gone.
  static let memory = 365 * HoldRule.day

  static func read(_ file: URL) -> HoldLedger? {
    guard let data = try? Data(contentsOf: file) else { return nil }
    return try? JSONDecoder().decode(HoldLedger.self, from: data)
  }
  func write(_ file: URL) throws {
    try Files.dir(file.deletingLastPathComponent())
    try JSONEncoder().encode(self).write(to: file, options: .atomic)
    try? Files.fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }
}

extension Preferences {
  /// 0 is stored for no limit, so that nil stays the standard choice.
  var holds: HoldRule.Limits {
    get {
      func limit(_ chosen: Int?, _ standard: Int?) -> Int? {
        guard let chosen else { return standard }
        return chosen > 0 ? chosen : nil
      }
      return HoldRule.Limits(
        count: limit(holdCount, HoldRule.Limits.standard.count),
        days: limit(holdDays, HoldRule.Limits.standard.days))
    }
    set {
      holdCount = newValue.count == HoldRule.Limits.standard.count ? nil : newValue.count ?? 0
      holdDays = newValue.days == HoldRule.Limits.standard.days ? nil : newValue.days ?? 0
    }
  }
}

/// The words people read about clearing.
enum HoldWords {
  static let countChoices: [Int?] = [25, 50, 100, 250, nil]
  static let dayChoices: [Int?] = [1, 3, 7, 30, 90, nil]
  static let note = "Pictures, videos and Magic Captures that are not pinned. Older ones go to the Trash."
  static let change = "Change this in Settings → Storage"
  static func count(_ value: Int?) -> String { value.map { "\($0)" } ?? "No limit" }
  static func days(_ value: Int?) -> String {
    value.map { $0 == 1 ? "1 day" : "\($0) days" } ?? "No limit"
  }
  /// The first note about it.
  static func news(_ limits: HoldRule.Limits) -> String {
    if let days = limits.days { return "Captures now clear after \(Self.days(days))" }
    return "Only the newest \(limits.count ?? 0) captures now stay"
  }
  static func question(_ count: Int) -> String {
    "Move \(count) \(count == 1 ? "capture" : "captures") to the Trash?"
  }
  /// How long one capture still has, by the calendar.
  static func left(_ until: Date, now: Date, calendar: Calendar = .current) -> String {
    let days = calendar.dateComponents(
      [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: until)).day ?? 0
    return days <= 0 ? "Goes today" : days == 1 ? "1 day left" : "\(days) days left"
  }
  /// When the oldest leaves, if that is within a day.
  static func next(_ until: Date?, now: Date, calendar: Calendar = .current) -> String? {
    guard let until, until.timeIntervalSince(now) <= HoldRule.day else { return nil }
    let today = until <= now || calendar.isDate(until, inSameDayAs: now)
    return today ? "Oldest goes today" : "Oldest goes tomorrow"
  }
  static func holding(_ held: Int, of limit: Int?) -> String {
    guard let limit else { return "Holding \(held)" }
    // More than the limit, when captures from before the update or in use are still here.
    return held > limit ? "Holding \(held), limit \(limit)" : "Holding \(held) of \(limit)"
  }
}

/// What the Drive shows about clearing.
struct Holding {
  var limits = HoldRule.Limits(count: nil, days: nil)
  var held = 0
  /// Under each picture, video and Magic Capture, by `Capture.id`.
  var labels = [String: String]()
  var next: String?
}

extension Studio {
  var holdFile: URL { root.appendingPathComponent("Hold.json") }

  // MARK: What there is

  private static func place(_ url: URL) -> String { url.resolvingSymlinksInPath().path }

  /// Only what OpenCapture made: the name it gave, in its own folder or with its mark.
  private func isOurs(_ snap: Snap) -> Bool {
    SnapStore.isNamedByUs(snap.name)
      && (snap.url.deletingLastPathComponent().path == snaps.root.path || SnapStore.isMarked(snap.url))
  }
  private func isUsed(_ folder: URL?, by used: Set<String>) -> Bool {
    guard let folder = folder.map(Self.place) else { return true }
    return used.contains { $0 == folder || $0.hasPrefix(folder + "/") }
  }
  private func isHeld(_ prompt: UUID) -> Bool {
    [shelf, pastedShelf, waitingShelf].contains { $0?.id == prompt }
  }
  /// What the Magic Captures that stay use from outside their own folder.
  private func borrowed(_ staying: [Shelf]) -> Set<String> {
    Set(staying.flatMap { prompt in
      prompt.shots.filter { !$0.isIn(prompt.folder) }.map { Self.place($0.url) }
    })
  }
  /// Every picture, video and Magic Capture that OpenCapture made. `staying` are the Magic Captures
  /// that keep what they use.
  private func holdItems(inUse: Set<String>, staying: [Shelf]) -> [HoldRule.Item] {
    let cleared = holdLedger?.cleared ?? [:]
    let used = inUse.union(borrowed(staying))
    let pictures = snaps.snaps.filter(isOurs).map { snap in
      var made = snap.made
      if made > .distantPast, let again = SnapStore.heldFrom(snap.url) { made = max(made, again) }
      return HoldRule.Item(
        id: snap.id, made: made, pinned: snap.pinned, protected: used.contains(Self.place(snap.url)),
        exempt: cleared[snap.id] != nil)
    }
    let magic = prompts.prompts.filter { prompts.owns($0) }.map { prompt in
      HoldRule.Item(
        id: prompt.id.uuidString, made: prompt.made, pinned: prompt.pinned,
        protected: isHeld(prompt.id) || isUsed(prompt.folder, by: used),
        exempt: cleared[prompt.id.uuidString] != nil)
    }
    return pictures + magic
  }
  /// Files and folders that something other than a kept Magic Capture uses right now.
  private func holdInUse() -> Set<String> {
    var urls = [shelf, pastedShelf, waitingShelf, shownPrompt].compactMap { $0 }
      .flatMap { $0.shots.map(\.url) + [$0.folder].compactMap { $0 } }
    urls += drafts.drafts.flatMap { draft in
      draft.pictures.compactMap { $0.file.map { URL(fileURLWithPath: $0) } }
    }
    // A recording that could not be moved to Drafts yet keeps what it had.
    let temporary = root.appendingPathComponent("Temporary")
    let left = (try? Files.fm.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)) ?? []
    urls += left.filter { $0.pathExtension == "json" }.flatMap { record -> [URL] in
      let sound = record.deletingPathExtension().appendingPathExtension("wav")
      return TakeRecord.read(beside: sound)?.pictures.compactMap {
        $0.file.map { URL(fileURLWithPath: $0) }
      } ?? []
    }
    urls += captured.compactMap(\.url)
    urls += [shownSnap?.url, snapFile, takeFolder].compactMap { $0 }
    return Set(urls.map(Self.place))
  }
  private func judge(_ limits: HoldRule.Limits, inUse: Set<String>, now: Date)
    -> (verdict: HoldRule.Verdict, items: [HoldRule.Item])
  {
    let since = holdLedger?.since
    let first = HoldRule.judge(
      holdItems(inUse: inUse, staying: []), limits: limits, since: since, now: now)
    // A snap stays with a Magic Capture only while that one stays itself.
    let leaving = Set(first.leaves)
    let items = holdItems(
      inUse: inUse, staying: prompts.prompts.filter { !leaving.contains($0.id.uuidString) })
    return (HoldRule.judge(items, limits: limits, since: since, now: now), items)
  }

  // MARK: What people see

  func holding(now: Date = Date()) -> Holding {
    let limits = library.preferences.holds
    guard !limits.isOff else { return Holding() }
    let (verdict, items) = judge(limits, inUse: holdInUse(), now: now)
    var result = Holding(limits: limits, held: verdict.held)
    var oldest: Date?
    for item in items {
      if item.pinned || item.exempt || item.made <= .distantPast || item.made > now {
        result.labels[item.id] = "Stays"
      } else if let until = verdict.until[item.id] {
        if item.protected, until <= now {
          result.labels[item.id] = "In use"
        } else {
          result.labels[item.id] = HoldWords.left(until, now: now)
          oldest = min(until, oldest ?? until)
        }
      }
    }
    // Pictures and videos that are not ours are left alone.
    for snap in snaps.snaps where !isOurs(snap) { result.labels[snap.id] = "Stays" }
    result.next = HoldWords.next(oldest, now: now)
    return result
  }
  /// Whether there are captures from before clearing began, which the first note is about.
  var hasCapturesFromBefore: Bool {
    guard !library.preferences.holds.isOff, let since = holdLedger?.since else { return false }
    let cleared = holdLedger?.cleared ?? [:]
    return snaps.snaps.contains { !$0.pinned && $0.made < since && cleared[$0.id] == nil && isOurs($0) }
      || prompts.prompts.contains {
        !$0.pinned && $0.made < since && cleared[$0.id.uuidString] == nil
      }
  }

  // MARK: Changing the limits

  private func readCaptures() {
    snaps.reload()
    prompts.reload()
    drafts.reload()
  }
  /// How many would go right away, when the new limits take more than the ones in use.
  func wouldClear(_ limits: HoldRule.Limits, now: Date = Date()) -> Int {
    readCaptures()
    let inUse = holdInUse()
    let before = Set(judge(library.preferences.holds, inUse: inUse, now: now).verdict.leaves)
    let after = judge(limits, inUse: inUse, now: now).verdict.leaves
    return after.contains { !before.contains($0) } ? after.count : 0
  }
  /// Saves at once, unless captures would go right away. Then it says how many and saves nothing.
  func askHolds(_ limits: HoldRule.Limits) -> Int? {
    let count = wouldClear(limits)
    guard count == 0 else { return count }
    setHolds(limits)
    return nil
  }
  func setHolds(_ limits: HoldRule.Limits) {
    library.preferences.holds = limits
    save()
    clearSoon(after: 0)
  }

  // MARK: Clearing

  func noticedClearing() {
    library.preferences.holdNoticed = true
    save()
  }
  /// Nothing is cleared while something is being made or used, or while the settings are unknown.
  var mayClear: Bool {
    canChangeData && jobs.isEmpty && !openingMicrophone && !cancelling && !asking && !pasting && !sessionPasting
      && afterPaste == nil && snapState == .off && !quitting && !updates.restarting && demo == nil
      && setup == nil
  }
  /// Only the running app calls this. It first runs when things have settled.
  func beginClearing(after seconds: Double = 60, now: Date = Date()) {
    _ = startHold(now: now)
    clearDue = uptime + seconds
  }
  /// Brings the next run closer. It never pushes one away.
  func clearSoon(after seconds: Double = 5) {
    if let due = clearDue { clearDue = min(due, uptime + seconds) }
  }
  func followClearing() {
    guard let due = clearDue, uptime >= due, !clearing else { return }
    guard mayClear else {
      clearDue = uptime + 30
      return
    }
    clearDue = uptime + 3600
    Task { await clearOld() }
  }
  /// A missing, unreadable or future date starts again from now.
  private func startHold(now: Date) -> Bool {
    if let known = holdLedger, known.since <= now { return true }
    let next = HoldLedger(since: now, cleared: holdLedger?.cleared ?? [:])
    do { try next.write(holdFile) } catch { return false }
    holdLedger = next
    return true
  }
  /// Moves what is due to the Trash. Says how many went.
  @discardableResult func clearOld(now: Date = Date()) async -> Int {
    guard mayClear, !clearing else { return 0 }
    clearing = true
    defer { clearing = false }
    readCaptures()
    // Without its record nothing is cleared.
    guard startHold(now: now), var ledger = holdLedger else { return 0 }
    let plan = judge(library.preferences.holds, inUse: holdInUse(), now: now).verdict.leaves
    let present = Set(snaps.snaps.map(\.id) + prompts.prompts.map(\.id.uuidString))
    let forgotten = ledger.cleared.filter {
      !present.contains($0.key) && now.timeIntervalSince($0.value) > HoldLedger.memory
    }.map(\.key)
    forgotten.forEach { ledger.cleared[$0] = nil }
    plan.forEach { ledger.cleared[$0] = now }
    guard ledger != holdLedger else { return 0 }
    // Written first: if it cannot be, something put back later would be cleared again.
    do { try ledger.write(holdFile) } catch {
      log(.libraryChanged, outcome: "clearing_not_saved")
      return 0
    }
    names.forget(forgotten)
    holdLedger = ledger
    var gone = Set<String>()
    // Magic Captures first. The snaps of one that stays after all stay too.
    let due = Set(plan)
    for prompt in prompts.prompts.reversed() where due.contains(prompt.id.uuidString) {
      // The Mac can be busy again, or the person can have pinned it, since the last one.
      await Task.yield()
      guard mayClear else { break }
      guard !prompts.isPinned(prompt.id), !isHeld(prompt.id),
        !isUsed(prompt.folder, by: holdInUse().union(borrowed(prompts.prompts)))
      else { continue }
      if prompts.clear(prompt.id) { gone.insert(prompt.id.uuidString) }
    }
    let kept = borrowed(prompts.prompts)
    for snap in snaps.snaps.reversed() where due.contains(snap.id) {
      await Task.yield()
      guard mayClear else { break }
      // Looked at again every time, because a pin or a new use can have come in between.
      guard snaps.snaps.first(where: { $0.id == snap.id })?.pinned == false,
        !kept.union(holdInUse()).contains(Self.place(snap.url))
      else { continue }
      do {
        try snaps.clear(snap)
        gone.insert(snap.id)
      } catch { log(.libraryChanged, outcome: "clearing_refused", errorCode: (error as NSError).code) }
    }
    // What is still here was not cleared, so it is not remembered as cleared.
    let left = due.subtracting(gone)
    if !left.isEmpty, var next = holdLedger {
      left.forEach { next.cleared[$0] = nil }
      // If this cannot be written, those stay for good, which is the safe side.
      try? next.write(holdFile)
      holdLedger = next
    }
    guard !gone.isEmpty else { return 0 }
    snaps.reload()
    dataRevision += 1
    onMenu()
    log(.libraryChanged, outcome: "cleared")
    return gone.count
  }
}
