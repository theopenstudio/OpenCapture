import DictationCore
import Foundation

enum FeatureTopic: String, CaseIterable {
  case speak = "Speak", magic = "Highlight", snap = "Screen Snap"
  case after = "After you capture", find = "Find it again", app = "OpenCapture"
}
enum FeatureIcon: Equatable { case symbol(String), mode(CaptureMode) }

/// One thing OpenCapture can do, in the words people read. Shortcuts can be changed, so texts
/// name them as `{dictate}`, `{lock}`, `{highlight}`, `{snap}`, `{record}`, `{recordFace}`,
/// `{preview}`, `{send}`, `{paste}` and `{cancel}`.
struct Feature: Identifiable {
  /// Permanent. Links, demo files and the switches below use it.
  let slug: String
  let topic: FeatureTopic
  let title: String
  /// How to do it, with every button named as the app names it.
  let summary: String
  var highlights = [String]()
  /// What people would type when looking for it.
  let intents: [String]
  /// From CHANGELOG.md. `FeatureCatalog.first` when it is older than that.
  let since: String
  let icon: FeatureIcon
  var destination: Page?
  /// The part of Settings it is in.
  var section: String?
  /// Its demo needs the OpenCapture window on screen.
  var inWindow = false
  var id: String { slug }
}

/// The only place where features are explained. The Features page, the `?` buttons and
/// FEATURES.md all read it.
enum FeatureCatalog {
  static let first = "1.6"
  static func feature(_ slug: String) -> Feature? { all.first { $0.slug == slug } }

