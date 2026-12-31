import AVFoundation
import AppKit
import Combine
import DictationCore
import SwiftUI

enum PictureArrival: String, Codable { case pictures, links }

struct Preferences: Codable {
  var showMenuBarIcon: Bool?
  var diagnosticLogging: Bool?
  var holdToTalk: Bool?
  var mode = Mode.light
  var model = ""  // The bundled model is the measured default.
  var undoSeconds = 5
  var keepAudio = false
  var useProfiles = false
  var profiles = [
    "com.apple.mail": Profile.email, "com.apple.MobileSMS": .messaging, "com.apple.Notes": .notes,
    "com.apple.dt.Xcode": .code,
  ]
  var bindings = BindingKey.defaults
  /// Chosen agent keys. Nil uses the first standard pair that is free.
  var agentBinding: BindingKey?
  var agentOff: Bool?
  /// Highlights while it is held. Nil is ⌃, or what is free. The note about it is on when nil.
  var highlightBinding: BindingKey?
  var highlightHint: Bool?
  var pointerMark: Bool?
  /// Nil means the standard choice, so older libraries keep opening.
  var magicPaste: Bool?
  var snapBinding: BindingKey?
  var snapOff: Bool?
  var snapPaste: SnapPaste?
  var snapSound: Bool?
  /// Your face in screen videos, and where the bubble was left.
  var snapFace: Bool?
  var snapFaceSpot: FaceSpot?
  var recordBinding: BindingKey?
  var recordFaceBinding: BindingKey?
  /// Talk and send. Nil keys are the standard ones, nil Return is on.
  var sendBinding: BindingKey?
  /// Turns jobs on and off, when an add-on takes them.
  var jobBinding: BindingKey?
  var sendReturn: Bool?
  var sendButton: MouseButton?
  var previewBinding: BindingKey?
  /// The live preview stays open while a video records.
  var filmPreview: Bool?
  /// Where the pointer was and what was said, kept with each video. Nil is on.
  var filmNotes: Bool?
  /// A glow around what is being recorded. Nil is on.
  var filmGlow: Bool?
  /// Nil uses the ones the Mac uses.
  var microphone: InputDevice?
  var camera: InputDevice?
  var cameraShelf: Bool?
  /// Off stops the shelf from dropping by itself after a recording.
  var shelfDrops: Bool?
  var forgetsPrompts: Bool?
  /// How the pictures of a prompt are pasted. Nil is as pictures.
  var pictureArrival: PictureArrival?
  /// How many pictures, videos and Magic Captures stay, and for how many days. Nil is the standard,
  /// 0 is no limit. See Clearing.swift.
  var holdCount: Int?
  var holdDays: Int?
  /// The first note about clearing was read.
  var holdNoticed: Bool?
  var appearance: Appearance?
  /// Suggestions for the dictionary that were turned down on Home.
  var ignoredTerms: [String]?
}
struct Library: Codable {
  var feedback: [FeedbackNote]?
  var entries = [Entry]()
  var terms = [Term]()
  var preferences = Preferences()
}
enum Page: String, CaseIterable {
  case desk = "Home"
  case drive = "Drive"
  case history = "History"
  case drafts = "Drafts"
  case dictionary = "Dictionary"
  case settings = "Settings"
  case features = "Features"
  case feedback = "Feedback"
  var icon: String {
    switch self {
    case .feedback: return "bubble.left"
    case .desk: return "house"
    case .drive: return "square.grid.2x2"
    case .history: return "clock"
    case .drafts: return "tray"
    case .dictionary: return "book.closed"
    case .settings: return "slider.horizontal.3"
    case .features: return "sparkle"
    }
  }
}
/// Microphone levels change about eleven times a second. They live outside Studio
/// so that only the waveforms redraw while recording.
@MainActor final class LevelMeter: ObservableObject {
  @Published private(set) var levels = Array(repeating: 0.0, count: 20)
  func add(_ level: Double) { levels = levels.dropFirst() + [level] }
  func reset() { levels = Array(repeating: 0, count: 20) }
}