  static let all: [Feature] = [
    // MARK: Speak
    Feature(
      slug: "dictate", topic: .speak, title: "Speak, and your words are pasted",
      summary:
        "Click in a text box in any app. Hold {dictate}, speak, and let go. Your words are pasted at the cursor.",
      highlights: [
        "The words go to the text box you are in when they are ready, so you can move on while you speak.",
        "You can type with the other hand. Ordinary keys still work while it records.",
        "Speak again right away. The next recording starts while the last words are still on their way, and they arrive in order.",
        "Your voice becomes text on this Mac. No account and no internet needed.",
      ],
      intents: ["voice typing", "dictate", "speech to text", "how do I start", "talk instead of typing"],
      since: first, icon: .mode(.speech), destination: .desk),
    Feature(
      slug: "hands-free", topic: .speak, title: "Talk without holding any keys",
      summary:
        "Press {lock}, or rest the pointer on the widget above the Dock and click **Speech**. Let go and keep talking. To finish, press {dictate} again or click the checkmark.",
      highlights: [
        "You can also press {lock} in the middle of a hold.",
        "The checkmark, **Pause** and the wand appear in the widget only when you are hands-free.",
      ],
      intents: ["lock recording", "long dictation", "keep recording", "stop holding keys"],
      since: first, icon: .symbol("lock.fill"), destination: .settings, section: "Shortcuts"),
    Feature(
      slug: "talk-and-send", topic: .speak, title: "Talk and send with one button",
      summary:
        "Hold {send}, speak, and let go. Or tap it, speak, and tap it again. Your words are pasted and Return is pressed, so a message goes off in one go.",
      highlights: [
        "Use a mouse button itself: in **Settings → Shortcuts**, click **Talk and send button** and press it. Hold it to talk, or click it to start and again to finish.",
        "Mouse software can also press {send} for you. Some software only taps the keys, so holding does not work that way.",
        "Return is pressed only when OpenCapture sees your words arrive in the text box. In Terminal and other places it cannot check, the words are pasted and Return is yours.",
        "Finish with the checkmark or the dictation keys and nothing is sent.",
        "Turn **Press Return after pasting** off, or choose other keys, in **Settings → Shortcuts**.",
      ],
      intents: ["mouse button", "send message by voice", "press enter after dictation", "Logitech shortcut"],
      since: "1.26.0", icon: .symbol("paperplane"), destination: .settings, section: "Shortcuts"),
    Feature(
      slug: "tap-to-toggle", topic: .speak, title: "Tap once instead of holding",
      summary:
        "Open **Settings → Shortcuts** and set **Activation** to **Tap to toggle**. Then tap {dictate} to start and tap it again to finish.",
      highlights: ["**Hold to talk** is the usual setting."],
      intents: ["toggle", "push to talk", "press once to record", "holding keys hurts"],
      since: first, icon: .symbol("hand.tap"), destination: .settings, section: "Shortcuts",
      inWindow: true),
    Feature(
      slug: "pause", topic: .speak, title: "Pause, then carry on",
      summary:
        "While you record hands-free, click **Pause** in the widget. Click **Resume** to carry on in the same recording.",
      highlights: [
        "Want a key for it? Choose one next to **Pause / resume** in **Settings → Shortcuts**.",
        "If the screen is on too, it rests as well and comes back when you resume.",
        "A video that began with **Screen** cannot be paused.",
      ],
      intents: ["pause", "resume", "take a break while recording"],
      since: first, icon: .symbol("pause.fill"), destination: .settings, section: "Shortcuts"),
    Feature(
      slug: "save-this", topic: .speak, title: "Stop an accidental cancel",
      summary:
        "Press {cancel} or click the x on a recording of 3 seconds or more, and OpenCapture asks **Save this?** Choose **Keep going**, **Save draft** or **Discard**.",
      highlights: [
        "If you do nothing for 5 seconds, it is saved as a draft.",
        "Cancelling a screen video with its x asks the same.",
        "Shorter recordings are dropped at once.",
        "Starting a new recording also saves the old one as a draft.",
      ],
      intents: ["cancel", "escape", "I pressed esc by mistake", "keep my recording", "discard"],
      since: "1.13.0", icon: .symbol("xmark.circle")),
    Feature(
      slug: "quiet-microphone", topic: .speak, title: "Know when the microphone is silent",
      summary:
        "If the microphone hears nothing for 4 seconds after you start, the widget says **Can't hear you** with the microphone's name. Click **Change** to choose another one.",
      highlights: [
        "Recording goes on, and the warning goes away when sound comes in.",
        "If the sound stops later in a recording, it warns after 15 seconds. Pauses to think are left alone.",
      ],
      intents: [
        "microphone not working", "wrong microphone", "muted", "no speech heard", "it does not hear me",
      ],
      since: "1.14.0", icon: .symbol("mic.slash")),
    Feature(
      slug: "choose-microphone", topic: .speak, title: "Choose the microphone and camera",
      summary:
        "Right-click the widget and open **Microphone** or **Camera**. Pick one, or **Same as Mac** to use what your Mac uses.",
      highlights: [
        "It works while you dictate. The same recording goes on with the new microphone.",
        "The choice is only for OpenCapture. Your Mac's sound input stays as it is.",
        "If the one you chose is unplugged, the Mac's is used until it is back.",
        "A video keeps the microphone it started with. The camera can be changed while it records, with the arrow beside your face button.",
        "Both are also in the small settings of the widget, and in **Settings → General** and **Settings → Screen Snap**.",
      ],
      intents: [
        "change microphone", "switch mic", "headset", "input device", "change camera", "webcam",
      ],
      since: "1.22.0", icon: .symbol("mic.badge.plus"), destination: .settings, section: "General"),
    Feature(
      slug: "spoken-commands", topic: .speak, title: "Say punctuation and new lines",
      summary:
        "Say the mark or the break as you talk. **Hello comma world period** becomes **Hello, world.** Say **new line**, **new paragraph** or **bullet point** to lay out the text.",
      highlights: [
        "Marks: comma, period, full stop, question mark, exclamation mark, colon.",
        "Say **quote** before and after a phrase to put it in quotation marks.",
        "Say **scratch that** to drop the phrase you just said.",
        "Commands are in English and work in every writing mode.",
      ],
      intents: ["punctuation", "comma", "new line", "bullet list", "delete what I just said", "quotes"],
      since: first, icon: .symbol("textformat.abc.dottedunderline")),
    Feature(
      slug: "transform", topic: .speak, title: "Turn speech into an email or list",
      summary:
        "While you record hands-free, click the wand, **Add a prompt**. Type what to do with your words, such as **make this a short email**, and press Return. The result is inserted.",
      highlights: [
        "Press Return on an empty box to insert your words as usual.",
        "It needs a Gemma or Qwen model from **Settings → Models**. The model runs on this Mac.",
        "**History** keeps what you said and the result. Check names, numbers and translations.",
      ],
      intents: ["rewrite", "translate", "make it an email", "bullet points", "wand", "AI edit"],
      since: "1.7.0", icon: .symbol("wand.and.stars"), destination: .settings, section: "Models"),
    Feature(
      slug: "writing-modes", topic: .speak, title: "Choose how much gets cleaned up",
      summary:
        "Open **Settings → Words** and choose **Verbatim**, **Light** or **Polished** next to **Cleanup**.",
      highlights: [
        "**Verbatim** keeps your words and only applies spoken commands and your dictionary.",
        "**Light** removes filler words and stutters and makes small corrections. It is the usual setting.",
        "**Polished** also smooths grammar and flow. Check names and numbers.",
      ],
      intents: ["remove um and uh", "exact words", "fix grammar", "cleanup", "filler words"],
      since: first, icon: .symbol("text.badge.checkmark"), destination: .settings,
      section: "Words", inWindow: true),
    Feature(
      slug: "app-profiles", topic: .speak, title: "Write differently in each app",
      summary:
        "Open **Settings → Profiles** and turn on **Apply formatting by destination app**. Click **Choose application…**, pick a style, and click **Save**.",
      highlights: [
        "Styles: General, Email, Messaging, Coding, Notes and AI prompts.",
        "Mail, Messages, Notes and Xcode already have one.",
        "Styles need **Light** or **Polished**.",
      ],
      intents: ["style for email", "different app formatting", "tone", "profiles"],
      since: first, icon: .symbol("macwindow.badge.plus"), destination: .settings,
      section: "Profiles", inWindow: true),
    Feature(
      slug: "dictionary", topic: .speak, title: "Teach it names and terms",
      summary:
        "Open **Dictionary**. Type how you say it, then how it should be written, and click **Add entry**.",
      highlights: [
        "It also works as a shortcut. Say a short phrase to write a long one, such as a web address.",
        "When you make the same correction twice in **History**, it is suggested here. Click **Accept** to add it.",
      ],
      intents: ["wrong spelling", "custom words", "company name", "vocabulary", "text expansion"],
      since: first, icon: .symbol("character.book.closed"), destination: .dictionary,
      inWindow: true),

    // MARK: Highlight
    Feature(
      slug: "circle-things", topic: .magic, title: "Circle things while you record",
      summary:
        "Record with {dictate} or {record}. While you do, hold {highlight} and draw a circle around something with the pointer. No clicking. Let go of {highlight} and the line is gone.",
      highlights: [
        "The circle beside the widget does it without holding a key. At rest, one click starts hands-free **Speech** with highlighting on, and a small line over the pill says to draw a circle until you do. During a recording it switches highlighting on or off. It is off again when the recording ends.",
        "In **Command Mode**, hold ⌃⇧Space to speak. For hands-free use, tap Return while holding it. If you assign a shortcut like ⌃⇧⌘ in **Settings → Shortcuts**, tap Space while holding it instead. Tap the shortcut again to finish. You can also click the circle to start and finish.",
        "A streaming add-on can act while you speak. Other Command Mode add-ons wait until you finish. Esc stops pending work. It cannot undo completed actions. Listening stops after one minute.",
        "In T3 Code, automatic paste, Paste Back and saved prompts send the words first and all pictures and videos together. **Paste all** also sends files together.",
        "With a continuous jobs add-on, a click on the circle at rest, or ⌃⇧Space, turns taking jobs on: it listens until you turn it off, tells the add-on your words while you say them, and hands each sentence over when you pause. Holding {highlight} still highlights.",
        "A green line follows the pointer, so you see what you draw. Come back near the start and the circle closes by itself. Circles, ovals and boxes count, however sloppy. A zigzag, an arrow or a wedge does not.",
        "Circle the same thing again and it stays one picture, with its number at both places in your words. If the screen there has changed, or you circle something small inside a large circle, that is a new picture.",
        "In a dictation each circle gets a number and becomes a picture next to the words you were saying. In a video of the screen the line is in the video. A video of one window cannot have it.",
        "{highlight} types nothing and keeps its own job in the app you are in: a capital letter or an arrow with it down goes there and draws nothing. A click or a scroll goes there too, and you can go on circling. Dragging draws nothing. Choose another key next to **Highlight** in **Settings → Shortcuts**.",
        "A note under the pointer reminds you of the key. Turn it off with **Show the key under the pointer** in **Settings → Highlight**.",
        "While you record, a small sound wave sits under the pointer and moves with your voice, with a red dot before it while a video records. It is never in a video or a picture. Turn it off with **Show the sound wave under the pointer** in **Settings → Highlight**.",
        "Pictures need **Screen Recording**. Without it, your words are still kept.",
      ],
      intents: ["circle", "draw on screen", "highlight something", "green line", "numbered pictures", "annotate a video"],
      since: "1.31.0", icon: .symbol("lasso"), destination: .settings, section: "Highlight"),
    Feature(
      slug: "magic-capture", topic: .magic, title: "Show an AI what you mean",
      summary:
        "Click in the text box of an AI app. Hold {dictate} and talk. Hold {highlight} as well and circle what you mean. Let go, and your words and pictures are pasted.",
      highlights: [
        "The Claude, ChatGPT, Codex, T3 Code and Slack apps get your words with numbers for the pictures, then the pictures. A terminal gets the paths of the files.",
        "Browsers and other apps get your words, a link to each file and then the pictures. Code editors get the words and links only.",
        "Rather have links? Choose **Links** next to **Pictures arrive as** in **Settings → Highlight**.",
        "You can decide halfway. What you said before the first circle is in the prompt too.",
        "Circle nothing and it is an ordinary dictation, also when highlighting was on.",
        "Turn off **Paste when I let go** in **Settings → Highlight** to check each prompt first.",
        "Each prompt is kept in the **Drive** as a Magic Capture, with its pictures. Old ones that are not pinned go to the Trash.",
      ],
      intents: ["prompt with pictures", "AI agent", "magic capture", "send a screenshot to an AI", "point at things"],
      since: "1.9.0", icon: .mode(.magic), destination: .settings, section: "Highlight"),
    Feature(
      slug: "capture-session", topic: .magic, title: "Take pictures and videos while you talk",
      summary:
        "Click the circle beside the widget: it turns green and hands-free **Speech** starts. Keep talking. Press ⌃⇧A for an area, ⌃⇧W for the window under the pointer or ⌃⇧S for the whole screen. Add ⌘ for a video. When you finish, it is all one prompt.",
      highlights: [
        "In any hands-free dictation the same keys work from the start.",
        "What you capture is a small stack beside the recording pill. Click it for all of it, where the live preview is. Click it again, or anywhere else, to close it.",
        "Click to choose several, then **Paste**, **Copy** or drag them into any app. Recording goes on.",
        "**Delete all**, or **Delete 2** with two chosen, moves them to the Trash. **Undo** over the pill brings them back.",
        "To finish a video and go on talking, press its ⌃⇧ keys again or click the open eyes that are lit in the pill. {record} ends the whole recording.",
        "Pictures and videos are saved in the **Drive** at once, also if you cancel.",
      ],
      intents: [
        "session", "several screenshots", "record screen while talking", "working space",
        "screenshot of a window", "walkthrough",
      ],
      since: "1.21.0", icon: .symbol("rectangle.stack"), destination: .drive),
    Feature(
      slug: "edit-prompt", topic: .magic, title: "Edit a prompt before you paste",
      summary:
        "After you circled something hands-free, click the wand to finish and open the prompt above the Dock. Change the words or remove a picture. Then click a text box and press {paste}.",
      highlights: [
        "It also opens by itself when there is no text box, when no words were heard, or when a circle has no picture.",
        "Fold it away and it waits. The widget shows a small tray, and {paste} still pastes it.",
        "**Copy** puts the words and a link to each picture on the clipboard. **Clear** throws a prompt away that you have not pasted or copied.",
      ],
      intents: ["change prompt", "remove a picture", "prompt waiting", "ready to paste", "held prompt"],
      since: "1.9.0", icon: .symbol("square.and.pencil"), destination: .settings,
      section: "Highlight"),
    Feature(
      slug: "bring-back", topic: .magic, title: "Get your last prompt back",
      summary:
        "After a prompt is pasted, click **Bring back** on its card. Later, find it in the **Drive** or the menu bar and choose **Bring back**. It opens again, ready to edit or paste.",
      highlights: [
        "**Previous** on an open prompt shows the one you had before it.",
        "Every prompt you made is in the **Drive**, also after OpenCapture quits.",
      ],
      intents: ["lost prompt", "paste the prompt again", "previous prompt", "reuse prompt"],
      since: "1.9.1", icon: .symbol("arrow.uturn.backward")),

    // MARK: Screen Snap
    Feature(
      slug: "snap-picture", topic: .snap, title: "Take a picture of your screen",
      summary:
        "Press {snap}. Drag an area, click a window, or press Return for the whole screen. The picture is saved and copied.",
      highlights: [
        "Press Esc to give up.",
        "The widget and the picker are never in the picture.",
        "**Take a Picture…** in the menu bar opens the same picker.",
        "Snaps are ordinary files in **Recordings/Snaps** in your home folder, or in a folder you choose. Old ones that are not pinned go to the Trash.",
        "It needs **Screen Recording** permission.",
      ],
      intents: ["screenshot", "screen capture", "snip", "picture of a window"],
      since: "1.10.0", icon: .mode(.snap), destination: .settings, section: "Screen Snap"),
    Feature(
      slug: "snap-record", topic: .snap, title: "Record your screen with one shortcut",
      summary:
        "Hold {record} and the display under the pointer is recorded until you let go. Or tap it, and press {record} again to finish.",
      highlights: [
        "Drag to make it just an area, or click a window, in the first 3 seconds.",
        "While you hold, press Space to lock the recording. Let go and use your hands, then press {record} to finish.",
        "Esc while you hold cancels it. After 3 seconds it asks first.",
        "{recordFace} works the same and always adds your face for that video. {record} and Video in the picker follow **Show my face in videos** in **Settings → Screen Snap**.",
        "Move the pointer to another display and rest it there, and the same video goes on with that display.",
        "Either of the two finishes a video that runs, however it was started.",
        "Or click **Screen** in the widget, the menu bar or on **Home**.",
        "While you speak, {record} adds the screen to what you are saying. Pressed again, it finishes it all.",
        "Change both under **Settings → Shortcuts**.",
      ],
      intents: [
        "quick screen recording", "record shortcut", "record screen with face", "start recording",
        "hold to record", "lock a recording",
      ],
      since: "1.23.0", icon: .symbol("record.circle"), destination: .settings,
      section: "Screen Snap"),
    Feature(
      slug: "record-area", topic: .snap, title: "Record just an area or a window",
      summary:
        "Start with {record} or **Screen**. The whole screen records at once. In the first 3 seconds, drag to make it just that area, or click a window to make it just that window.",
      highlights: [
        "Do nothing and the whole screen goes on. Esc or any other key does the same, and still reaches your app.",
        "It works while you hold {record}, with {recordFace}, and when you add the screen while you talk.",
        "You get one file in the shape of what you chose, without the rest of your screen. Your voice is in it from the start.",
        "Click the **×** on the top edge of the area or window to change it. Drag a new area or click a window. Esc brings back your previous selection.",
        "While you choose again, the screen goes dark in the video. Your camera and voice keep going in the same file.",
      ],
      intents: [
        "record part of the screen", "record a window", "film an area", "crop a video",
        "select a region", "change area",
      ],
      since: "1.38.0", icon: .symbol("rectangle.dashed"), destination: .settings,
      section: "Screen Snap"),
    Feature(
      slug: "record-glow", topic: .snap, title: "See that your screen is recorded",
      summary:
        "While the screen is recorded, a soft red glow runs around what is in the video: the display, the area or the window.",
      highlights: [
        "It moves along with the window, and to another display when the video does.",
        "It is dim while the recording is paused, and gone as soon as the screen stops.",
        "It is never in a video or a picture, and clicks go through it.",
        "Turn it off with **Glow around what is recorded** in **Settings → Screen Snap**.",
      ],
      intents: ["red border", "am I recording", "recording frame", "red edge", "turn off the glow"],
      since: "1.38.0", icon: .symbol("rectangle.inset.filled"), destination: .settings,
      section: "Screen Snap"),
    Feature(
      slug: "add-screen", topic: .snap, title: "Add your screen while you talk",
      summary:
        "While you speak, click the closed eyes in the recording pill or press {record}. They open, and the display under the pointer is recorded too. Click the eyes again and the screen stops, while your voice goes on. {record} then ends the whole recording.",
      highlights: [
        "As often as you like, in one recording. Your voice has no gaps.",
        "While the screen is recorded, {record} finishes your voice and the screen together, as the checkmark does. A line under the pill says which keys end it.",
        "The left of the pill shows what is being recorded now: your voice, or your voice and the screen.",
        "It works for a recording that began with **Screen** too, when **Record my voice in videos** is on.",
        "When you finish it is one prompt: your words in order, with a mark where each video began. The videos are in the **Drive** too.",
        "If the screen cannot be recorded, your voice goes on.",
      ],
      intents: [
        "add screen to a dictation", "stop the screen and keep talking", "open eyes", "close eyes",
        "screen on and off", "voice and screen",
      ],
      since: "1.33.0", icon: .mode(.snap)),
    Feature(
      slug: "tap-picture", topic: .snap, title: "Two taps take a picture",
      summary:
        "While you record anything, tap {highlight} twice quickly. A picture of the display under the pointer is taken.",
      highlights: [
        "In a dictation the picture joins your words. In a video it is saved and the video goes on.",
        "The picture button in the recording pill does the same.",
        "A capital letter, or a click or an arrow with {highlight} down, never takes one.",
        "Holding {highlight} still highlights.",
        "A picture or video key pressed while your last words are still being written runs as soon as they are done.",
      ],
      intents: ["double tap", "quick picture", "screenshot while talking", "camera button", "shift twice"],
      since: "1.37.0", icon: .symbol("photo"), destination: .settings, section: "Highlight"),
    Feature(
      slug: "snap-during-video", topic: .snap, title: "Take a picture while you record",
      summary:
        "While a video records, press {snap} or click the picture button in the pill. A picture of the display under the pointer is saved, and the video goes on.",
      highlights: [
        "Tapping {highlight} twice takes one too.",
        "Take as many as you like. Each one is an ordinary snap.",
        "**Picture saved** shows over the pill.",
      ],
      intents: ["screenshot while recording", "photo during video", "picture in a recording"],
      since: "1.23.0", icon: .symbol("photo"), destination: .settings, section: "Screen Snap"),
    Feature(
      slug: "snap-preview", topic: .snap, title: "See what is being recorded",
      summary:
        "While a video records, the top of a live picture looks out over the pill. Rest the pointer on it or on the pill, or click it, and it grows. Leave, and it goes back.",
      highlights: [
        "Click the grown picture, or press {preview}, to pin it open. Do it again to let it go back.",
        "Next time it is as you left it.",
        "While only its top shows, it is redrawn less often. It is never in the video.",
      ],
      intents: ["live preview", "what am I recording", "check my face", "monitor the recording"],
      since: "1.29.0", icon: .symbol("eye"), destination: .settings, section: "Screen Snap"),
    Feature(
      slug: "snap-said", topic: .snap, title: "Read what you said in a video",
      summary:
        "Your words are written down on this Mac just after a video is saved. They are on its card above the Dock, and under the video in the Drive.",
      highlights: [
        "**Copy words** copies the text. **With times and pointer** adds when you said each line, on which display your pointer was and where, for an agent that cannot watch the video.",
        "Search in the Drive finds a video by what you said in it.",
        "The words, the pointer and your clicks are kept with the video file and are gone when it is. Never which keys you pressed.",
        "Words need **Record my voice in videos**. During a dictation they are in the prompt already.",
        "Turn it off with **Keep what you pointed at and said** in **Settings → Screen Snap**.",
      ],
      intents: [
        "transcript of a video", "copy the words of a recording", "where was my mouse", "pointer position",
        "video to text",
      ],
      since: "1.29.0", icon: .symbol("text.quote"), destination: .settings, section: "Screen Snap"),
    Feature(
      slug: "snap-video", topic: .snap, title: "Film your screen with your voice",
      summary:
        "Press {record} or click **Screen**, and talk. Your screen and your voice are in one video. Press {record} again or click the checkmark to finish.",
      highlights: [
        "Turn your voice off with **Record my voice in videos** in **Settings → Screen Snap**.",
        "Drag in the first 3 seconds for just an area, or click a window.",
        "The wand finishes the video and lets you add a prompt to it.",
        "The menu bar icon finishes the video too.",
      ],
      intents: ["screen recording", "record screen", "video with microphone", "screencast"],
      since: "1.10.0", icon: .symbol("video"), destination: .settings, section: "Screen Snap"),
    Feature(
      slug: "snap-folder", topic: .snap, title: "Choose where snaps are saved",
      summary:
        "Under **Settings → Screen Snap**, press **Change…** to pick a folder for pictures, and another for videos if you want them apart.",
      highlights: [
        "**Reset** goes back. The standard folder is **Recordings/Snaps** in your home folder.",
        "Changing folders moves and deletes nothing, and snaps in folders you chose before stay listed.",
        "In a folder you choose, only files OpenCapture saved there are listed, counted or tossed.",
        "If the folder is missing, such as on an unplugged drive, the snap goes to the standard folder and you are told.",
      ],
      intents: ["save location", "change folder", "screenshot folder", "external drive", "desktop"],
      since: "1.15.0", icon: .symbol("folder"), destination: .settings, section: "Screen Snap"),
    Feature(
      slug: "snap-face", topic: .snap, title: "Show your face in a video",
      summary:
        "Press {recordFace} and the screen records with your face in a round bubble. Drag it where you want it, also while recording.",
      highlights: [
        "**Show my face in videos** in **Settings → Screen Snap** is the saved camera choice for {record} and Video in the {snap} picker.",
        "While the screen records, click the person button in the pill to show your live face in the bottom right corner, or where you left it. Click again to hide it. The video goes on.",
        "The small arrow beside it picks the camera. It takes the one you chose, else the Mac's, else any that is connected.",
        "{recordFace} is always with your face and leaves the saved camera choice alone. The next video follows that choice.",
        "It works for an area, a window and the whole screen. In a window video the bubble sits inside the window.",
        "The camera is on only while your face is set up or in a video, and you are mirrored, as on screen.",
        "Without a camera, or with it unplugged or not allowed, the screen is still recorded and OpenCapture says so.",
        "It needs **Camera** permission, asked when you first turn it on. The picture stays on this Mac.",
      ],
      intents: ["webcam", "face cam", "camera bubble", "record myself", "picture in picture"],
      since: "1.16.0", icon: .symbol("person.crop.circle"), destination: .settings,
      section: "Screen Snap"),
    Feature(
      slug: "snap-paste", topic: .snap, title: "Paste every snap by itself",
      summary:
        "Open **Settings → Screen Snap** and set **Paste a snap by itself** to **Snap** or **Path**. The next snap goes straight to your cursor.",
      highlights: [
        "**Snap** pastes the picture or video. **Path** pastes where the file is.",
        "Terminals always get the path.",
        "It starts **Off**, so a snap is only copied. One that is pasted does not stay on the clipboard.",
      ],
      intents: ["auto paste screenshot", "file path", "paste into terminal"],
      since: "1.10.0", icon: .symbol("arrow.down.doc"), destination: .settings,
      section: "Screen Snap"),

    // MARK: After you capture
    Feature(
      slug: "result-card", topic: .after, title: "Catch words that had no text box",
      summary:
        "When there is nowhere to paste, your words are copied and shown on a card above the Dock. Paste them yourself, or click a text box and press {paste}.",
      highlights: [
        "The card is small and closes after a few seconds. Rest the pointer on it to read everything and keep it open.",
        "Words that were pasted are not copied, so what you had on the clipboard stays there.",
        "**Copy** copies the words again. They are also in **History**.",
      ],
      intents: ["where did my words go", "nothing was pasted", "copied to clipboard", "preview card"],
      since: first, icon: .symbol("text.bubble")),
    Feature(
      slug: "add-words", topic: .after, title: "Change your words after speaking",
      summary:
        "Rest the pointer on the card that shows your words and click **Add a prompt**. Type what to change, such as **shorter**, and press Return. The new words are copied.",
      highlights: [
        "It needs a Gemma or Qwen model from **Settings → Models**.",
        "Press {cancel} while it works to stop. Your words stay as they were.",
        "If the change does not work, your words stay as they were.",
      ],
      intents: ["edit the result", "make it shorter", "rewrite after dictating", "fix the text"],
      since: "1.10.0", icon: .symbol("wand.and.rays"), destination: .settings, section: "Models"),
    Feature(
      slug: "snap-prompt", topic: .after, title: "Ask something about a snap",
      summary:
        "Rest the pointer on the card of a new snap and click **Add a prompt**. Type your question and press Return. Your words and the snap are pasted together.",
      highlights: [
        "With no text box, it waits above the Dock. Click one and press {paste}.",
        "Clearing the prompt never deletes the snap.",
      ],
      intents: ["prompt with screenshot", "ask AI about a picture", "add text to a snap"],
      since: "1.10.0", icon: .symbol("questionmark.bubble")),
    Feature(
      slug: "snap-actions", topic: .after, title: "Copy, pin or toss a snap",
      summary:
        "Rest the pointer on the card of a new snap. It opens with **Copy** and icons for **Path**, **Pin** and **Toss**. Snaps under the camera and in the menu bar have the same four.",
      highlights: [
        "**Copy** copies the picture or video. **Path** copies where the file is.",
        "**Pin** keeps a snap easy to find, and it is never cleared.",
        "**Toss** moves it to the Trash. Click **Undo** to bring it back.",
        "Rest the pointer on the picture in the card to see it large, or drag it into another app.",
      ],
      intents: ["delete a screenshot", "undo delete", "drag a picture", "copy file path", "pin"],
      since: "1.10.0", icon: .symbol("pin")),
    Feature(
      slug: "paste-back", topic: .after, title: "Paste the last thing again",
      summary:
        "Click in a text box and press {paste}. Paste your last capture again, including its pictures and videos.",
      highlights: [
        "A prompt with pictures that is waiting is pasted first.",
        "A screen video in a speech capture goes with its words to destinations that accept files.",
        "If you corrected the words in **History**, you get the corrected ones.",
        "**Paste Back** is also in the menu bar.",
      ],
      intents: ["paste again", "repeat last dictation", "wrong text box", "paste somewhere else"],
      since: first, icon: .symbol("doc.on.clipboard"), destination: .settings, section: "Shortcuts"),
    Feature(
      slug: "undo-paste", topic: .after, title: "Take back the last paste",
      summary:
        "Right-click the widget or the menu bar icon and choose **Undo Last Paste**. The words are taken out and what was there before comes back.",
      highlights: [
        "It is there for 5 seconds after a paste. Change that with **Time to undo** in **Settings → General**.",
        "It only undoes when the text box is still as OpenCapture left it.",
        "It takes back dictated words. After a prompt with pictures, use the app's own undo.",
        "Some apps cannot confirm a paste. There, use the app's own undo.",
      ],
      intents: ["undo", "remove pasted text", "pasted in the wrong place"],
      since: first, icon: .symbol("arrow.uturn.left"), destination: .settings, section: "General"),

    // MARK: Find it again
    Feature(
      slug: "drive", topic: .find, title: "Find anything in your Drive",
      summary:
        "Open **Drive** in the OpenCapture window. Everything you said, circled, snapped and filmed is there, newest first. Search, or choose **Words**, **Magic Captures**, **Pictures**, **Videos** or **Pinned**. Click one to see it large.",
      highlights: [
        "Search by name, by what was said, the app, the kind or the day, such as **video December 27**.",
        "Copy it, play it, show it in Finder, or drag it into another app. **Bring back** holds a Magic Capture again.",
        "Rest the pointer on a card for **Copy**, **Pin** and more. The size at the top is everything together, and **Show in Finder** has it for each kind.",
        "Everything stays on this Mac. Words are kept until you delete them.",
        "Pictures, videos and Magic Captures that are not pinned go to the Trash after a while. Each card says how long it has.",
        "Turn off **Keep Magic Captures in the Drive** in **Settings → Highlight** to delete their pictures after 24 hours.",
      ],
      intents: ["storage", "library", "gallery", "all my recordings", "old screenshots", "find a prompt"],
      since: "1.13.0", icon: .symbol("externaldrive"), destination: .drive, inWindow: true),
    Feature(
      slug: "clearing", topic: .find, title: "Old captures clear themselves",
      summary:
        "Pictures, videos and Magic Captures that are not pinned stay for at most 7 days, the newest 50 of them. Older ones go to the Trash. Change both numbers under **Keep the newest** and **For at most** in **Settings → Storage**.",
      highlights: [
        "**Pin** one in the **Drive** to keep it for good. Words and dictations are not cleared.",
        "Put one back from the Trash and it stays from then on.",
        "Captures from before this arrived stay for another 7 days.",
        "Only files OpenCapture made are cleared. One you renamed in Finder stays.",
        "Something in use stays, such as a picture in a Magic Capture or a draft.",
      ],
      intents: ["auto delete", "clean up old screenshots", "why is it in the Trash", "keep longer", "days left"],
      since: "1.25.0", icon: .symbol("trash"), destination: .settings, section: "Storage"),
    Feature(
      slug: "capture-names", topic: .find, title: "Every capture has a name",
      summary:
        "Open **Drive**. Each card has a short name. Words and Magic Captures are named from what you said, pictures and videos from the largest text in them. To choose your own, right-click a card and choose **Rename…**, or open it and click the pencil.",
      highlights: [
        "Your name always wins. Leave it empty to get the automatic one back.",
        "Text in pictures is read on this Mac, one at a time, and never while you are recording.",
        "A picture or video with no text to read is called **Picture** or **Video** with the time.",
        "Files are never renamed or moved, so links you gave an agent go on working.",
        "Search finds names.",
      ],
      intents: ["rename", "title", "name my screenshots", "find by name"],
      since: "1.17.0", icon: .symbol("pencil"), destination: .drive, inWindow: true),
    Feature(
      slug: "tray", topic: .find, title: "See everything you captured",
      summary:
        "Click the OpenCapture icon in the menu bar. Choose a recording by date and time, newest first. See all its words, pictures and videos together.",
      highlights: [
        "**Copy last prompt** copies your latest dictation or prompt. **Copy entire prompt with photos** includes numbered file links.",
        "Choose **Paste** to send pictures where supported. Hover or use the keyboard to copy a single item.",
        "Drag a snap from the list into another app.",
        "**Open the Drive…** shows the same things large, with a search.",
        "Right-click the icon for a plain menu with your last three dictations.",
        "Hide or show the icon with **Show menu bar icon** in **Settings → General**.",
      ],
      intents: ["menu bar", "recent captures", "copy something I said earlier", "clipboard history"],
      since: "1.10.0", icon: .symbol("menubar.rectangle"), destination: .settings,
      section: "General"),
    Feature(
      slug: "tray-filters", topic: .find, title: "Show only one kind of capture",
      summary:
        "Click the menu bar icon, then **Words**, **Pictures**, **Videos**, **Prompts** or **Pinned**. Click **Clear filter** to see everything again.",
      highlights: ["The list always opens with everything in it."],
      intents: ["filter", "only pictures", "find a video", "pinned snaps"],
      since: "1.12.0", icon: .symbol("line.3.horizontal.decrease.circle")),
    Feature(
      slug: "camera-shelf", topic: .find, title: "Capture Shelf",
      summary:
        "Rest the pointer on the camera at the top of your screen. Pinned and recent snaps drop down. Drag one into any app.",
      highlights: [
        "The number of captures shows at the top: a small pill on a display without a camera housing, or just under the camera. With nothing on the shelf there is no number.",
        "Captures show their age and time, newest first. Pins sit in a smaller row above. Hover or click a capture to see its transcript and attachments below. Drag the top thumbnail for the transcript and files together, or drag one attachment below.",
        "**Remove Attachment** takes one item off the shelf. **Clear Capture** clears the selected recording or standalone snap. **Clear Shelf** clears across recordings. Clearing keeps pinned snaps and the attachments of pinned prompts.",
        "Your files and saved prompts stay intact. **Undo** puts items back on the shelf. **Toss** moves a file to the Trash.",
        "A video plays when the pointer rests on it, with buttons to mute it and open it large. It is silent while you record. With Reduce Motion, click **Play**.",
        "After a recording that saved two or more captures, a small space over the pill says how many, with **Delete** and **Keep**. Doing nothing keeps them, and **Undo** brings deleted ones back.",
        "After other recordings that captured something, it drops down by itself and shows what was saved. **Last recording** and **All** switch between the two. Turn that off with **Drop the shelf after a recording** in **Settings → Screen Snap**.",
        "It also opens while you record.",
        "Turn it off with **Show snaps under the camera** in **Settings → Screen Snap**.",
      ],
      intents: ["notch", "recent screenshots", "shelf", "top of the screen", "archive", "clear the shelf"],
      since: "1.10.0", icon: .symbol("camera"), destination: .settings, section: "Screen Snap"),
    Feature(
      slug: "drafts", topic: .find, title: "Rescue a lost recording",
      summary:
        "Open **Drafts** in the menu bar tray or in the OpenCapture window. Play the recording and see its picture or sound. Then choose **Turn into words**, **Turn into a prompt**, **Save the video** or **Delete**.",
      highlights: [
        "Recordings of 3 seconds or more wait here when they were cancelled, had no words heard, failed, or were cut off by a quit or crash.",
        "**Drafts** shows only when there are any.",
        "A draft cannot be continued.",
        "Drafts stay on this Mac and are deleted after 7 days.",
        "A video cut off by a crash cannot be rescued.",
      ],
      intents: ["lost recording", "recover", "crash", "cancelled by mistake", "no words heard", "drafts"],
      since: "1.13.0", icon: .symbol("tray.and.arrow.down"), destination: .drafts, inWindow: true),
    Feature(
      slug: "history", topic: .find, title: "Search everything you said",
      summary:
        "Open **History** and type in **Search everything you said**. Click a dictation to read all of it and see what was heard. Click **Copy** to use it again.",
      highlights: [
        "The search looks at the words, the name, the app they went to and the model.",
        "Delete one dictation from its details, or all of them in **Settings → Storage**.",
      ],
      intents: ["find old dictation", "search", "transcripts", "delete history"],
      since: first, icon: .symbol("clock.arrow.circlepath"), destination: .history, inWindow: true),
    Feature(
      slug: "corrections", topic: .find, title: "Correct, approve and export dictations",
      summary:
        "In **History**, choose a dictation and click **Correct it**. Fix the text and click **Save correction**. Turn on **Good example**, then click **Export approved…** at the top.",
      highlights: [
        "Approved examples show the cleanup model how you like to write.",
        "The export is a JSONL file for training a model of your own.",
        "Changing a correction clears its approval.",
      ],
      intents: ["fix a mistake", "export", "training data", "thumbs up", "jsonl"],
      since: first, icon: .symbol("checkmark.seal"), destination: .history, inWindow: true),
    Feature(
      slug: "retained-audio", topic: .find, title: "Keep the sound of your dictations",
      summary:
        "Open **Settings → Words** and turn on **Keep the sound of dictations**. In **History**, click **Play** to hear a dictation, or **Show audio in Finder** to find the file.",
      highlights: [
        "It starts off, so the sound is deleted when the words are ready.",
        "**Delete audio…** removes the sound and keeps the words.",
      ],
      intents: ["save audio", "wav file", "listen again", "delete audio"],
      since: first, icon: .symbol("waveform.circle"), destination: .settings, section: "Words",
      inWindow: true),

    // MARK: OpenCapture
    Feature(
      slug: "home", topic: .app, title: "See your day at a glance",
      summary:
        "Open the OpenCapture window. **Home** shows what needs you, what is happening now, what you just captured, and today by the hour.",
      highlights: [
        "**Needs you** holds permissions that are missing, drafts you can rescue, a prompt that waits to be pasted, and words worth adding to the dictionary.",
        "Click **Speech** or **Screen** to start. The keys next to them do the same from any app.",
        "Click a capture under **Just captured** or **Today** to see it large.",
      ],
      intents: ["dashboard", "overview", "today", "what did I do today", "start page", "timeline"],
      since: "1.18.0", icon: .symbol("house"), destination: .desk, inWindow: true),
    Feature(
      slug: "search", topic: .app, title: "Search everything from one place",
      summary:
        "In the OpenCapture window, press **⌘K** or click the search bar at the top. Type a word and press Return to open the first result.",
      highlights: [
        "It finds captures, settings, features and pages.",
        "Use the up and down arrows to choose another result. Press Esc to close it.",
      ],
      intents: ["command k", "find a setting", "go to", "quick open", "where is"],
      since: "1.18.0", icon: .symbol("magnifyingglass"), destination: .desk, inWindow: true),
    Feature(
      slug: "widget", topic: .app, title: "Start anything from the widget",
      summary:
        "Rest the pointer on the small bar above the Dock. It opens with **Speech**, **Screen** and **Settings**, and the highlight circle beside them. Click one to start. The circle starts **Speech** with highlighting on.",
      highlights: [
        "The name of each icon and your keys for it show above it.",
        "**Screen** records the display the pointer is on, right away. Click the checkmark or press {record} to finish.",
        "Rest the pointer on any other button to read what it does.",
        "It stays when you close the OpenCapture window. Right-click it to quit.",
      ],
      intents: ["floating bar", "buttons above the Dock", "start without a shortcut", "quit"],
      since: "1.10.0", icon: .symbol("capsule")),
    Feature(
      slug: "shortcuts", topic: .app, title: "Choose your own keys",
      summary:
        "Open **Settings → Shortcuts**. Click the keys next to an action and press the new ones.",
      highlights: [
        "OpenCapture tells you when two shortcuts would get in each other's way.",
        "**Restore default shortcuts** brings back the first ones.",
      ],
      intents: ["change shortcut", "hotkey", "keyboard", "keys conflict"],
      since: first, icon: .symbol("keyboard"), destination: .settings, section: "Shortcuts",
      inWindow: true),
    Feature(
      slug: "quick-settings", topic: .app, title: "Change settings from the widget",
      summary:
        "Rest the pointer on the widget and click **Settings**. Change the shortcuts, what is pasted by itself, the microphone and the camera. Click **All settings…** for the rest.",
      highlights: [
        "Click the keys next to a name, then press the new ones.",
        "**Feedback** opens a box for an idea or a problem.",
      ],
      intents: ["quick settings", "small settings box", "paste when I let go"],
      since: "1.10.0", icon: .symbol("slider.horizontal.2.square")),
    Feature(
      slug: "settings", topic: .app, title: "Find every setting",
      summary:
        "Open **Settings** and pick a part on the left, or type what you are looking for in **Search settings**.",
      highlights: [
        "**General** shows the permissions OpenCapture needs. Click **Allow** next to one that is missing.",
        "The window is dark. Choose **Light** or **Match Mac** next to **Appearance** in **General**.",
        "**Words**, **Highlight** and **Screen Snap** each have their own part. All keys are together in **Shortcuts**.",
        "**Screen Recording** is only for what you circle, snaps, videos and demos.",
      ],
      intents: ["permissions", "preferences", "allow microphone", "accessibility", "shortcuts do not work", "dark mode"],
      since: first, icon: .symbol("slider.horizontal.3"), destination: .settings,
      section: "General", inWindow: true),
    Feature(
      slug: "models", topic: .app, title: "Pick the model that edits",
      summary:
        "Open **Settings → Models**. Click **Download** next to a model, then **Select** when it is ready.",
      highlights: [
        "The two models for everyday dictation come with the app, so you can skip this.",
        "Gemma is for changing your words with the wand. You do not need to select it.",
        "Only the download uses the internet. Every model runs on this Mac.",
      ],
      intents: ["download model", "Gemma", "Qwen", "use less memory", "offline"],
      since: first, icon: .symbol("cpu"), destination: .settings, section: "Models", inWindow: true),
    Feature(
      slug: "setup", topic: .app, title: "Take the guided tour again",
      summary:
        "Open **Settings → General** and click **Show me how it works**. A spotlight leads you through speaking, snapping and circling, and you try each one.",
      highlights: [
        "Words you practice with are not pasted anywhere.",
        "**Esc** or **End tour** ends it. It also closes by itself.",
      ],
      intents: ["tutorial", "onboarding", "practice", "how does it work", "walkthrough"],
      since: "1.9.0", icon: .symbol("graduationcap"), destination: .settings, section: "General",
      inWindow: true),
    Feature(
      slug: "feedback", topic: .app, title: "Leave an idea or a problem",
      summary:
        "Rest the pointer on the widget and click the light bulb, **Feedback**. Type a note, or click **Speak** and talk. Press Return to save.",
      highlights: [
        "The light bulb is also in the menu bar panel, and **Give Feedback…** is in the list a right-click on the menu bar icon or the widget opens.",
        "It works while you record too. The box sits above the recording bar, without **Speak**, and what you type does nothing to the recording.",
        "If you close the box, your words are kept until OpenCapture quits.",
        "The **Feedback** page lists your local notes. If you use a separate feedback service, it can send notes to your tracker and show progress, issue links and new fixes here.",
      ],
      intents: ["report a bug", "light bulb", "suggest a feature", "notes"],
      since: "1.11.0", icon: .symbol("lightbulb"), destination: .feedback),
    Feature(
      slug: "storage", topic: .app, title: "See and delete what is stored",
      summary:
        "Open **Settings → Storage** to see how much space everything takes. Delete retained audio, dictations or logs with the buttons there.",
      highlights: [
        "OpenCapture saves your history, settings and feedback on this Mac.",
        "Diagnostic logs hold times, models and errors, never your words. Turn them off with **Keep local diagnostic logs**.",
      ],
      intents: ["disk space", "privacy", "delete everything", "logs", "where is my data"],
      since: first, icon: .symbol("internaldrive"), destination: .settings, section: "Storage",
      inWindow: true),
    Feature(
      slug: "update", topic: .app, title: "Update with one click",
      summary:
        "When a newer version is ready on this Mac, click **Update ready, restart** in the menu bar panel or at the top of the OpenCapture window. It closes and opens again as the new version.",
      highlights: [
        "The button waits until you are done. It is not there while you dictate, record, film, or have words that are not saved.",
        "Quitting OpenCapture switches to the new version too. It is there the next time you open it.",
        "Your settings, history, recordings and permissions stay as they are.",
        "OpenCapture never looks online. The new version is one that you, or someone who builds it for you, put on this Mac.",
      ],
      intents: ["new version", "restart", "update OpenCapture", "upgrade", "install"],
      since: "1.19.0", icon: .symbol("arrow.triangle.2.circlepath")),
    Feature(
      slug: "whats-new", topic: .app, title: "See what is new",
      summary:
        "After an update, **New since you were last here** opens once, the first time you bring OpenCapture to the front. It lists what changed since the version you saw last.",
      highlights: [
        "To read it again, right-click the menu bar icon and choose **What's New…**, or click **Show** next to **What's new** in **Settings → General**.",
        "It never opens while you record, while words are on their way, or during setup and the guided tour. It waits for the next time.",
        "The words come with the app. Nothing is downloaded.",
      ],
      intents: ["changelog", "release notes", "what changed", "new version"],
      since: "1.46.0", icon: .symbol("gift"), destination: .settings, section: "General",
      inWindow: true),
    Feature(
      slug: "usage", topic: .app, title: "See memory and processor use",
      summary:
        "Click the menu bar icon and look at **Usage** at the bottom. It shows what OpenCapture and its cleanup model use now.",
      highlights: ["The bars turn orange, then red, when use is high."],
      intents: ["RAM", "CPU", "slow Mac", "performance"],
      since: "1.6.8", icon: .symbol("gauge.with.dots.needle.33percent")),
    Feature(
      slug: "features", topic: .app, title: "Look up any feature",
      summary:
        "Open **Features** and search in your own words, or click the question mark next to a page title. Click a feature to read how it works. **Take me there** opens the right page.",
      intents: ["help", "manual", "what can it do", "documentation"],
      since: "1.13.0", icon: .symbol("square.grid.2x2"), destination: .features, inWindow: true),
    Feature(
      slug: "demos", topic: .app, title: "Record a demo of a feature",
      summary:
        "Open a feature on the **Features** page and click **Record a demo**. Your whole screen is filmed while you show it. Click **Finish** at the top of the screen, and the clip is there.",
      highlights: [
        "The widget is in the video, and everything in OpenCapture still works.",
        "**Copy** the clip, drag it into another app, or click **Show in Finder**.",
        "**Record again** replaces the clip. The old one goes to the Trash.",
        "Clips stay on this Mac until you share them. It needs **Screen Recording** permission.",
      ],
      intents: ["showcase", "demo video", "record the screen", "share how it works"],
      since: "1.13.0", icon: .symbol("record.circle"), destination: .features, inWindow: true),
  ]

  // MARK: Shortcuts in the text

  static let tokens = [
    "dictate", "lock", "highlight", "snap", "record", "recordFace", "preview", "send", "paste", "cancel",
  ]
  /// Bold marks stay. `**` is Markdown for both the page and the file.
  static func fill(_ text: String, _ keys: [String: String]) -> String {
    keys.reduce(text) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
  }
  static func keys(
    _ bindings: [Action: BindingKey], highlight: BindingKey?, snap: BindingKey?, record: BindingKey?,
    recordFace: BindingKey?, preview: BindingKey?, send: BindingKey?
  ) -> [String: String] {
    func name(_ action: Action, _ otherwise: String) -> String {
      bindings[action]?.label ?? otherwise
    }
    return [
      "dictate": name(.toggle, "the dictation keys"), "lock": name(.lock, "the lock keys"),
      "paste": name(.recall, "the Paste Back keys"), "cancel": name(.cancel, "Esc"),
      "highlight": highlight?.label ?? "the highlight key", "snap": snap?.label ?? "the Snap keys",
      "record": record?.label ?? "the record keys",
      "send": send?.label ?? "the Talk and send keys",
      "preview": preview?.label ?? "the preview keys",
      "recordFace": recordFace?.label ?? "the keys that record with your face",
    ]
  }
  static var standardKeys: [String: String] {
    keys(
      BindingKey.defaults, highlight: HighlightShortcut.standard,
      snap: SnapShortcut.standard, record: PressShortcut.record.standard,
      recordFace: PressShortcut.recordFace.standard,
      preview: PressShortcut.preview.standard, send: SendShortcut.standard)
  }