@MainActor final class Studio: ObservableObject {
  @Published var library = Library() { didSet { libraryVersion &+= 1 } }
  /// Goes up with every change, so a page can tell whether what it worked out still holds.
  private(set) var libraryVersion = 0
  @Published var dataRevision = 0
  let diagnostics: LocalDiagnostics
  var canChangeData: Bool { phase == .idle && !lockedLibrary }
  @Published var widgetHovered = false
  /// The pointer rests on the recording pill, so the preview shows.
  @Published var previewNear = false
  let filmPicture = FilmPicture()
  var previewWait: DispatchWorkItem?, previewParts = Set<PreviewPart>()
  /// How often pictures are made for the preview now. Nil when none are.
  var previewPace: Double?
  /// The panel stays tall for a moment while the preview slides back down.
  @Published var previewSettling = false
  var previewSettle: DispatchWorkItem?
  @Published var recordingLocked = false
  @Published var previewText = ""
  @Published var previewFraction = 1.0
  var receiptSpan = 3.0
  @Published var page = Page.desk
  @Published var phase = Phase.idle {
    didSet {
      endHighlight()
      // After whoever ended the last words has finished with them.
      if phase == .idle, afterWriting != nil { DispatchQueue.main.async { self.runAfterWriting() } }
    }
  }
  /// True while the widget asks what to do with a cancelled take. The take holds its phase until then.
  @Published private(set) var cancelling = false
  @Published var cancelFraction = 0.0
  /// True while the take waits for the Transform box to be filled in.
  @Published private(set) var asking = false
  @Published var ask = "" { didSet { if asking { onHUD(true) } } }
  /// Views show whole seconds, so only a new second redraws them.
  @Published private(set) var elapsedSeconds = 0
  var elapsed: Double = 0 {
    didSet { if Int(elapsed) != elapsedSeconds { elapsedSeconds = Int(elapsed) } }
  }
  let meter = LevelMeter()
  @Published var ready = false
  @Published var warming = false
  @Published var installing: String?
  /// A newer version that is ready. See Updates.swift.
  let updates: Updates
  /// Fields in the window with text that is not saved yet.
  @Published var unsaved = Set<String>()
  @Published var learning: Action?
  @Published var learningAgent = false
  @Published var learningHighlight = false
  @Published var learningPress: PressShortcut?
  @Published var sendLearning = false
  @Published var jobLearning = false
  @Published var buttonLearning = false
  /// This take's prompt opens to be added to instead of being pasted.
  var keepsPrompt = false
  /// Agent mode: talk and circle things. The result waits on the shelf.
  @Published var agentTake = false
  /// Highlighting: switched on with the circle for one recording, or on while its key is held.
  @Published var highlightOn = false
  @Published var highlightHeld = false
  let highlight = Highlighter()
  @Published var circles = 0
  // A hands-free Magic Capture with pictures and videos. See Session.swift.
  @Published var captured = [Captured]() { didSet { if captured.isEmpty { trayOpen = false } } }
  @Published var picked = Set<Int>()
  @Published var largeCapture: Int? { didSet { if largeCapture != oldValue { onHUD(true) } } }
  /// The strip the small stack of captures opens. See CaptureStack.swift.
  @Published var trayOpen = false {
    didSet {
      guard trayOpen != oldValue else { return }
      if !trayOpen { largeCapture = nil }
      watchOutside(trayOpen)
      // The strip is where the preview is.
      syncPreview()
    }
  }
  var trayMonitors = [Any]()
  @Published var sessionNote: String? { didSet { if sessionNote != oldValue { onHUD(true) } } }
  /// What the last recording saved, newest first. See LastTake.swift.
  @Published var lastTake = [Snap]()
  /// Counts the recordings that began, and names the one the shelf has already heard about.
  var recordings = 0, toldOf: UUID?
  /// Drops the shelf.
  var onLastTake: () -> Void = {}
  @Published var sessionPasting = false
  /// The sound that has a `TakeRecord` beside it.
  var recorded: URL?
  var sessionID = UUID(), dropped = Set<Int>(), sessionNoteUntil = 0.0
  /// The video being recorded for the session, by its number.
  var sessionFilm: SessionFilm?
  // The screen as a part of a recording. See Eyes.swift.
  /// They open as soon as they can: the part before is being saved, or the recording is paused.
  @Published var eyesWaiting: Eyes?
  /// What the video that is being recorded shows.
  var filmed: Eyes?
  @Published var filmVoice: FilmVoice?
  var screens: () -> [NSScreen] = { NSScreen.screens }
  var pointerScreen: () -> NSScreen? = {
    NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
  }
  var pointerWindow: () -> SnapWindow? = {
    let place = NSEvent.mouseLocation
    return SnapWindow.all().first { $0.rect.contains(place) }
  }
  @Published var openingMicrophone = false
  private(set) var recordsForReal = false
  /// The connected microphones and cameras. See Inputs.swift.
  @Published var inputs = InputDevices()
  var openInputMenu: (NSMenu, NSView) -> Void = {
    $0.popUp(positioning: nil, at: NSPoint(x: 0, y: $1.bounds.minY - 4), in: $1)
  }
  var findInputs: @Sendable () -> InputDevices = { .now() }
  /// The microphone's name while it hears nothing, to warn before more words are lost.
  @Published var quietMicrophone: String?
  @Published var shelf: Shelf? { didSet { keepPrompt(after: oldValue) } }
  @Published var shelfOpen = false
  @Published var pasting = false
  @Published var pastedShelf: Shelf?
  // Screen Snap. See SnapMode.swift.
  let snaps: SnapStore
  /// Every Magic Capture. See Prompts.swift.
  let prompts: PromptStore
  /// What each capture is called. See Names.swift.
  let names: CaptureNames, filmWords: FilmWords
  // Old captures go to the Trash. See Clearing.swift.
  @Published var holdLedger: HoldLedger?
  /// When the next run is due. Nil until the running app begins.
  var clearDue: Double?
  var clearing = false
  /// What is open on the Drive page.
  @Published var driveItem: String?
  /// Recordings that were cancelled or lost. See Drafts.swift.
  let drafts: DraftStore
  /// The draft this take is made from. It is deleted once its words are safe.
  private(set) var salvaging: Draft?
  /// The receipt on show has a button to Drafts.
  @Published var offersDrafts = false
  /// The same question for a video, which goes on recording until it is answered.
  @Published var snapAsks = false
  var snapCountdown: CancelCountdown?, snapFate = SnapFate.keep
  @Published var snapState = SnapState.off {
    didSet {
      guard snapState != oldValue else { return }
      endHighlight()
      onMenu()
      syncFace()
      followPointer()
      if snapState != .filming { endArea() }
      syncGlow()
      followEar()
      // After whoever ended it has said what became of it.
      if snapState == .off, afterPaste != nil { DispatchQueue.main.async { self.startWaiting() } }
      if snapState == .off, eyesWaiting != nil { DispatchQueue.main.async { self.followEyes() } }
    }
  }
  @Published var snapSeconds = 0
  /// The finished snap or pasted prompt on show in the widget. Words use `previewText`.
  @Published var shownSnap: Snap?
  @Published var shownPrompt: Shelf?
  @Published var largeSnap = false { didSet { if largeSnap != oldValue { onHUD(true) } } }
  /// The result card starts slim. The pointer or VoiceOver opens it. See ResultCard.swift.
  @Published var fullResult = false
  /// The field for adding words to what is on show.
  @Published var adding = false
  @Published var addition = "" { didSet { if adding { onHUD(true) } } }
  /// A local model is changing the words on show.
  @Published var working = false
  /// The change the card waits for, and how many still use the model.
  var changeID: UUID?, changes = 0
  var changeTask: Task<Void, Never>?
  /// A press that came while a take could not start. It starts as soon as what was in the way is
  /// done: a paste, a capture that is being saved, or a take that has to end first.
  var afterPaste: CaptureMode?
  /// A picture or video key pressed while the last words were still being written.
  var afterWriting: (at: Double, run: () -> Void)?
  var quitting = false
  /// The feedback box. See NoteBox.swift.
  @Published var noting = false
  /// The pill was busy when the box was asked for, so it has a panel of its own above the pill.
  /// It stays there until it is saved or closed.
  @Published var noteAside = false
  /// The next time that panel shows, it takes the keyboard.
  var noteWantsKeyboard = false
  var noteAsideHasKeyboard: () -> Bool = { false }
  /// Gives the keyboard from the box back to the app in front. True when the box had it.
  var releaseNoteKeyboard: () -> Bool = { false }
  @Published var noteDraft = "" {
    didSet {
      if noteDraft.count > NoteBox.limit { noteDraft = String(noteDraft.prefix(NoteBox.limit)) }
      if noting { onHUD(true) }
    }
  }
  @Published var noteCategory = "Idea"
  var noteListens = false, noteHasKeyboard: () -> Bool = { false }
  /// This take's words go into the note.
  private(set) var takesNote = false
  /// The add-on jobs are being taken for. Never remembered.
  @Published var jobsOn: AddOn?
  @Published var commandWords = ""
  @Published var transcribingCommands = 0
  let ear = JobEar()
  var addOns: AddOns? {
    didSet {
      addOnChanges = addOns?.objectWillChange.sink { [weak self] in
        self?.objectWillChange.send()
        // The job keys are only ours while there is such an add-on.
        Task { @MainActor in self?.updateAgentKey() }
      }
      addOns?.lost = { [weak self] helper, connected in
        self?.stopJobs(saying: "\(helper.name) \(connected ? "stopped" : "did not answer")")
      }
      updateAgentKey()
    }
  }
  private var addOnChanges: AnyCancellable?
  @Published var showsQuickSettings = false { didSet { if showsQuickSettings != oldValue { onHUD(true) } } }
  var snapPicker: SnapPicking?, snapFilm: SnapFilming?
  var snapPicture: (SnapTarget, [CGWindowID]) async throws -> CGImage = { _, _ in
    throw Issue("Pictures are not available.")
  }
  var snapFile: URL?, snapStarted: Double?, addAfterSnap = false
  var snapFilmRunning = false, filmSeconds = 0.0
  /// Plays the video the pointer rests on in the shelf.
  lazy var shelfPlayer = ShelfPlayer(self)
  /// The video that is being recorded, and the one a record key is still held for.
  var filmID = UUID(), heldFilm: UUID?
  /// When its key was pressed, to know how long the start takes.
  var filmPressed: Double?
  /// Which display a video shows, when it follows the pointer.
  var filmDisplay: DisplayFollower?, displayMove: Task<Void, Never>?, faceHeld = false
  // An area or a window, chosen after the start. See AreaStep.swift.
  var areaLayer: AreaChoosing?
  /// The display that is being asked about, and until when.
  var areaScreen: NSScreen?, areaUntil: Double?
  var narrowing: Task<Void, Never>?, areaMissed = false
  var replacingArea = false
  var onAreaSwitch: (CGRect?) -> Void = { _ in }
  var areaSwitchFrame: CGRect?
  /// The glow that is on show, and what shows it. See RecordingGlow.swift.
  var glow: GlowShows?, onGlow: (GlowShows?) -> Void = { _ in }
  var windowPlace: (CGWindowID) -> CGRect? = { SnapWindow.place($0) }
  /// The key is held while macOS asks for the camera.
  var heldQuestion = false, cameraQuestion: UUID?
  /// Where the pointer is while a video records, and when its first picture was. See FilmWords.swift.
  var pointerLog: PointerLog?, filmZero: Double?, filmSound = false
  var pointerPlace: () -> CGPoint = { NSEvent.mouseLocation }
  /// Tells of every click until the returned closure is called. Never of keys.
  var watchClicks: (@escaping (CGPoint, Int) -> Void) -> () -> Void = { _ in {} }
  var stopClicks: () -> Void = {}
  /// Pictures taken during a video that macOS is still working on.
  var filmPictures = [UUID: Task<URL?, Never>]()
  /// The number each of those has in what was captured.
  var filmNumbers = [UUID: Int]()
  @Published var filmNote: String?
  var filmNoteIcon = "photo"
  var filmNoteUntil = 0.0
  /// The camera is being asked for before a recording, and what is picked is remembered.
  var askingToRecord = false
  // Your face in the video. See FaceMode.swift.
  var faceSource: FaceSource?
  let faceFeed = FaceFeed()
  var cameraAccess: () -> AVAuthorizationStatus = { AVCaptureDevice.authorizationStatus(for: .video) }
  var askPermission: ((String) -> Void)?
  var askCamera: () async -> Bool = { await AVCaptureDevice.requestAccess(for: .video) }
  /// Shows the bubble, or hides it with nil. Says which window it is.
  var onFace: (FaceBubbleShows?) -> CGWindowID? = { _ in nil }
  var faceRun: (id: UUID, started: Task<Bool, Never>)?
  var faceWindow: CGWindowID?, faceArea: CGRect?
  var pickingVideo = false
  /// This video is being made with your face in it.
  @Published var filmsFace = false
  /// What the record keys said about your face, for this video only. Nil follows the setting.
  var faceAsked: Bool?
  /// The camera has shown something for this video.
  @Published var faceCame = false
  /// What the recording that just ended saved, while Delete is on offer. See KeptSpace.swift.
  @Published var kept: KeptCaptures?
  /// What was deleted a moment ago. See CaptureDelete.swift.
  @Published var deleted: DeletedCaptures?
  /// The button in the recording bar, for the recording it was clicked in.
  @Published var faceKept: (recording: Int, on: Bool)?
  /// Cameras that stopped giving pictures in this video. Another one is used.
  var faceLost = Set<String>()
  /// Counts what was asked, so an answer to an earlier click changes nothing.
  var faceChange = 0
  /// The recording is being told that you joined or left, and what it was last told.
  var faceJoin: Task<Bool, Never>?, faceGiven = false
  /// Why this video has no face, although one was asked for.
  @Published var faceNote: String?
  var snapSound: Bool { (library.preferences.snapSound ?? true) && mic }
  // Feature demos. See Demo.swift.
  let demos: DemoStore
  @Published var demo: Demo?
  /// The feature that is open on the Features page, and the part of Settings to open.
  @Published var openFeature: String?
  @Published var openSection: String?
  /// The setting in that part to scroll to.
  var openSetting: String?
  /// A film of its own, so snaps can be shown in a demo.
  var demoFilm: SnapFilming?, demoFile: URL?, demoRuns = false
  var demoDisplay: () -> NSScreen? = { NSScreen.main }
  /// Shows the bar with Finish on a display and says which windows to leave out. Nil hides it.
  var onDemo: (NSScreen?) -> [CGWindowID] = { _ in [] }
  var onStepAside: () -> Void = {}
  @Published var screen = false
  @Published var setup: SetupStep?
  /// The guided tour. See Tour.swift.
  var tour: Tour? {
    willSet {
      // It ticks all the time. Views only need to hear of what they show.
      if newValue?.step != tour?.step || newValue?.worked != tour?.worked
        || newValue?.offersSkip != tour?.offersSkip
      { objectWillChange.send() }
    }
  }
  @Published var tourAsking = false
  /// Another app is in front, or macOS is asking for a permission.
  @Published var tourAside = false
  @Published var practice = TourPractice()
  @Published var tourHint = ""
  /// The step a video was started in. Such a video is practice too, also after the tour.
  var tourFilmStep: TourStep?
  /// When "Show me" started.
  @Published var demoStarted: Double?
  @Published var heldModifiers = 0
  /// The key of a shortcut that is not a modifier is down.
  @Published var heldKey = false
  /// The Mac's Reduce Motion, so the spotlight jumps and "Show me" holds still.
  var reducesMotion = false
  var tourAsked = 0.0, tourAllowing: TourNeed?
  /// The take that runs began in the tour.
  private(set) var practiceTake = false
  /// The windows of the tour follow what it is doing.
  var onTour: () -> Void = {}
  var onTourActivate: () -> Void = {}
  var showsShelf: Bool {
    phase == .idle && !pasting && receipt.isEmpty && previewText.isEmpty && shelf != nil && shelfOpen
  }
  let trail = PointerTrail()
  var pictures = [Task<Shot?, Never>](), takeFolder: URL?, lastNumber = 0, missedCircles = false
  /// What this take has circled, so the same thing is not pictured twice.
  var circleSpots = CircleSpots()
  /// macOS did not give a picture that was asked for.
  var lostCircles = false
  var tracksPointer = false
  var screenAllowed: () -> Bool = { ScreenPicture.allowed }
  /// How long to wait for macOS to hand over a picture.
  var screenLimit = 10.0
  var takePicture: (ScreenPicture.Request) async throws -> CGImage = { try await ScreenPicture.take($0) }
  var ownWindows: () -> [CGWindowID] = { [] }
  var promptTarget: () -> PromptTarget? = { FrontApp() }
  var promptBoard = NSPasteboard.general
  /// The time an app gets to read a pasted snap before the clipboard is put back.
  var snapRead: () async -> Void = { try? await Task.sleep(nanoseconds: 1_500_000_000) }
  /// The one macOS uses now.
  var microphoneName = { AVCaptureDevice.default(for: .audio)?.localizedName ?? "" }
  var keysReleased: () async -> Void = { await FrontApp.keysReleased() }
  var defaults = UserDefaults.standard
  /// The version that runs, empty outside the app. See WhatsNew.swift.
  var appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
  /// Shows these versions. The flag is true when it came by itself.
  var onWhatsNew: ([Release], Bool) -> Void = { _, _ in }
  private var lastShelfSweep: Double = 0
  @Published var message = ""
  @Published var notice = ""
  @Published var receipt = ""
  @Published var receiptIcon = "checkmark"
  @Published var remaining = 0
  @Published var mic = false
  @Published var access = false
  @Published var keysReady = false
  @Published var models = [Model]()
  var defaultModel: String = ""
  var selected: Model? {
    models.first {
      $0.file == (library.preferences.model.isEmpty ? defaultModel : library.preferences.model)
    }
  }
  let keys = Keys(), recorder = Recorder(), speech = SpeechEngine(), cleanup = CleanupEngine(),
    delivery = Delivery()
  /// Loaded only while a take is being transformed, so it costs no idle memory.
  let reshaper = CleanupEngine()
  var reshapeReady: Task<String, Error>?
  let root: URL, resources: URL, runtime: URL
  let writer: LibraryWriter
  /// Turns a recording into words.
  var listen: (URL) async throws -> (text: String, words: [SpokenWord])
  /// The same for the sound of a sentence that is still being said.
  var hearPart: (AVAudioPCMBuffer) async throws -> (text: String, words: [SpokenWord])
  /// Where words are put into text boxes. Nil is the main thread.
  var deliveries: DispatchQueue? = DeliveryQueue.standard
  var clipboard: ClipboardSink = Clipboard()
  var destinationProvider: () -> Destination? = { AXField().flatMap(Destination.init) }
  var onHUD: (Bool) -> Void = { _ in }
  var onDockCheck: () -> Void = {}
  var onOpenStudio: (Page) -> Void = { _ in }
  func hoverWidget(_ hover: Bool) {
    guard widgetHovered != hover else { return }
    if hover { refreshInputs() }
    widgetHovered = hover
    // The bar and the picture say themselves when the pointer comes. Leaving the widget is certain.
    if !hover {
      previewParts = []
      hoverPreview(false)
    }
    if phase == .idle && receipt.isEmpty { onHUD(true) }
  }
  func openFromWidget(_ page: Page) {
    hoverWidget(false)
    onOpenStudio(page)
  }
  var onMenu: () -> Void = {}
  /// The sound of this take, while it is ours.
  private(set) var file: URL?
  private var state = Session(), ticket: UndoTicket?
  /// Finished takes that are being worked on, oldest first. `front` is the one the widget shows.
  @Published private(set) var jobs = [TakeJob]()
  private var front: TakeJob?
  var held = [HeldReceipt]()
  private var countdown: CancelCountdown?
  // What Keep has to do, and what the widget says if the take ends without it.
  private var wasPaused = false
  private(set) var captureEnded = false, needsRetry = false
  private var draftReason = Draft.Reason.cancelled, draftWork: Task<Void, Never>?
  private var discardReceipt = ("Cancelled", "xmark")
  var receiptUntil: Double = 0
  private(set) var capturedApp = "", capturedBundle = ""
  private var undoUntil: Double = 0,
    lastAccessCheck: Double = 0
  var lockedLibrary = false
  private var timer: Timer?
  var observers = [NSObjectProtocol]()
  private var activePrefs = Preferences(), activeTerms = [Term](), activeExamples = [Entry]()
  private var generation = UUID()
  var uptime: Double { ProcessInfo.processInfo.systemUptime }
  init(
    root: URL = Files.root, resources: URL = Files.resources, runtime: URL? = nil, snaps: URL? = nil,
    app: URL = Bundle.main.bundleURL
  ) {
    // A Studio on another library, as in tests, must not touch the person's snaps.
    let folder = snaps
      ?? (root == Files.root ? SnapStore.standardRoot : root.appendingPathComponent("Snaps"))
    self.snaps = SnapStore(root: folder, pins: root.appendingPathComponent("SnapPins.json"))
    self.prompts = PromptStore(
      folder: root == Files.root
        ? ShelfFolder() : ShelfFolder(root: root.appendingPathComponent("shelf", isDirectory: true)))
    let names = CaptureNames(root: root)
    self.names = names
    self.filmWords = FilmWords(root: root)
    // A cleared one keeps its name, in case it is put back.
    prompts.forgot = { id, cleared in if !cleared { names.forget([id.uuidString]) } }
    self.drafts = DraftStore(root: root.appendingPathComponent("Drafts", isDirectory: true))
    self.demos = DemoStore(root: root.appendingPathComponent("Demos"))
    self.diagnostics = LocalDiagnostics(root: root)
    self.updates = Updates(root: root, app: app)
    self.root = root
    self.resources = resources
    self.runtime =
      runtime
      ?? resources.appendingPathComponent("../Helpers/Inference/OpenCapture Dictation Cleanup").standardizedFileURL
    writer = LibraryWriter(url: root.appendingPathComponent("Library.json"))
    let speech = speech
    listen = { try await speech.transcribe($0) }
    hearPart = { try await speech.transcribe($0) }
    holdLedger = HoldLedger.read(root.appendingPathComponent("Hold.json"))
    writer.onWrite = { [weak self] error in
      guard let self else { return }
      if let error {
        self.message = "Couldn't save the local library. " + error.localizedDescription
      } else {
        self.dataRevision += 1
      }
    }
    names.busy = { [weak self] in
      guard let self else { return true }
      return self.phase != .idle || !self.jobs.isEmpty || self.snapState != .off || self.demo != nil || self.openingMicrophone
    }
    keys.typing = { [weak self] in self?.noteAsideHasKeyboard() ?? false }
    filmWords.busy = names.busy
    filmWords.ready = { [weak self] in self?.ready == true }
    filmWords.hear = { try await speech.transcribe($0).words }
    filmWords.done = { [weak self] url, seconds, problem in
      guard let self else { return }
      self.log(.filmWords, seconds: seconds, errorCode: problem.map { ($0 as NSError).code })
      // The card has room for them now.
      if self.shownSnap?.url == url { self.onHUD(true) }
    }
  }
  func launch(interactive: Bool = true) {
    do {
      try Files.dir(root)
      try Files.dir(root.appendingPathComponent("Temporary"))
      try Files.dir(root.appendingPathComponent("Recordings"))
      let db = root.appendingPathComponent("Library.json")
      if Files.fm.fileExists(atPath: db.path) {
        do { library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: db)) } catch {
          lockedLibrary = true
          throw Issue(
            "The history file could not be read. Your library has been preserved at \(db.path).")
        }
      }
      rescueLeftovers()
      demos.removeUnfinished()
      models = try Files.catalog(resources)
      defaultModel =
        (try String(
          contentsOf: resources.appendingPathComponent("DefaultModel.txt"), encoding: .utf8))
        .trimmingCharacters(in: .whitespacesAndNewlines)
    } catch { message = error.localizedDescription }
    let resolvedBindings = BindingKey.resolved(library.preferences.bindings)
    if library.preferences.bindings != resolvedBindings {
      library.preferences.bindings = resolvedBindings
      if !lockedLibrary { save() }
    }
    keys.usesHold = library.preferences.holdToTalk ?? true
    keys.locked = { [weak self] in self?.recordingLocked ?? false }
    keys.onHold = { [weak self] in self?.gesture($0) }
    keys.bindings = library.preferences.bindings
    // Shortcuts behave as idle during the countdown, so the dictation shortcut
    // arrives as a fresh press and Escape goes back to the app in front.
    keys.phase = { [weak self] in
      guard let self, !self.cancelling else { return .idle }
      return self.phase
    }
    keys.onAction = { [weak self] in self?.act($0) }
    keys.agentTake = { [weak self] in self?.highlight.byAgent ?? false }
    setUpHighlight()
    keys.onAgentHold = { [weak self] in self?.agentGesture($0) }
    keys.onAgentInterrupted = { [weak self] in self?.abandonAgentTake() }
    keys.onHoldInterrupted = { [weak self] in self?.abandonTake() }
    keys.onSnap = { [weak self] in self?.snap() }
    keys.onRecord = { [weak self] in self?.recordPressed(face: $0) }
    keys.onRecordHold = { [weak self] in self?.recordHeld($0) }
    keys.onSend = { [weak self] in self?.talkAndSend() }
    keys.onSendUp = { [weak self] in self?.sendKeysUp(after: $0, started: $1) }
    keys.filming = { [weak self] in self?.snapState == .filming }
    keys.offersKeep = { [weak self] in self.map { WidgetSize.shows($0) == .kept } ?? false }
    keys.onKeep = { [weak self] in self?.keepAll() }
    keys.choosing = { [weak self] in self?.asksArea ?? false }
    keys.choiceOnlyEscape = { [weak self] in self?.replacingArea ?? false }
    keys.onChoosing = { [weak self] in self?.endArea() }
    keys.onPreview = { [weak self] in self?.togglePreview() }
    keys.sessionOn = { [weak self] in
      guard let self else { return false }
      return self.takesPictures && self.recordingLocked
    }
    keys.onPicture = { [weak self] in self?.quickPicture() }
    keys.changing = { [weak self] in
      guard let self, self.phase == .idle else { return false }
      return self.working || self.escapeStopsJobs
    }
    keys.onJob = { [weak self] in self?.toggleJobs(heldKey: true) }
    keys.recordingCommand = { [weak self] in self?.jobsOn?.commandMode == true }
    keys.onJobLock = { [weak self] in self?.lockCommand() }
    keys.onJobFinish = { [weak self] in
      guard self?.jobsOn?.commandMode == true else { return }
      self?.toggleJobs()
    }
    keys.onJobCancel = { [weak self] in
      guard self?.jobsOn?.commandMode == true else { return }
      self?.stopJobs()
    }
    keys.onJobRelease = { [weak self] in self?.releaseCommand() }
    keys.onSession = { [weak self] in self?.capture($0, video: $1) }
    updateAgentKey()
    trail.onCircle = { [weak self] loop, screen in
      let id = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID
      return self?.circled(
        loop, screen: screen.frame, display: id ?? CGMainDisplayID(),
        scale: screen.backingScaleFactor)
    }
    tracksPointer = interactive
    recordsForReal = interactive
    recorder.choose(library.preferences.microphone?.id)
    recorder.onFailure = { [weak self] reason in Task { @MainActor in self?.failRecording(reason) }
    }
    if interactive {
      refreshPermissions()
      observers.append(
        NSWorkspace.shared.notificationCenter.addObserver(
          forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
          let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
          Task { @MainActor in
            guard let self else { return }
            if self.access, app?.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier {
              AXField.prepareAccessibility(for: app)
            }
            if self.ticket != nil {
              self.ticket = nil
              self.remaining = 0
            }
            if app?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
              self.stopLearning()
              self.foldShelf()
              self.putNoteAway()
            }
          }
        })
      refreshInputs()
      // A microphone prepared before sleep is not trusted after it.
      for (name, asleep) in [(NSWorkspace.willSleepNotification, true), (NSWorkspace.didWakeNotification, false)] {
        observers.append(
          NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated {
              self?.recorder.rest()
              if !asleep { self?.recorder.prepare() }
            }
          })
      }
      for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification] {
        observers.append(
          NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
            [weak self] note in
            let sound = (note.object as? AVCaptureDevice)?.hasMediaType(.audio) == true
            Task { @MainActor in
              self?.refreshInputs()
              // Usually an unrelated device; the recorder decides if ours came or went.
              if sound {
                self?.recorder.reconnectIfStopped()
                (self?.ear.mic as? Recorder)?.reconnectIfStopped()
              }
            }
          })
      }
    }
    if interactive { beginClearing() }
    if interactive { watchForAway() }
    timer = Timer.scheduledTimer(withTimeInterval: 0.09, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.tick(interactive: interactive) }
    }
    log(.launched)
    warm()
  }
  /// Written in the background, so nobody waits for it. `then` runs once it is on disk.
  func save(then: (() -> Void)? = nil) {
    guard !lockedLibrary else { return }
    writer.write(library, then: then)
    onMenu()
  }
  /// For what has to be on disk before going on, such as a deletion. Nothing changes if it fails.
  @discardableResult func commit(_ updated: Library) -> Bool {
    guard !lockedLibrary else { return false }
    do {
      try writer.writeNow(updated)
      library = updated
      dataRevision += 1
      onMenu()
      return true
    } catch { message = "Couldn't save the local library. " + error.localizedDescription; return false }
  }
  func warm() {
    guard !warming, phase == .idle, !lockedLibrary else { return }
    warming = true
    ready = false
    let stamp = UUID()
    generation = stamp
    Task {
      defer {
        warming = false
        onMenu()
      }
      do {
        try await speech.prepare(folder: resources.appendingPathComponent("Models/Speech"))
        if library.preferences.mode != .verbatim {
          if let selected, let path = Files.model(selected, resources: resources) {
            do { try await cleanup.prepare(model: path, runtime: runtime) } catch {
              message =
                "Speech is ready. Local cleanup rules are active. " + error.localizedDescription
            }
          } else {
            await cleanup.stop()
            message = "Speech is ready. Select an installed cleanup model in Settings."
          }
        } else {
          await cleanup.stop()
        }
        if generation == stamp { ready = true; log(.modelsReady, model: selected?.name); wantWords() }
      } catch { log(.modelFailure, errorCode: (error as NSError).code); message = error.localizedDescription }
    }
  }
  func install(_ model: Model) {
    guard installing == nil else { return }
    installing = model.id
    Task {
      defer { installing = nil }
      do { try await Files.install(model) } catch { message = error.localizedDescription }
    }
  }
  func refreshPermissions() {
    let previous = [mic, access, keysReady]
    // This runs every 1.2 seconds. Publish only real changes, or every view redraws.
    let hasMic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    if mic != hasMic { mic = hasMic }
    recorder.standBy(recordsForReal && hasMic)
    let granted = AXIsProcessTrusted()
    if granted && !access {
      AXField.prepareAccessibility(for: NSWorkspace.shared.frontmostApplication)
    }
    if access != granted { access = granted }
    let pictures = screenAllowed()
    if screen != pictures { screen = pictures }
    var listening = false
    if granted { listening = keys.start() } else { keys.stop() }
    if keysReady != listening { keysReady = listening }
    if !keysReady { stopLearning() }
    if previous != [mic, access, keysReady] { log(.permissionsChanged) }
  }
  /// Opens the right page of System Settings. Tests stand in for that.
  func permissions(_ kind: String) {
    if let askPermission { return askPermission(kind) }
    switch kind {
    case "Microphone":
      if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
          DispatchQueue.main.async { self?.refreshPermissions() }
        }
        return
      }
    case "Camera":
      if cameraAccess() == .notDetermined {
        Task { _ = await askCamera() }
        return
      }
    default: break
    }
    let request = PermissionRequest(
      kind, access: kind == "Screen Recording" ? screenAllowed() : AXIsProcessTrusted())
    Task {
      await Task.detached { request.clearStaleApprovals() }.value
      switch request.anchor {
      case "Accessibility":
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
      case "ListenEvent": _ = CGRequestListenEventAccess()
      case "ScreenCapture": _ = CGRequestScreenCaptureAccess()
      default: break
      }
      if let url = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + request.anchor)
      {
        NSWorkspace.shared.open(url)
      }
    }
  }
  func learn(_ action: Action) {
    guard keysReady, phase == .idle else {
      message = "Enable Accessibility and keyboard access before recording a shortcut."
      return
    }
    stopLearning()
    learning = action
    keys.learn = { [weak self] binding in
      guard let self else { return }
      self.learning = nil
      if binding == .escape && action != .cancel {
        self.message = "Escape is reserved for cancelling dictation."
        return
      }
      if self.library.preferences.bindings.contains(where: {
        $0.key != action && $0.value == binding
      }) {
        self.message = "That shortcut is assigned to another action."
        return
      }
      if !binding.isAllowed(for: action) {
        self.message = "Include a modifier so ordinary typing stays available during dictation."
        return
      }
      var next = self.library.preferences.bindings
      next[action] = binding
      if let own = self.library.preferences.agentBinding, self.agentShortcut == own,
        !AgentShortcut.isFree(own, next)
      {
        self.message =
          "\(binding.label) overlaps \(own.label) for \(Self.agentTitle). Choose different keys."
        return
      }
      if let clash = self.pressClash(binding, next, agent: self.agentShortcut(beside: next)) {
        self.message = clash
        return
      }
      let before = self.highlightShortcut, pressed = self.pressShortcuts
      let sending = self.sendShortcut
      self.library.preferences.bindings = next
      self.keys.bindings = next
      self.updateAgentKey()
      if before != self.highlightShortcut {
        self.message =
          self.highlightShortcut.map { "Hold \($0.label) to highlight now, so both can work." }
          ?? "Highlighting needs a key of its own now. Choose it below."
      } else if let lost = self.lostKeys(since: pressed) ?? self.lostSendKeys(since: sending) {
        self.message = lost
      }
      self.save()
    }
  }
  func stopLearning() {
    guard learning != nil || learningAgent || learningHighlight || learningPress != nil || sendLearning || jobLearning || buttonLearning || keys.learn != nil
    else { return }
    keys.endLearn()
    learning = nil
    learningAgent = false
    learningHighlight = false
    learningPress = nil
    sendLearning = false
    jobLearning = false
    buttonLearning = false
  }
  func gesture(_ effect: HoldEffect) {
    if cancelling {
      // Releasing the hold after clicking cancel must not submit the take.
      if effect == .start || effect == .lock { draftAndBegin(locked: effect == .lock) }
      return
    }
    switch effect {
    case .start:
      if canBegin {
        recordingLocked = false
        begin()
      }
    case .lock: act(.lock)
    case .finish:
      forgetWaiting(.speech)
      if !highlight.byAgent, phase == .recording || phase == .paused { finish() }
    case .cancel:
      forgetWaiting(.speech)
      if !highlight.byAgent, phase == .recording || phase == .paused { cancel() }
    case .arm, .disarm: break
    }
  }
  /// The keys came up before the paste was done.
  func forgetWaiting(_ mode: CaptureMode) {
    if afterPaste == mode, !recordingLocked { afterPaste = nil }
  }
  func pasteEnded() {
    pasting = false
    startWaiting()
  }
  func startWaiting() {
    guard !pasting, phase == .idle, !quitting else { return }
    guard let mode = afterPaste else { return runAfterWriting() }
    afterPaste = nil
    begin(agent: mode == .magic)
  }
  /// How long a press is worth keeping.
  static let writingWait = 10.0
  /// True when the last words are still on their way, so this has to wait for them.
  func waitForWriting(_ run: @escaping () -> Void) -> Bool {
    let writing = phase != .idle && phase != .recording && phase != .paused
    guard writing || (phase == .idle && (pasting || delivering)) else { return false }
    afterWriting = (uptime, run)
    return true
  }
  func runAfterWriting() {
    guard let waiting = afterWriting else { return }
    if uptime - waiting.at >= Self.writingWait { return afterWriting = nil }
    guard phase == .idle, !pasting, !delivering, snapState == .off, !quitting else { return }
    afterWriting = nil
    waiting.run()
  }
  /// The dictation keys turned out to be the start of the Snap shortcut.
  func abandonTake() {
    guard !highlight.byAgent, phase == .recording, !recordingLocked, !cancelling else { return }
    discardSilently()
  }
  /// A press now starts a take, at once or as soon as the one before lets go.
  var canBegin: Bool { phase == .idle || phase == .transcribing || phase == .cleaning }
  func act(_ action: Action) {
    // Escape gives up picking. The recording it belongs to goes on.
    if snapState == .picking, agentTake, phase != .idle, action == .cancel {
      snapPicker?.cancel()
      return
    }
    if action == .cancel { afterWriting = nil }
    if action == .cancel, working, phase == .idle { return stopChange() }
    if action == .cancel, phase == .idle, escapeStopsJobs { return stopJobs(stopAll: true) }
    if cancelling {
      switch action {
      case .cancel: saveDraft()
      case .toggle, .lock: draftAndBegin(locked: true)
      case .pause, .recall: break
      }
      return
    }
    if action == .recall {
      guard phase == .idle, !pasting, !delivering else { return }
      if tourShowing { return tourPaste() }
      if shelf != nil {
        pasteShelf()
        return
      }
      // The keyboard needs a moment to be back with the app in front.
      if releaseNoteKeyboard() {
        return DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.act(.recall) }
      }
      // The transcript is saved just after its prompt. Match by take so that small
      // timestamp difference doesn't turn a capture into a text-only paste.
      let latest = library.entries.first
      let last = CaptureList.make(entries: [], snaps: [], held: nil, last: pastedShelf,
                                  kept: Array(prompts.prompts.prefix(1)), limit: 1).first
      if case .prompt(var capture, _) = last, !capture.shots.isEmpty,
        latest.map({ capture.take == $0.id || capture.made > $0.date }) ?? true
      {
        if let latest, capture.take == latest.id, let correction = latest.correction {
          capture.text = PromptText.edit(capture.text, to: correction, pictures: capture.shots.map(\.number))
        }
        pasteShelf(history: capture)
        return
      }
      guard let latest else {
        toast("Nothing to paste yet", "text.badge.minus")
        return
      }
      let result = delivery.send(latest.text, id: UUID(), to: destinationProvider(),
                                 clipboard: clipboard, now: uptime, countdown: library.preferences.undoSeconds)
      log(.pasteBack, session: latest.id, outcome: delivery.lastReason.rawValue)
      show(result, reason: delivery.lastReason, text: latest.text)
      return
    }
    if asking {
      switch action {
      case .cancel: cancel()
      case .toggle, .lock: submitTransform()
      case .pause, .recall: break
      }
      return
    }
    switch action {
    case .toggle:
      if canBegin {
        recordingLocked = true
        begin()
      } else {
        finish()
      }
    case .lock:
      if canBegin {
        recordingLocked = true
        begin()
      } else {
        recordingLocked = true
        onHUD(true)
      }
    case .pause:
      guard state.apply(.pause) else { return }
      do {
        if state.phase == .paused {
          elapsed = recorder.elapsed
          recorder.pause()
          log(.paused, session: state.id)
        } else {
          try recorder.resume()
          log(.resumed, session: state.id)
        }
        sync()
        if state.phase == .paused { restEyes() } else { followEyes() }
      } catch { failRecording(error.localizedDescription) }
    case .cancel: cancel()
    case .recall: break
    }
  }
  var reshapeModel: (name: String, url: URL)? {
    for file in ReshapeNode.models {
      guard let model = models.first(where: { $0.file == file }),
        let url = Files.model(model, resources: resources)
      else { continue }
      return (model.name, url)
    }
    return nil
  }
  /// Stops the take and asks what to do with it. Transcription starts at once and
  /// the model loads while the request is being typed.
  func transform() {
    guard !hasCaptures, !cancelling, !asking, phase == .recording || phase == .paused else { return }
    guard let model = reshapeModel else {
      message = "Download a Gemma or Qwen model in Settings to use Transform."
      openFromWidget(.settings)
      return
    }
    let engine = reshaper, runtime = runtime
    reshapeReady = Task {
      try await engine.prepare(model: model.url, runtime: runtime)
      return model.name
    }
    ask = ""
    asking = true
    log(.transformRequested, session: state.id)
    finish()
  }
  /// An empty request inserts the take as usual.
  func submitTransform() {
    guard asking, !cancelling else { return }
    asking = false
    onHUD(true)
  }
  private func endTransform() {
    asking = false
    ask = ""
    reshapeReady?.cancel()
    reshapeReady = nil
    // The result card may be using the same model. It stops it when it is done.
    if changes == 0 { Task { await reshaper.stop() } }
  }
  /// Called when the result card is done with the model.
  func releaseReshaper() async {
    changes -= 1
    if changes == 0, reshapeReady == nil { await reshaper.stop() }
  }
  /// Lets the last take go on by itself, so that the next one can start now. Not one that has more
  /// to give than words for the app in front, or that is waiting for an answer: those use what
  /// the next take would need too.
  private func letGo() -> Bool {
    guard let job = front, !job.agent, job.draft == nil, !(takesNote && noting), !job.practice,
      !cancelling, !asking, reshapeReady == nil, state.handOver()
    else { return false }
    job.place = .aside
    front = nil
    file = nil
    phase = state.phase
    return true
  }
  func begin(agent: Bool = false) {
    guard canBegin, !quitting else { return }
    // Something else is being started, so an earlier picture or video key is forgotten.
    afterWriting = nil
    // A paste takes a few seconds when it has pictures. Keys still held then start the take.
    guard !pasting, phase == .idle || letGo() else {
      afterPaste = agent ? .magic : .speech
      return
    }
    // A video may be using the microphone, and the widget shows one thing at a time.
    switch snapState {
    case .off: break
    case .taking, .saving:
      afterPaste = agent ? .magic : .speech
      return
    case .filming: return pictureNote("Finish the video first", icon: "video")
    case .picking: return toast("Finish the snap first", "camera.viewfinder")
    }
    let highlighted = highlight.wanted
    highlight.wanted = false
    // The models are only needed once the take is over.
    guard ready || warming else {
      log(.recordingFailed, outcome: "models_unavailable")
      toast("Open Settings to prepare models", "cpu")
      return
    }
    guard
      recorder.fixtureInput != nil
        || AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    else {
      log(.recordingFailed, outcome: "microphone_permission")
      message = "Allow Microphone in Settings to record."
      permissions("Microphone")
      return
    }
    captureContext()
    recordings += 1
    lastTake = []
    practiceTake = tourShowing
    let path = root.appendingPathComponent("Temporary/\(UUID().uuidString).wav")
    file = path
    // Theirs comes first, and none of its sound goes into a job.
    if jobsOn?.commandMode == true { stopJobs() } else { putAwayEar() }
    beginHighlight(agent: agent)
    highlightOn = highlighted
    // The recording takes over the widget. An older prompt stays folded afterwards.
    shelfOpen = false
    // Speaking somewhere else puts the feedback box away. Its words are kept.
    takesNote = noting && !noteAside && !agent && (noteListens || noteHasKeyboard())
    if !takesNote, !noteAside { noting = false }
    _ = state.apply(.toggle)
    let token = state.id, started = uptime
    openingMicrophone = true
    recorder.start(path) { [weak self] error in
      MainActor.assumeIsolated { self?.microphoneOpened(token, after: started, error) }
    }
    log(.recordingStarted, session: token, outcome: agent ? "agent" : nil)
    sync()
    onHUD(true)
  }
  /// The voice of a video goes on as a recording of its own. It was there from the start of the
  /// video, so nothing is missing and the time goes on.
  func takeVoice(_ voice: FilmVoice) {
    captureContext(keepingWave: true)
    practiceTake = tourShowing
    takesNote = false
    if !noteAside { noting = false }
    shelfOpen = false
    file = voice.file
    recordingLocked = true
    beginHighlight(agent: false)
    _ = state.apply(.toggle)
    voice.take = state.id
    openingMicrophone = recorder.opening
    elapsed = recorder.elapsed
    log(.recordingStarted, session: state.id, outcome: "screen")
    sync()
  }
  func microphoneOpened(_ token: UUID, after started: Double, _ error: Error?) {
    guard state.id == token else { return }
    openingMicrophone = false
    guard let error else {
      // What the person feels is press to first audio. How long the input took to start is part of it.
      log(.microphoneStarted, session: token, seconds: recorder.startSeconds)
      log(.microphoneOpened, session: token, seconds: uptime - started)
      return
    }
    guard phase == .recording || phase == .paused else { return }
    message = error.localizedDescription
    let stuck = error is MicrophoneStuck
    log(.recordingFailed, session: token, outcome: stuck ? "microphone_stuck" : "audio_engine",
        errorCode: (error as NSError).code)
    discardReceipt = (stuck ? "Microphone not responding · try again" : "Microphone unavailable", "mic.slash")
    discard()
  }
  /// Names the microphone, because the usual cause is that macOS switched to another one.
  static func unheard(_ microphone: String?) -> String {
    guard let microphone, !microphone.isEmpty else { return "No speech heard" }
    return "No speech heard · " + microphone.prefix(30)
  }
  /// The warning comes and goes by itself. The recording is not touched.
  private func followQuiet() {
    let quiet = recorder.hearsNothing ? recorder.microphone ?? "" : nil
    guard quiet != quietMicrophone else { return }
    if quietMicrophone == nil {
      log(.microphoneQuiet, session: state.id, seconds: elapsed, decibels: recorder.peak)
    }
    quietMicrophone = quiet
    onHUD(true)
  }
  private func captureContext(keepingWave: Bool = false) {
    stopLearning()
    notice = ""
    keepsPrompt = false
    clearResult()
    showsQuickSettings = false
    receipt = ""
    remaining = 0
    ticket = nil
    salvaging = nil
    elapsed = 0
    if !keepingWave { meter.reset() }
    let app = NSWorkspace.shared.frontmostApplication
    capturedApp = app?.localizedName ?? ""
    capturedBundle = app?.bundleIdentifier ?? ""
    activePrefs = library.preferences
    activeTerms = library.terms
    activeExamples = Array(library.entries.lazy.filter(\.approved).prefix(3))
  }
  // Focus can briefly be unavailable while an app switches pages or renders an
  // editor. Resolve it at delivery time and let those transitions settle.
  private func currentDestination() async throws -> Destination? {
    // The words are for the app in front, never for our own box.
    if releaseNoteKeyboard() { try await Task.sleep(nanoseconds: 50_000_000) }
    for attempt in 0..<4 {
      try Task.checkCancellation()
      let find = destinationProvider
      if let target = await DeliveryQueue.run(on: deliveries, { find() }) { return target }
      if attempt < 3 { try await Task.sleep(nanoseconds: 100_000_000) }
    }
    return nil
  }
  // Uses the production finishing, history, formatting and delivery pipeline for a recorded fixture.
  func runFixture(_ url: URL, duration: Double) throws {
    guard ready, phase == .idle else { throw Issue("The studio is busy.") }
    captureContext()
    let owned = root.appendingPathComponent("Temporary/\(UUID().uuidString).wav")
    try Files.fm.copyItem(at: url, to: owned)
    file = owned
    _ = state.apply(.toggle)
    sync()
    elapsed = duration
    finish(fixture: true)
  }
  /// The road of any other take, with the sound and pictures of a draft. Copies, so that the
  /// draft is still whole if it does not work out.
  func startSalvage(_ draft: Draft) throws {
    captureContext()
    let owned = root.appendingPathComponent("Temporary/\(UUID().uuidString).wav")
    try Files.fm.copyItem(at: drafts.file(draft), to: owned)
    if draft.kind == .magic {
      let folder = try shelfFolder.make()
      takeFolder = folder
      pictures = draft.pictures.compactMap { picture in
        var url = folder.appendingPathComponent("\(picture.number).png")
        if picture.file != nil {
          url = drafts.picture(picture.number, draft)
          guard Files.fm.fileExists(atPath: url.path) else { return nil }
          var shot = Shot(number: picture.number, url: url, start: picture.start, end: picture.end)
          shot.again = picture.again ?? []
          return Task { shot }
        }
        guard (try? Files.fm.copyItem(at: drafts.picture(picture.number, draft), to: url)) != nil,
          let image = NSImage(contentsOf: url)
        else { return nil }
        var shot = Shot(
          number: picture.number, url: url, start: picture.start, end: picture.end, thumbnail: image)
        shot.again = picture.again ?? []
        return Task { shot }
      }
      circles = pictures.count
      keepsPrompt = true
    }
    file = owned
    salvaging = draft
    agentTake = draft.kind == .magic
    takesNote = false
    capturedApp = draft.app
    capturedBundle = draft.bundle
    _ = state.apply(.toggle)
    sync()
    elapsed = draft.seconds
    finish(fixture: true)
  }
  /// The words are in the history now, so the draft has done its work.
  private func salvaged(_ draft: Draft) {
    drafts.delete(draft)
    log(.salvaged, outcome: draft.kind.rawValue)
  }
  func finish(fixture: Bool = false, returnTo: Destination? = nil) {
    guard let path = file else { return }
    settleSession(keeping: true)
    if !fixture, recorder.opening, recorder.elapsed == 0 {
      // Let go before the microphone was on. There is nothing to transcribe.
      discardReceipt = (hasCaptures ? "No sound yet · the video is in the Drive" : "Microphone was still starting", "mic.slash")
      discard()
      return
    }
    guard state.apply(.toggle) else { return }
    if !fixture {
      if phase != .paused { elapsed = recorder.elapsed }
      recorder.stop()
    }
    sync()
    onHUD(true)
    let job = TakeJob(
      id: state.id, path: path, seconds: elapsed, prefs: activePrefs, terms: activeTerms,
      examples: activeExamples, app: capturedApp, bundle: capturedBundle, heard: recorder.peak,
      microphone: recorder.microphone, agent: agentTake, draft: salvaging, sendFrom: returnTo)
    job.practice = salvaging == nil && (practiceTake || tourShowing)
    job.handsFree = recordingLocked
    practiceTake = false
    front = job
    process(job)
  }
  /// Works on a finished take. Takes go one after the other, so their words arrive as they were
  /// spoken. Also the retry path when a failed transcription is kept.
  func process(_ job: TakeJob, retry: Bool = false) {
    let earlier = jobs.last { $0 !== job && $0.place != .dropped }?.task
    jobs.append(job)
    let command = job.listened?.helper.commandMode == true && job.listened?.turn != nil
    if command {
      transcribingCommands += 1
      onHUD(true)
    }
    job.ownsFile = true
    job.task = Task {
      await earlier?.value
      await run(job, retry: retry)
      jobs.removeAll { $0 === job }
      if command {
        transcribingCommands -= 1
        onHUD(true)
      }
      // A press waits, so what the widget shows now would be gone at once. It comes back later.
      if afterPaste != nil, !receipt.isEmpty, offersDrafts || !previewText.isEmpty {
        held.append(
          HeldReceipt(text: receipt, icon: receiptIcon, words: previewText, drafted: offersDrafts))
      }
      startWaiting()
    }
  }
  /// The widget is done with this take.
  private func complete(_ job: TakeJob) {
    guard job.place == .front, state.complete(job.id) else { return }
    front = nil
    file = nil
    endTransform()
  }
  private func run(_ job: TakeJob, retry: Bool) async {
    let token = job.id, path = job.path, prefs = job.prefs, terms = job.terms, agent = job.agent
    let profile: Profile =
      agent ? .prompt : prefs.useProfiles ? prefs.profiles[job.bundle] ?? .standard : .standard
    let prompt = FormatterEngine.prompt(prefs.mode, profile, terms: terms, examples: job.examples)
    let model = prefs.mode == .verbatim ? "Verbatim" : selected?.name ?? "Local rules"
    // It can go aside at any wait. What the widget is asking is then about another take.
    var isFront: Bool { job.place == .front }
    defer { if job.ownsFile { try? Files.fm.removeItem(at: path) } }
    do {
      while warming { try await Task.sleep(nanoseconds: 30_000_000) }
      try Task.checkCancellation()
      let started = uptime
      var raw = "", words = [SpokenWord]()
      do { (raw, words) = try await listen(path) } catch
        where agent && !pictures.isEmpty && NoSpeech.matches(error)
      {
        // Pictures alone are still a prompt, but say that the words are missing.
        log(.processingFailed, session: token, outcome: "noSpeech", decibels: job.heard)
      }
      guard !Task.isCancelled, !isFront || state.recognized(token) else { return }
      if isFront { sync() }
      let recognized = uptime
      job.recognized = true
      log(.transcribed, session: token, seconds: recognized - started)
      if let listened = job.listened {
        return keepHeard(job, listened, raw: raw, asrSeconds: recognized - started, model: model)
      }
      var output = ""
      var detail: String?
      if !raw.isEmpty { do {
        if prefs.mode != .verbatim {
          guard let selected, let path = Files.model(selected, resources: resources) else {
            throw Issue("Cleanup model unavailable.")
          }
          try await cleanup.prepare(model: path, runtime: runtime)
        }
        (output, detail) = try await cleanup.edit(
          raw, mode: prefs.mode, terms: terms, instruction: prompt)
      } catch {
        output = FormatterEngine.baseline(raw, mode: prefs.mode, terms: terms)
        detail = CleanupEngine.unavailable
      } }
      var cleanSeconds = uptime - recognized
      // Finish the work during a countdown or an open Transform box, but
      // deliver only if the take is kept and the box is submitted.
      while isFront, cancelling || asking { try await Task.sleep(nanoseconds: 30_000_000) }
      let shots = agent ? await collectPictures() : []
      while isFront, cancelling { try await Task.sleep(nanoseconds: 30_000_000) }
      guard !output.isEmpty || !shots.isEmpty else {
        guard !Task.isCancelled else { return }
        guard isFront else {
          held.append(HeldReceipt(text: "No text to insert", icon: "text.badge.minus"))
          return
        }
        complete(job)
        if agent { endAgentTake(keepingPictures: false) }
        sync()
        toast("No text to insert", "text.badge.minus")
        return
      }
      if let detail { log(.cleanupFallback, session: token, outcome: detail) }
      var final = output, usedModel = model, usedPrompt = prompt
      var transformFailed = false
      let request = isFront ? ask.trimmingCharacters(in: .whitespacesAndNewlines) : ""
      if isFront, let loading = reshapeReady, !request.isEmpty {
        let started = uptime
        do {
          let name = try await loading.value
          final = try await reshaper.reshape(output, request: request)
          usedModel = ReshapeNode.name + " · " + name
          usedPrompt = ReshapeNode.prompt + "\nRequest: " + request
          log(.transformed, session: token, seconds: uptime - started)
        } catch {
          try Task.checkCancellation()
          transformFailed = true
          log(.transformFailed, session: token, errorCode: (error as NSError).code)
        }
        cleanSeconds += uptime - started
      }
      // Practice and words for the feedback box never go aside, so these stay true.
      let practice = job.practice
      let forNote = !practice && isFront && takesNote && noting
      let inserts = !agent && !practice && !forNote
      // A cancel pressed while the model was working still applies, and two pastes at once
      // would mix.
      func mustWait() -> Bool {
        job.place == .front && cancelling || inserts && (pasting || sessionPasting)
      }
      var target: Destination?
      repeat {
        while mustWait() { try await Task.sleep(nanoseconds: 30_000_000) }
        // A draft is opened from a list, so there is no text box waiting for its words.
        if inserts, job.draft == nil { target = try await currentDestination() }
      } while mustWait()
      guard !Task.isCancelled else { return }
      if practice, tour != nil {
        complete(job)
        if agent { endAgentTake(keepingPictures: false) }
        practiceSpoke(final, shots: shots, handsFree: job.handsFree)
        sync()
        return
      }
      if forNote {
        complete(job)
        addToNote(final)
        sync()
        return
      }
      var result: DeliveryResult?, reason = DeliveryReason.missingField
      if agent {
        complete(job)
        // The pictures are safe in the prompt. What was said is not, so it waits in Drafts.
        if raw.isEmpty, job.draft == nil { _ = keepDraft(.noWords, kind: .speech, from: path, of: job) }
        putOnShelf(
          final, words: words, shots: shots, unheard: raw.isEmpty ? job.microphone ?? "" : nil,
          take: token)
        endAgentTake(keepingPictures: true)
        // The tour ended before these words came. They are kept, and go into no app.
        if practice { keepsPrompt = true }
        guard !final.isEmpty else {
          sync()
          deliverPrompt()
          return
        }
      } else if !practice {
        job.step = .delivering
        let (delivery, clipboard, now) = (delivery, clipboard, uptime)
        let countdown = isFront ? prefs.undoSeconds : 0
        (result, reason) = await DeliveryQueue.run(on: deliveries) {
          // The focused field and selection as they are at the very last moment.
          let box = target.map { $0.atCurrentCaret() ?? $0 }
          let result = delivery.send(
            final, id: token, to: box, clipboard: clipboard, now: now, countdown: countdown)
          return (result, delivery.lastReason)
        }
        job.step = .delivered
      }
      let shown = isFront
      complete(job)
      var e = Entry(
        raw: raw, clean: final, model: detail.map { usedModel + " · " + CleanupEngine.says($0) } ?? usedModel,
        mode: prefs.mode, profile: profile, application: job.app, seconds: job.seconds,
        asrSeconds: recognized - started, cleanSeconds: cleanSeconds, dictionary: terms,
        instruction: usedPrompt)
      e.id = token
      if prefs.keepAudio {
        let name = e.id.uuidString + ".wav"
        do {
          try Files.fm.moveItem(at: path, to: root.appendingPathComponent("Recordings/" + name))
          e.audioFile = name
        } catch { message = "Recording could not be archived." }
      }
      library.entries.insert(e, at: 0)
      if !lockedLibrary {
        // Until the words are on disk the recording stays, so a crash in between loses nothing.
        job.ownsFile = false
        save { [weak self] in
          try? Files.fm.removeItem(at: path)
          if let draft = job.draft { self?.salvaged(draft) }
        }
      }
      if shown {
        notice = detail.map(CleanupEngine.says) ?? ""
        sync()
      }
      if practice, !agent {
        sync()
        toast("Saved in History", "clock")
        return
      }
      guard let result else {
        log(.delivery, session: token, seconds: e.cleanSeconds, model: model, outcome: "shelf")
        deliverPrompt()
        return
      }
      log(.delivery, session: token, seconds: e.cleanSeconds, model: model, outcome: reason.rawValue)
      if shown {
        show(result, reason: reason, text: final)
        if transformFailed, !receipt.isEmpty {
          receipt = "Couldn't transform · kept as spoken"
          receiptUntil = max(receiptUntil, uptime + 3)
          onHUD(true)
        }
      } else {
        holdReceipt(result, reason: reason, text: final)
      }
      // The words of the next take wait for this, so Return sends only what was said here.
      if let from = job.sendFrom, let target {
        await pressReturn(after: result, into: target, finishedAt: from)
      }
    } catch {
      let empty = NoSpeech.matches(error)
      if let listened = job.listened { unheard(listened) }
      // A cough or a door while listening for jobs is not worth a word.
      guard job.place != .dropped, !(empty && job.listened != nil) else { return }
      message = error.localizedDescription
      log(.processingFailed, session: token, outcome: empty ? "noSpeech" : isFront ? phase.rawValue : "aside",
          errorCode: (error as NSError).code, decibels: empty ? job.heard : nil)
      if empty { tourUnheard() }
      let why = empty
        ? (Self.unheard(job.microphone), "mic.slash")
        : ("Couldn't transcribe this recording", "exclamationmark.circle")
      guard isFront else {
        // The widget belongs to the next take, so nothing is asked.
        let saved = keepDraft(empty ? .noWords : .failed, kind: .speech, from: path, of: job)
        // One that could not be moved is tried again at the next launch.
        if !saved, CancelCountdown.applies(to: job.seconds) { job.ownsFile = false }
        if saved || !empty { held.append(HeldReceipt(text: why.0, icon: why.1, drafted: saved)) }
        return
      }
      // Keep can only help when a retry might succeed. A take with no words, or one
      // whose retry already failed, goes to Drafts instead of asking again. So does one
      // that another take is waiting for.
      if job.draft != nil {
        discardReceipt = empty
          ? ("No words in this draft", "mic.slash") : ("Couldn't transcribe this draft", "exclamationmark.circle")
        discard()
        return
      }
      if empty || retry || afterPaste != nil {
        discardReceipt = why
        draftReason = empty ? .noWords : .failed
        saveDraft()
        return
      }
      job.ownsFile = false
      needsRetry = true
      startCancelling("Transcription stopped", "exclamationmark.circle", .failed)
    }
  }
  func cancel() {
    if salvaging != nil {
      discardReceipt = ("Still in Drafts", "xmark")
      return discard()
    }
    startCancelling("Cancelled", "xmark", .cancelled)
  }
  /// Holds the take and asks what to do with it, so an accidental cancel loses nothing.
  private func startCancelling(_ receipt: String, _ icon: String, _ reason: Draft.Reason) {
    // Its words are going in right now. That is over in a moment, and Undo comes after it.
    guard phase != .idle, front?.step != .delivering else { return }
    if snapState == .picking { snapPicker?.cancel() }
    discardReceipt = (receipt, icon)
    // A take that was cancelled, even if kept after all, is not sent, and nothing follows it.
    front?.sendFrom = nil
    afterPaste = nil
    guard !cancelling else { return }
    draftReason = reason
    if phase == .recording || phase == .paused { elapsed = recorder.elapsed }
    guard CancelCountdown.applies(to: elapsed) else {
      discard()
      return
    }
    wasPaused = phase == .paused
    if phase == .recording { recorder.pause() }
    countdown = CancelCountdown(at: uptime)
    cancelFraction = 0
    cancelling = true
    log(.cancelling, session: state.id)
    sync()
  }
  func keep() {
    if snapAsks { return keepFilming() }
    guard cancelling else { return }
    let retry = needsRetry, ended = captureEnded
    endCountdown()
    log(.kept, session: state.id)
    switch phase {
    case .recording, .paused:
      recordingLocked = true  // The hold keys are no longer down.
      do {
        if ended { throw Issue("The recording was interrupted.") }
        if !wasPaused { try recorder.resume() }
        sync()
        followEyes()
      } catch {
        // The microphone is gone, so transcribe what was captured.
        finish()
      }
    case .transcribing, .cleaning:
      sync()
      if retry, let front { process(front, retry: true) }
    case .idle: break
    }
  }
  /// The dictation shortcut during the countdown puts the cancelled take in Drafts and
  /// starts a new one, so a fresh start never waits for the countdown.
  func draftAndBegin(locked: Bool, agent: Bool = false) {
    saveDraft()
    guard phase == .idle else { return }
    recordingLocked = locked
    begin(agent: agent)
  }
  private func endCountdown() {
    countdown = nil
    cancelling = false
    cancelFraction = 0
    captureEnded = false
    needsRetry = false
  }
  func discardSilently() {
    discardReceipt = ("", "")
    discard()
  }
  /// Ends the take and puts it in Drafts, unless it is too short to be worth it.
  func saveDraft() {
    if snapAsks { return draftSnap() }
    guard phase != .idle, front?.step != .delivering else { return }
    settleSession()
    if phase == .recording || phase == .paused {
      if !captureEnded { elapsed = recorder.elapsed }
      recorder.stop()  // Closes the file, so it can be moved.
    }
    let saved = file.map { keepDraft(draftReason, kind: agentTake ? .magic : .speech, from: $0) } ?? false
    if saved, draftReason == .cancelled { discardReceipt = (Self.drafted, "tray.and.arrow.down") }
    discard()
    if saved { offerDrafts() }
  }
  /// OpenCapture quits before this take was words.
  private func leaveOpen(_ job: TakeJob) {
    job.place = .dropped
    job.task?.cancel()
    // One that cannot be moved now is found at the next launch.
    job.ownsFile = !CancelCountdown.applies(to: job.seconds)
    _ = keepDraft(.leftOpen, kind: .speech, from: job.path, of: job)
  }
  func offerDrafts() {
    offersDrafts = true
    receiptUntil = max(receiptUntil, uptime + 5)
    onHUD(true)
  }
  /// `job` is the take when it may not be the one the widget shows.
  private func keepDraft(
    _ reason: Draft.Reason, kind: Draft.Kind, from path: URL, of job: TakeJob? = nil
  ) -> Bool {
    let seconds = job?.seconds ?? elapsed
    guard (job == nil ? salvaging : job?.draft) == nil, CancelCountdown.applies(to: seconds) else {
      return false
    }
    let draft = Draft(
      kind: kind, reason: reason, seconds: seconds, app: job?.app ?? capturedApp,
      bundle: job?.bundle ?? capturedBundle)
    do { try drafts.add(draft, moving: path) } catch {
      message = "Couldn't save this recording in Drafts. " + error.localizedDescription
      return false
    }
    log(.drafted, session: job?.id ?? state.id, outcome: reason.rawValue)
    guard kind == .magic, !pictures.isEmpty else { return true }
    let taken = pictures, folder = takeFolder, earlier = draftWork, spots = circleSpots
    pictures = []
    takeFolder = nil
    draftWork = Task {
      await earlier?.value
      var shots = [Shot]()
      for picture in taken { if let shot = await picture.value { shots.append(shot) } }
      drafts.add(spots.finished(shots), to: draft.id, from: folder)
      if let folder { shelfFolder.remove(folder) }
    }
    return true
  }
  /// Drops the active take immediately.
  func discard() {
    if snapAsks { return dropSnap() }
    guard front?.step != .delivering else { return }
    settleSession()
    let ownsFile = phase == .recording || phase == .paused || needsRetry
    let token = state.id
    guard state.apply(.cancel) else { return }
    let receipt = discardReceipt
    discardReceipt = ("Cancelled", "xmark")
    keepsPrompt = false
    endCountdown()
    endTransform()
    log(.cancelled, session: token)
    front?.place = .dropped
    front?.task?.cancel()
    front = nil
    openingMicrophone = false
    recorder.stop()
    if ownsFile, let file { try? Files.fm.removeItem(at: file) }
    self.file = nil
    if agentTake { endAgentTake(keepingPictures: false) }
    let fromDraft = salvaging != nil
    salvaging = nil
    draftReason = .cancelled
    sync()
    toast(receipt.0, receipt.1)
    if fromDraft { offerDrafts() }
  }
  func failRecording(_ reason: String) {
    if phase == .recording || phase == .paused {
      message = reason
      captureEnded = true
      startCancelling("Recording interrupted", "mic.slash", .interrupted)
      recorder.stop()
    } else if filmVoice?.seconds == nil {
      // The video goes on, with its own sound.
      dropVoice()
      onHUD(true)
    }
  }
  func sync() {
    phase = state.phase
    if phase != .recording { quietMicrophone = nil }
    followPointer()
    followEar()
    onMenu()
    onHUD(true)
  }
  func show(_ result: DeliveryResult, reason: DeliveryReason, text: String) {
    switch result {
    case .inserted(let token):
      toast("Pasted", "checkmark")
      ticket = token
      remaining = token == nil ? 0 : library.preferences.undoSeconds
      undoUntil = uptime + Double(remaining)
      receiptUntil = uptime + 0.95
      onMenu()
    case .pasteDispatched:
      toast("Paste sent", "doc.on.clipboard")
      receiptUntil = uptime + 0.95
      onMenu()
    case .clipboard, .retained:
      // Editors can reformat a successful paste or stop exposing their value.
      // Never reveal the transcript or claim failure on an inconclusive readback.
      if reason == .editUnconfirmed {
        dismissReceipt()
        onMenu()
        return
      }
      let copied: Bool
      if case .clipboard = result { copied = true } else { copied = false }
      toast(
        copied ? "Copied to clipboard" : "Saved in History", copied ? "doc.on.clipboard" : "clock")
      guard reason == .missingField else {
        receiptUntil = uptime + 0.95
        return
      }
      previewText = text
      previewFraction = 1
      receiptSpan = 6
      receiptUntil = uptime + receiptSpan

    case .duplicate: break
    }
    onHUD(true)
  }
  func copyPreview() {
    guard !previewText.isEmpty else { return }
    if clipboard.put(previewText) { toast("Copied", "checkmark") }
  }
  /// Copies a saved dictation. During a take the widget keeps showing the take.
  @discardableResult func copy(_ id: UUID) -> Bool {
    guard let entry = library.entries.first(where: { $0.id == id }) else { return false }
    let copied = clipboard.put(entry.text)
    if phase == .idle {
      toast(copied ? "Copied" : "Could not copy", copied ? "checkmark" : "exclamationmark.triangle")
    }
    return copied
  }
  func forgetUndo() {
    ticket = nil
    remaining = 0
  }
  func dismissReceipt() {
    clearResult()
    receipt = ""
    remaining = 0
    ticket = nil
    onHUD(false)
  }

  func undo() {
    let ok = ticket?.undo(at: uptime) == true
    log(.undo, outcome: ok ? "restored" : "declined")
    toast(
      ok ? "Insertion undone" : "Text changed · undo expired", ok ? "arrow.uturn.backward" : "lock")
  }
  func toast(_ text: String, _ icon: String) {
    clearResult()
    previewFraction = 1
    receiptSpan = 3
    receipt = text
    receiptIcon = icon
    ticket = nil
    remaining = 0
    receiptUntil = uptime + 3.0
    onHUD(true)
    onMenu()
  }
  func tick(interactive: Bool) {
    if afterWriting != nil { runAfterWriting() }
    followEar()
    hearJobs()
    if interactive { keys.followSecureInput() }
    if let countdown {
      cancelFraction = countdown.fraction(at: uptime)
      if countdown.expired(at: uptime) { saveDraft() }
    }
    if let snapCountdown {
      cancelFraction = snapCountdown.fraction(at: uptime)
      if snapCountdown.expired(at: uptime) { draftSnap() }
    }
    if phase == .recording && !cancelling {
      elapsed = recorder.elapsed
      meter.add(recorder.power)
      followQuiet()
    }
    followSession()
    followDeleted()
    followKept()
    followClearing()
    tickTour()
    if snapState == .filming, let snapStarted {
      let seconds = Int(uptime - snapStarted)
      if snapSeconds != seconds { snapSeconds = seconds }
      followFace()
      followArea()
      followDisplay()
      notePointer()
    }
    syncGlow()
    tickDemo()
    if phase == .idle && !receipt.isEmpty {
      if showsResult {
        // It stays while the pointer is on it, or while words are being added.
        if widgetHovered || adding || working {
          receiptUntil = uptime + previewFraction * receiptSpan
        }
        previewFraction = min(1, max(0, (receiptUntil - uptime) / receiptSpan))
      } else if widgetHovered, offersDrafts || receipt == Self.tossed || receipt == Self.archived {
        // A card with a button never leaves while someone reaches for it.
        receiptUntil = max(receiptUntil, uptime + 1.5)
      }
      if uptime >= receiptUntil {
        receipt = ""
        clearResult()
        onHUD(false)
        onMenu()
      }
    }
    followHeld()
    if ticket != nil {
      let left = max(0, Int(ceil(undoUntil - uptime)))
      if remaining != left {
        remaining = left
        if left == 0 { ticket = nil }
        onMenu()
      }
    }
    if interactive, uptime - lastAccessCheck > 1.2 {
      lastAccessCheck = uptime
      refreshPermissions()
      onDockCheck()
      if lastShelfSweep == 0 || uptime - lastShelfSweep > 1800 {
        lastShelfSweep = uptime
        drafts.removeOld()
        if let pastedShelf, let folder = pastedShelf.folder,
          !Files.fm.fileExists(atPath: folder.path) { self.pastedShelf = nil }
        shelfFolder.removeOld(keeping: [shelf?.folder, takeFolder].compactMap { $0 })
      }
    }
  }
  /// A video that is being recorded is finished first, so the file is complete.
  private func settleSnap() async {
    quitting = true
    snapPicker?.cancel()
    if snapAsks { draftSnap() } else if snapState == .filming { finishSnap() }
    let limit = uptime + 16
    while snapState != .off, uptime < limit { try? await Task.sleep(nanoseconds: 30_000_000) }
  }
  func shutdown() async {
    dropEar()
    await settleSnap()
    for picture in filmPictures.values { _ = await picture.value }
    await settleDemo()
    faceSource?.stop()
    timer?.invalidate()
    keys.stop()
    trail.stop()
    highlight.hint.follow(nil)
    if !cancelling { draftReason = .leftOpen }
    saveDraft()
    for job in jobs where job.place != .dropped {
      // Words that are going in now arrive and are saved. The rest goes to Drafts.
      if job.step == .working { leaveOpen(job) } else { await job.task?.value }
    }
    await draftWork?.value
    writer.flush()
    await cleanup.stop()
    await reshaper.stop()
  }
}