  // MARK: Search

  /// Little words that say nothing about what is wanted.
  private static let small: Set<String> = [
    "a", "an", "the", "how", "do", "does", "i", "to", "my", "can", "is", "it", "of", "in", "on",
    "for", "what", "where", "with", "and",
  ]
  /// Features that have every word somewhere in them, in the catalog's order.
  static func find(_ query: String, keys: [String: String] = standardKeys) -> [Feature] {
    let all = query.lowercased().split { $0.isWhitespace || "?,.!".contains($0) }.map(String.init)
    let telling = all.filter { !small.contains($0) }
    let words = telling.isEmpty ? all : telling
    return Self.all.filter { feature in
      let text = fill(
        ([feature.title, feature.summary] + feature.highlights + feature.intents)
          .joined(separator: "\n"), keys
      ).replacingOccurrences(of: "**", with: "")
      return words.allSatisfy { text.localizedStandardContains($0) }
    }
  }

  // MARK: FEATURES.md

  static func markdown() -> String {
    let keys = standardKeys
    var out = """
      # OpenCapture features

      Everything OpenCapture can do, and how. The same list is in the app under **Features**, with your own shortcuts in it. The keys below are the ones OpenCapture starts with.

      This file is made from `Sources/Studio/FeatureCatalog.swift`. Change the text there. [AGENTS.md](AGENTS.md#build-and-test) has the command that writes it again.

      ## Contents


      """
    for topic in FeatureTopic.allCases {
      out += "**\(topic.rawValue)**\n\n"
      for feature in all where feature.topic == topic {
        out += "- [\(feature.title)](#\(feature.slug))\n"
      }
      out += "\n"
    }
    for topic in FeatureTopic.allCases {
      out += "## \(topic.rawValue)\n\n"
      for feature in all where feature.topic == topic {
        out += "<a id=\"\(feature.slug)\"></a>\n### \(feature.title)\n\n"
        out += fill(feature.summary, keys) + "\n\n"
        for line in feature.highlights { out += "- \(fill(line, keys))\n" }
        if !feature.highlights.isEmpty { out += "\n" }
        out += "*\(feature.age)*\n\n"
      }
    }
    return out.trimmingCharacters(in: .newlines) + "\n"
  }
}

extension Feature {
  /// Whether it came after the first version in the changelog.
  var age: String {
    since == FeatureCatalog.first ? "Since \(since) or earlier" : "New in \(since)"
  }
}

// MARK: What explains each control

// No `default` in these, so a new control does not build until it names its feature.
extension WidgetTip {
  var feature: String {
    switch self {
    case .held: return "edit-prompt"
    case .speech: return "hands-free"
    case .snap: return "snap-record"
    case .feedback: return "feedback"
    case .settings: return "quick-settings"
    case .highlight: return "circle-things"
    }
  }
}
extension Page {
  var feature: String {
    switch self {
    case .desk: return "home"
    case .drive: return "drive"
    case .drafts: return "drafts"
    case .history: return "history"
    case .dictionary: return "dictionary"
    case .settings: return "settings"
    case .features: return "features"
    case .feedback: return "feedback"
    }
  }
}
extension CaptureMode {
  var feature: String {
    switch self {
    case .speech: return "dictate"
    case .magic: return "circle-things"
    case .snap: return "snap-record"
    }
  }
}
extension Action {
  var feature: String {
    switch self {
    case .toggle: return "dictate"
    case .lock: return "hands-free"
    case .pause: return "pause"
    case .cancel: return "save-this"
    case .recall: return "paste-back"
    }
  }
}
