# OpenCapture

<img src="Resources/Brand/logo.png" width="100" alt="OpenCapture logo">

**OpenCapture is the open source capture tool that helps you capture your ideas and thoughts as they come (and actions, coming soon).**

Start by transcribing the way you always do: hold the shortcut, talk, and the pill turns your words into text. If you want more, add your face, screenshots, or a recording of your screen and where you're pointing. Shortcuts turn each one on and off, so it all happens at the speed of your thoughts. You get the raw transcript, the screenshots and the video, each one on its own and transcribed, ready to paste into the app of your choice or send to your agent to get it done. For Apple Silicon Macs, and all of it on your Mac.

**Free and open source for anybody ([MIT](LICENSE)). [opencapture.io](https://opencapture.io)**

**Get it:** [download 1.25.1](https://github.com/theopenstudio/OpenCapture/releases/download/v1.25.1/OpenCapture-1.25.1-macOS-arm64.zip) (1.98 GB ZIP, not notarized by Apple, see [First dictation](#first-dictation)). Or tell your agent: *"Read [SETUP.md](SETUP.md) in github.com/theopenstudio/OpenCapture and set up OpenCapture for me."*

> **This page describes the newest code** (see the [changelog](CHANGELOG.md)). **The download is 1.25.1.** For it, read the [README](https://github.com/theopenstudio/OpenCapture/blob/v1.25.1/README.md) and [features](https://github.com/theopenstudio/OpenCapture/blob/v1.25.1/FEATURES.md) of 1.25.1 (but download it here: the link in that README is for an older version). A version number such as *(1.33)* below means you need that version or newer: build it [from source](SETUP.md#9-build-from-source). [Add-ons](#add-ons) need 1.36.

OpenCapture was called OpenSpeech until 1.20.0. Your settings, history, captures and permissions stay, see [Updates](#updates).

**Hold ⌥⌘, speak, and release to paste at your cursor.** OpenCapture is an open-source alternative to Wispr Flow for Apple Silicon Macs. It recognizes speech and edits the transcript on your Mac. Both dictation models come in the app, so everyday dictation works offline from the first launch. A third, optional model [transforms a take](#transform-a-take) on request.

[**Download 1.25.1 for Mac · 1.98 GB ZIP**](https://github.com/theopenstudio/OpenCapture/releases/download/v1.25.1/OpenCapture-1.25.1-macOS-arm64.zip) · [Setup](#first-dictation) · [Spoken commands](#spoken-commands) · [Model choices](#models-and-writing) · [Troubleshooting](#troubleshooting)

OpenCapture is one recorder, for what you say and for what is on your screen. While it records, hold ⇧ to highlight *(1.32.3)*. Everything stays on your Mac.

| | Default | What you get |
|---|---|---|
| Speech | Hold ⌥⌘ | Your words, pasted |
| Screen | Hold *(1.28)* or tap ⌥⌘2 | A video of the display your pointer is on. [Drag for just an area, or click a window](#just-an-area-or-a-window) *(1.38)* |
| [Both](#add-the-screen-while-you-talk) | ⌥⌘2 while you speak *(1.33)* | The screen comes and goes while your voice goes on |
| [Highlight](#highlight-show-an-ai-what-you-mean) | Hold ⇧ while you record *(1.32.3; in 1.25.1, hold ⌃⌥)* | What you circle, as pictures next to your words, or as a line in your video |

[FEATURES.md](FEATURES.md) lists everything OpenCapture can do. The **Features** page in the app has the same list with your own shortcuts, and can record a demo of any of them.

<img src="Verification/Widget/hover.png" width="260" alt="The widget with icons for Speech, Screen and Settings, and the highlight circle beside it"> <img src="Verification/Widget/waveform.png" width="439" alt="A live waveform, the recording time, buttons to add the screen, add a prompt, pause, cancel or finish, and the highlight circle">

## Will it run on my Mac?

Open **Apple menu → About This Mac**. Check the chip, memory and macOS version.

| Check | What to look for |
|---|---|
| Chip | Apple M1 or later, including Pro, Max and Ultra. Apple Silicon versions of MacBook Air, MacBook Pro, Mac mini, iMac, Mac Studio and Mac Pro are eligible. The download is arm64 only. Intel Macs, iPhone, iPad, Windows and Linux are unsupported. |
| Operating system | macOS 15 Sequoia or later |
| Unified memory (RAM) | The default setup used up to 2.7 GB when measured. **10 GB or more suggested.** That is an estimate: we have not tested a Mac with 8 GB or 16 GB. With **8 GB**, start with Verbatim or Qwen3.5 0.8B. See [measurements](#optional-cleanup-models) below. |
| Free disk space | Allow **5 GB** to download and unzip. The ZIP is 1.98 GB and the extracted app is about 2.10 GB. You can remove the ZIP after installation. Extra models and retained audio need additional space. |
| Audio input | A working microphone. On a desktop Mac, check that a USB mic, headset or display microphone is selected under **System Settings → Sound → Input**, or [choose one in OpenCapture](#microphone-and-camera). |

The tested machine was an M3 Ultra Mac Studio with 96 GB of unified memory. The RAM guidance is an estimate. We haven’t established a minimum by testing 8 GB or 16 GB Macs.

## First dictation

1. **Install the app.** Download the ZIP above. If you’re on the releases page, choose **OpenCapture-1.25.1-macOS-arm64.zip** under Assets. The two “Source code” archives are for developers. Double-click the ZIP, drag the app to **Applications**, then open that copy.
2. **Handle the first launch.** The app is signed with our own certificate and is not notarized by Apple. If macOS says it can’t verify the developer, first confirm that you downloaded the official release and trust it. After attempting to open the app, go to **System Settings → Privacy & Security → Open Anyway** and confirm. This applies to the unverified-developer prompt only. [Apple’s guide](https://support.apple.com/en-us/102445)
3. **Follow the short setup.** It asks for the two permissions below, then starts [the guided tour](#the-guided-tour) *(1.32)*.
4. **Allow the microphone.** Click **Allow** when asked. In OpenCapture, open **Settings → General** to check the permission rows. If you missed a prompt, click **Allow** beside the relevant row.
5. **Enable Accessibility** for OpenCapture under **System Settings → Privacy & Security**. On macOS 27, the pane may be called **Device Control and Data Access**. This lets OpenCapture listen for shortcuts, identify the selected text and insert the result. If **Keyboard** still shows **Allow**, click it and allow **Input Monitoring** if prompted. Reopen OpenCapture if macOS asks. [Apple’s permission guide](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac)
6. **Wait until Home says “Ready to dictate.”** Parakeet and Utter load automatically. You can skip the Models tab. The packaged app needs no account, API key, Terminal commands, Xcode, Python or separate model server.
7. **Try it in TextEdit.** Create a blank document and click inside it. Hold **Option + Command** together until the waveform appears. Say **“Hello comma John period”** and release either key. Keep the cursor in place while OpenCapture finishes. You should see **Hello, John.** in the document and a brief **Pasted** confirmation above the Dock.

To try **Paste Back**, click a different text field and press **Control + Command + V**. A waiting prompt comes first. Otherwise, you get your last capture, including its screenshots and videos. A saved correction in History takes precedence.

Click the menu bar icon to see recordings by date and time, newest first. Select a recording to read all its words, including speech with no pictures. Pictures and videos appear beside the words they go with. **Copy last prompt** copies the newest dictation or prompt. **Copy entire prompt with photos** copies the selected words, numbered references and local file links. For actual attachments, focus the destination first, then choose **Paste** in the tray. It follows your [picture settings](#highlight-show-an-ai-what-you-mean) and what the app accepts. Hover over an item or use keyboard navigation to copy individual passages or files. Click **Words**, **Pictures**, **Videos**, **Prompts** or **Pinned** to see only those, and **Clear filter** to see everything again. **Open the Drive…** shows [all of it](#drive-everything-you-captured), large and with a search. Right-click the icon for a plain menu.

### The guided tour

*From 1.32.*

A tour of about a minute and a half that you take by doing. It dims the screen, puts a spotlight on the one thing that matters, and shows your own shortcuts as keys that light up while you hold them. Everything happens in a small practice window with a text box and a picture of a cup. The real widget and the real snap picker work as usual.

1. **Talk.** Hold the dictation shortcut, speak and let go. The words land in the practice box.
2. **Or use the bar.** Click **Speech** on the widget, speak, then click the checkmark.
3. **Take a picture.** Press the snap shortcut and drag over the cup.
4. **Show what you mean.** Hold your keys and talk, hold the highlight key as well, and circle the cup.
5. **Paste it again.** Press the paste back shortcut.

Each step goes on by itself once it worked, and the last card closes by itself. **Show me** draws the step without pressing keys or recording. **Skip** leaves a step out, and **End tour** or **Esc** ends the tour. While a take is running, Esc cancels the take as usual. A step whose shortcut is empty is left out, and a step that needs a permission offers **Allow**.

Nothing you practice is pasted into another app. Practice dictations are kept in History like any other. If you end the tour while recording, the take follows the usual rules and goes to Drafts. The dim layer and the cards are not in your snaps or videos, and an update waits until the tour is over. A video you start during the tour is finished when the step is done, when you skip it and when the tour ends. It is saved with your other captures. After 3 minutes with nothing happening, the tour ends.

New users get it right after the permissions. If you already use OpenCapture, it asks once, and **Not now** is remembered. Start it any time with **Settings → General → Show me how it works**.

## Highlight: show an AI what you mean

Highlighting is a switch inside a recording. In a dictation it makes a prompt for an AI agent from what you say and what you point at. In a [video of the screen](#screen-snap) the line you draw is in the video.

1. **Record.** Hold ⌥⌘ and talk, or go hands-free.
2. **Hold ⇧ as well, and circle things with the pointer.** No clicking. A green line follows the pointer. Come back near the start and the circle closes by itself and gets a number: *“make **this** bigger and move **this** to the left”*. Let go of ⇧ and the line is gone. Circles, ovals and boxes count, however sloppy; a zigzag, an arrow or a wedge does not. Circle the same thing again and it stays one picture, with its number at both places in your words. If the screen there has changed, or you circle something small inside a large circle, that is a new picture.
3. **Finish.** Your words and pictures are pasted where your cursor is, so click the agent’s text box first. To get the prompt back afterwards, click **Bring back**, or use the menu bar or the Drive.

**Or click the circle** beside the widget. At rest, one click starts a hands-free recording with highlighting on. During a recording it switches highlighting on or off. Green means it is on, and until your first circle a small line over the pill says **Draw a circle around something**. It is off again when the recording ends, and the line is there only while you record. With an [add-on that takes jobs](#add-ons), a click at rest turns taking jobs on or off instead, and the key still highlights.

**Circle nothing, and it is an ordinary dictation,** also when highlighting was on. You can decide halfway: what you said before the first circle is in the prompt too.

**The key.** ⇧ counts when you press it during a recording, or together with the keys you hold to talk, or just before them. It types nothing of its own, and typing with it draws nothing: a capital letter, ⇧ with an arrow and ⇧⌘2 go to what they are meant for, and the line waits until you let go of ⇧. A ⇧click or a scroll goes to the app in front too, and you can go on circling. Dragging draws nothing. While a capital is typed it can flash for a moment. Choose another of ⌃, ⌥, ⇧, ⌘ or fn next to **Highlight** in **Settings → Shortcuts**. A key you chose before 1.32.3 stays. Keys you already hold to record are refused. If ⇧ is part of your recording keys, the first free of ⌃, ⌥, ⌘ and fn is used. While you record and move the pointer, a small **Hold ⇧ to highlight** tip beside it names the key. It is never in a picture or video. Turn it off with **Show the key under the pointer** in **Settings → Highlight**.

**The mark at the pointer.** While something records, a small round sound wave sits beside the pointer. It moves with your voice and lies flat in silence, so you see that you are heard. While a video records there is a red dot before it, and a video without sound shows the dot alone. It is dim and still while paused, never in a picture or video, and clicks go through it. Turn it off with **Show the sound wave under the pointer** in **Settings → Highlight**.

**In a video.** The line is in videos of a display or an area. A video of one window is made from that window alone, so the line cannot be in it, and OpenCapture says so. A video you make [while you talk](#capture-while-you-talk) does not have the line: there, circles become pictures.

<a id="two-taps"></a>**Two taps for a picture** *(1.37)*. During any recording, held, hands-free or a video, tap ⇧ twice quickly to take a picture of the display under the pointer. In a dictation the picture joins your words; in a video it is saved and the video goes on. The picture button in the recording pill does the same. Press a picture or video key while your last words are still being written and it runs as soon as they are done, unless you cancel, start something else or ten seconds pass. A tap is down for less than a quarter of a second and the second follows within 0.4 seconds, with nothing typed, clicked or scrolled in between, so a capital letter or ⇧click never takes a picture. It follows the highlight key you chose, swallows nothing, and does nothing outside a recording or while a password field hides the keyboard. Where an app has its own double-⇧ shortcut, both happen.

A prompt with pictures is called a Magic Capture where it is kept. Before there was a switch, it had a shortcut of its own. That one still works: hold ⌃⌥, or ⌥⌘ if you dictate with ⌃⌥, and highlighting is on from beginning to end. Change it or turn it off under **Speech with highlighting** in **Settings → Shortcuts**.

Sometimes the prompt opens above the Dock and waits instead: when there is no text box, when no words were heard, when circles could not be pictured, or when **Paste when I let go** is off under **Settings → Highlight**. The wand in the recording pill also finishes and opens it, so you can add to it. Edit the words or remove a picture. OpenCapture remembers which word each picture belongs to and adds that when you paste. Then click a text box and press **⌃⌘V**. Every recording starts a new prompt at picture 1. If you had not pasted the one before, **Previous** shows it again. A waiting prompt folds away when you switch apps or start another recording.

How the pictures arrive depends on the app:

| App | What it receives | Tried by hand |
|---|---|---|
| Claude, ChatGPT and Codex desktop apps | Your words with `[image 1]` markers, then each picture. Only the pictures if you said nothing. | Claude and ChatGPT, before 1.32.4, when the picture went as a file only. Not since. |
| T3 Code | Automatic paste, Paste Back and pasting a saved prompt send the words first, then all screenshots and videos together as files in capture order. **Paste all** sends the files together too. A single picture still includes image data. | Not yet. |
| Slack | The same as Claude. | Not yet. |
| Terminals, for Claude Code and Codex CLI | Words and picture paths in order. The agent attaches each picture inside the sentence. | Yes. |
| Code editors, such as VS Code, Cursor, Zed, Xcode and the JetBrains apps | Your words, then a link to each file. No picture, because one pasted there can be written into your project. | Not yet. |
| Web browsers and every other app | Your words, then a link to each file, then each picture. A video is only linked. | Not yet. |

A picture goes as image data, like a screenshot on the clipboard. Outside the T3 Code batch, in the desktop apps above it goes with its file too, so it keeps its name. Elsewhere it does not, because a plain text box types a file's path. A box that takes text only ignores the image data, so you keep the words and links. A website or an app that takes pictures attaches them, and the links are then left in your words. An agent running on this Mac can open a link. A website cannot.

The rows that say **Yes** and **Claude and ChatGPT** were checked by hand on 27 December 2026, with Claude Code 2.1.358 and Codex CLI 0.180.0. The rest rests on how each app reads the clipboard: the source of T3 Code, Chromium and WebKit, and a test with a Mac text box. Rather have links everywhere? Choose **Links** next to **Pictures arrive as** under **Settings → Highlight**. Terminals keep getting paths. **Copy** puts the words and links on the clipboard for any other case.

Pictures need **Screen Recording** permission. Without it, OpenCapture still keeps your words. If no words were heard, the prompt says so and names the microphone that was used. OpenCapture takes a picture of the screen only when you close a circle in a dictation or take a [snap](#screen-snap). Pictures are saved in `~/.openspeech/shelf`, readable only by you. Since 1.13.0 every Magic Capture is kept in the [Drive](#drive-everything-you-captured) with its words and pictures, so a link you gave an agent goes on working for as long as it is kept. Old ones that are not pinned go to the Trash, see [How long captures stay](#how-long-captures-stay). **Clear** throws away a prompt you have not copied or pasted. Turn off **Keep Magic Captures in the Drive** under **Settings → Highlight** to have pictures deleted after 24 hours instead, as before. OpenCapture uploads nothing. The app you paste into may.

If a window or the clipboard changes while pasting, OpenCapture stops and keeps the prompt. **Undo Last Paste** takes back dictated words only. After a prompt with pictures, use the app's own undo.

### Capture while you talk

*In 1.25.1 a session starts with hands-free Magic Capture (hold ⌃⌥, tap Space). The small stack is from 1.37.*

<img src="Verification/Widget/session.png" width="620" alt="The working space opened from the stack beside the recording pill: seven captures in order, three of them chosen, and one shown large">

Go hands-free with highlighting on and the recording becomes a session: one click on the circle beside the widget does both. In a hands-free dictation with highlighting off, it becomes one with your first circle or picture, and ⌃⇧A, W and S work from the start. It listens until you finish, while you circle things, take pictures and record videos.

| Keys | Picture of | With ⌘ added |
|---|---|---|
| ⌃⇧A | An area you drag | A video of it |
| ⌃⇧W | The window under the pointer | A video of it |
| ⌃⇧S | The display the pointer is on | A video of it |

Press the video keys again, or click the lit **Screen** button in the pill, to finish a video and go on talking. You can take pictures while one runs. ⇧⌘2 takes [a picture](#screen-snap) for the session too, and while a video runs it takes a picture of the display under the pointer. ⌥⌘2 records that display into the session, and ⌥⇧⌘2 does it with your face. OpenCapture has these keys only while a session runs, and a shortcut you chose for something else keeps its meaning. A letter means the key in its place on a US keyboard.

While you record, what you captured is a **small stack** beside the pill: the last picture and a count, no taller than the pill, so it covers nothing you type in. Click it and the **working space** opens above the pill, in place of the live preview. Click the stack again, or anywhere outside the widget, to close it; what you chose stays chosen. Dragging out of it works as ever. Every recording starts with it closed. It is as wide as what is in it needs, up to seven captures, and then it scrolls. The working space shows everything in the order you made it, with the time. Rest the pointer on one to see it large; a video plays without sound. Click to choose several. **Paste** puts them in the text box you are in, **Copy** puts them on the clipboard, and you can drag them into any app. Recording goes on. **Delete all**, or **Delete 2** with two chosen, takes them out of the prompt and moves their files to the Trash, and **Undo** over the pill brings them all back for a few seconds. One that is still being saved is left, and the voice and the words are never touched. The trash button on the large view takes out one.

Finish with the checkmark or by tapping ⌥⌘, and the words, pictures and videos become one prompt. Pictures and videos are ordinary [snaps](#screen-snap), saved in the Drive the moment they are made, so nothing depends on how the session ends. Your voice is recorded by OpenCapture for the prompt, and by macOS in a video if **Record my voice in videos** is on. Normal paste includes the finished video for destinations that accept file attachments; **Paste Back** repeats the full capture.

## Add the screen while you talk

*From 1.33.*

<img src="Verification/Widget/eyes.png" width="439" alt="The recording pill with the screen on: the icons for speech and screen at the left, a red waveform, the time of the whole recording, and the Screen button lit">

One recording can have your screen in it for as long as you want, and only then. While you speak, click the closed eyes among the buttons in the recording pill, or press **⌥⌘2**. They open, and the display your pointer is on is recorded too. For a moment you can still [drag an area or click a window](#just-an-area-or-a-window), as with any video. Click the open eyes and the screen stops. Your voice goes on without a gap, and the pill says so. Do it as often as you like. **⌥⌘2** while the screen is on finishes the whole recording, voice and screen, as the checkmark does.

- **What is on.** The left of the pill shows what is being recorded now: your voice, or your voice and the screen. The line is red while the screen is on. The time is that of the whole recording.
- **It works both ways.** A recording that began with **Screen** has the same button. Click it and the recording goes on as speech, with everything you said from the start. **⌥⌘2** finishes a recording whose screen is on, however it began, and adds the screen to one that is only your voice. The button is there when **Record my voice in videos** is on.
- **What you get.** One **Finish** ends it all, and you get one prompt: every word in order, with a mark where each video began, and the videos after it or as links, [as the app takes them](#highlight-show-an-ai-what-you-mean). Each video is also a [snap](#screen-snap) in the Drive. If you never add the screen it is an ordinary dictation. If it is on from beginning to end it is an ordinary video. **Talk and send** does not press Return for a recording with a video in it.
- **The keys that end it** are on a small line under the pill while you record: your own shortcuts, or **Let go to finish** while you hold them.
- **Holding works too.** Hold ⌥⌘2 while you speak and the screen is recorded until you let go. ⌥⇧⌘2 adds your face. In the first second of holding the dictation keys, both start a video of their own instead.
- **Pause** rests the screen as well, and it comes back when you resume. A part shorter than a second counts as a slip and is left out.
- **If something goes wrong,** such as a missing permission, a display that is unplugged or a video that cannot be saved, OpenCapture says so and your voice goes on. The other videos are kept.

## Screen Snap

*Newer than 1.25.1: holding ⌥⌘2 (1.28), the preview and following your pointer to another display (1.29), words and pointer from videos (1.29), the glow, and dragging or clicking while it records (1.38). On the shelf under the camera, dropping by itself (1.37) and the count, Archive and Clear (1.39).*

<img src="Verification/Widget/snap.png" width="374" alt="A finished snap with buttons for Add a prompt, Path, Pin, Toss and Copy">

1. **Press ⇧⌘2** for a picture. The screen darkens slightly. If another shortcut already uses those keys, choose others under **Settings → Shortcuts**.
2. **Pick.** Drag an area, click a window, or press Return for the whole screen. A bar offers **Picture** (P), **Video** (V) and **Video + face** (C or F), and always opens on **Picture**. Esc gives up.
3. **Picture** is taken when you let go. **Video** records until you press ⌥⌘2 or click the checkmark, with your voice if **Record my voice in videos** is on. **Video + face** adds [your face](#your-face-in-a-video). The × asks whether to [save it](#cancelled-and-lost-recordings). Esc is left to the app you are filming.
4. **Use it.** The snap is copied, and a small card appears above the Dock with **Copy**. Rest the pointer on it to open it: the picture, **Add a prompt**, and icons for **Path**, **Pin** and **Toss**. Rest on the picture to see it large, or drag it into any app. **Add a prompt** takes your words and pastes them with the snap.

**Record at once.** Press **⌥⌘2**, or click **Screen** in the widget, the menu bar or on Home, and the whole display under the pointer is recorded at once. Hold the keys and it ends when you let go. Tap them and it goes on until you press them again. While you hold, press **Space** to lock it, so you can let go and use your hands. That Space does not reach the app you are in. **Esc** while you hold cancels it, and asks first after three seconds. **⌥⇧⌘2** does the same with your face, which joins as soon as the camera is ready. Your screen and voice do not wait for it. **⌥⌘2** and Video in the picker follow **Show my face in videos** in **Settings → Screen Snap**. **⌥⇧⌘2** always adds your face for that video and leaves the saved choice alone. Either shortcut finishes a video that runs, however it was started. If macOS has not asked about the camera yet, it asks before the video starts. Without the camera, the screen is still recorded.

<a id="just-an-area-or-a-window"></a>**Just an area, or a window.** For about 3 seconds after a video starts, a light layer over the display says **Recording this screen. Drag for an area, click a window.** The recording is already running, and there is nothing you have to do.

| You | The video |
|---|---|
| Do nothing, press Esc or any other key, or click the empty desktop | Goes on with the whole screen |
| Drag an area | Becomes just that area |
| Click a window | Becomes just that window |

It works while you hold ⌥⌘2 too. Every key still goes to the app you are in, and Esc only takes the layer away. Only the one press that chooses stays with OpenCapture. The layer is not in the video, and it goes away when the recording pauses or ends. You get one file in the shape of what you chose, without bars. The moment before you chose does not show the rest of your screen: it shows the first picture of what you chose. Your voice is in it from the start. If the choice cannot be recorded, OpenCapture says so and the whole screen goes on. Drag an area of at least 8 points a side. With only the keyboard, ⇧⌘2 has the whole screen on Return.

**Change the area while recording (1.52).** Click the **×** on the top edge of the selected area or window. Drag a new rectangle or click another window. The screen portion goes dark while you choose, and your voice and camera keep going. Press **Esc** to return to the previous selection. The earlier footage stays in the same video. The new selection fits the original frame, with bars if the shape differs.

**A glow around what is recorded.** While the screen is recorded, a soft red glow runs along the edges of the display, or around the area or the window, and moves along with the window. It is dim while the recording is paused and gone as soon as the screen stops, also when you close the eyes and keep talking. It is never in a video or a picture, and clicks go through it. Turn it off with **Glow around what is recorded** in **Settings → Screen Snap**.

**It follows you to another display.** A recording you start with ⌥⌘2 or ⌥⇧⌘2 shows the display your pointer is on. Move to another one and rest there for about half a second, and the same video goes on with that display. Brushing past the edge changes nothing. The file keeps the size it started with, so a display with another shape gets bars at its sides. An area or window stays selected until you change it with **×**.

**See what is being recorded.** While a video records, the top of a small live picture looks out over the recording pill. Rest the pointer on it or on the pill, or click it, and it grows; leave, and it goes back. Click the grown picture, or press **⌃⌥⌘2**, to pin it open, and do the same to let it go back. While only its top shows it is redrawn about once a second. It is not in the video.

**A picture while you record.** [Tap ⇧ twice](#two-taps), press ⇧⌘2, or click the picture button in the recording pill. A picture of the display under the pointer is saved and the video goes on. **Picture saved** shows over the pill. Take as many as you like.

The picker, the layer, the glow, the widget, the stack, the tip and the camera shelf are never in the picture. The OpenCapture window is, when it is open where you snap. Screen Snap needs **Screen Recording** permission.

- <a id="your-face-in-a-video"></a>**Your face in a video.** Off by default. Press ⌥⇧⌘2 for one video, choose **Video + face** in the picker (or press C or F), or use **Show my face in videos** in **Settings → Screen Snap**. You appear, mirrored, in a round bubble you can drag while recording. The video draws you itself from your camera, so it works for areas, windows and the whole screen, and the bubble on screen is left out of it. While any video records, also the screen added to a voice recording, the pill has a button with a person in a frame, right after the time: click it and your live face appears in the bottom right corner of the recorded screen, or where you last dragged it; click again and it is gone and the camera is off. The video goes on as it is. The choice holds until the recording ends, and leaves the setting alone. The arrow beside it lists the connected cameras and switches the running video. It takes the one you chose, else the Mac's, else the first connected one, and moves to another if the one in use is unplugged. The camera runs only while your face is set up or in a video. Without a camera, or with it refused, busy or unplugged, the screen is still recorded and OpenCapture says so. It needs **Camera** permission, asked when you first turn it on (from the pill, the video goes on meanwhile), and nothing leaves your Mac.
- <a id="what-you-said-in-a-video"></a>**What you pointed at and said.** Just after a video is saved, your words in it are written down on your Mac, by the same speech model as your dictations. They appear on the card above the Dock, with a button to copy them, and under the large video in the Drive. **With times and pointer** there copies each line with its time, the display your pointer was on and where, and how often you clicked. That is made for an agent that cannot watch a video. It never keeps which keys you pressed. Turn it all off with **Keep what you pointed at and said** in **Settings → Screen Snap**. Videos made in a [session](#capture-while-you-talk) have their words in the prompt instead.
- **Where snaps go.** Ordinary PNG and MP4 files, named without spaces, in `~/Recordings/Snaps` unless you choose another folder. The folders are the record, so changes you make in Finder show up. Old snaps that are not pinned go to the Trash, see [How long captures stay](#how-long-captures-stay). **Toss** moves a file to the Trash and can be undone.
- **Your own folders.** Under **Settings → Screen Snap**, **Change…** picks a folder for pictures, and another for videos if you want them apart. **Reset** goes back. Changing folders moves, copies and deletes no file, and snaps in folders you chose before stay listed. A chosen folder may hold other things: only files OpenCapture saved there are listed, counted or tossed. It knows them by a mark on the file (the `app.openspeech.snap` extended attribute), so a renamed file stays listed, while one moved by a tool or service that drops the mark does not. In `~/Recordings/Snaps` every PNG and MP4 is listed, as before.
- **When a folder is not there.** If a chosen folder is missing or cannot be written, such as an unplugged drive, the snap is saved in `~/Recordings/Snaps` and the card says so. A video is always recorded there first and moved when it is complete.
- **Under the camera.** Rest the pointer on the camera housing to drop down pinned and recent snaps. A display without one gets a small dark pill at the top center with the number of captures on the shelf, shown only while there are some. Under a camera housing the number peeks out just below it. When a recording saved two or more captures, the same space stays above the resting bar for about 8 seconds, with how many were saved, **Delete all** (or **Delete 2** with two chosen) and **Keep**, and the shelf does not drop. Doing nothing keeps everything. It waits while the pointer is on it, closes with **Keep** or **Escape** and when the next recording starts, and never takes the keyboard. Deleted captures go to the Trash, and **Undo** brings them back for a few seconds. Circled pictures stay with their prompt in the Capture Shelf. When a recording that captured something else ends, the shelf drops down by itself on the display with the pointer, says how many were saved, and closes after about 4 seconds unless the pointer is on it. **Last recording** and **All** switch between that recording and everything. It never takes the keyboard, so pasting goes on, and it stays away if you have already started the next recording. Turn this off with **Drop the shelf after a recording** in **Settings → Screen Snap**. You can also open the shelf while you record.
  - **Capture Shelf.** Open the shelf to see one thumbnail per capture, newest first, with a smaller row for pins. Each shows its age and clock time. Hover or click to read the transcript and browse attachments below. Drag the top thumbnail for the transcript and files together, or drag a single attachment from below. Apps that accept files can import the transcript as **Transcript.txt**. OpenCapture offers a temporary copy for ten minutes. **Remove Attachment** takes one item off the shelf. **Clear Capture** clears the selected recording or standalone snap and **Clear Shelf** clears across recordings. Clearing leaves pinned snaps and the attachments of pinned prompts in place. These actions leave your files and saved prompts intact. **Undo** at the top puts the items back. **Toss** moves a file to the Trash.
  - **Videos** play from the start, with sound, when the pointer rests on them. Mute (remembered) and **Open large** show on the video. It is silent while anything is recorded and stops when a recording begins. With Reduce Motion it does not start by itself: click **Play**.
- **Menu bar.** Click the icon for everything you captured, newest first. **Speech** and **Screen** start from there too, and **Take a Picture…** opens the picker. Select a snap to see it, then copy it or drag it out. **Pinned** shows only the snaps you pinned.
- **Settings.** Under **Settings → Screen Snap**, turn Screen Snap off, change its four shortcuts (snap, record, record with face and the preview), choose whether a snap is pasted by itself (**Off**, **Snap** or **Path**; terminals always get the path), record your voice or not, show your face or not, show the glow or not, keep what you pointed at and said or not, hide the shelf under the camera or stop it dropping down after a recording, choose where pictures and videos are saved, and open the folder.

Not there yet: pausing a video that began with **Screen**, recording sound from other apps, and recording several displays at the same time.

## The window

> New look in 1.18.0.

<img src="Verification/Window/home.png" width="720" alt="The OpenCapture window with Home open: what needs you, what is happening now, what was just captured, and the day by the hour">

- **Home** shows what needs you, what is happening now, what you just captured, and today by the hour. **Speech** and **Screen** start from there too. What needs you can be a missing permission, a [draft](#cancelled-and-lost-recordings) to rescue, a prompt waiting to be pasted, or a word you keep correcting that belongs in the dictionary.
- **Search.** Press **⌘K** or click the bar at the top. It finds captures, settings, features and pages. Return opens the first one.
- **Pages.** The icons on the left are Home, Drive, History, Drafts (when there are any), Dictionary and Features, with Feedback and Settings at the bottom. Rest the pointer on one for its name.
- **Settings** has a part for each thing: General, Shortcuts, Words, Highlight, Screen Snap, Models, Profiles and Storage. **Search settings** finds a single one.
- **Dark or light.** The window is dark. Choose **Light** or **Match Mac** next to **Appearance** in **Settings → General**. The widget above the Dock is always dark.

## Drive: everything you captured

> New in 1.13.0, names in 1.17.0.

Open **Drive** in the OpenCapture window for everything you said, circled, snapped and filmed, newest first. It is a library on your Mac, not a cloud service.

- **Names.** Every capture has a short name, on its card, on the large view and in the menu bar list. Words and Magic Captures are named from what was said. Pictures and videos are named from the largest text in them, or one early frame, read on your Mac by macOS. One with no text is called **Picture** or **Video** with the time. To choose your own, right-click a card and choose **Rename…**. Your name always wins, and leaving it empty brings the automatic one back. Files are never renamed or moved.
- **Find.** Search by name, by what was said, the app, the kind or the day, or show only **Words**, **Magic Captures**, **Pictures**, **Videos** or **Pinned**. Text inside pictures is read only to name them, so search finds a picture by its name, not by the rest of its text. A video is also found by [what you said in it](#what-you-said-in-a-video).
- **Look.** Click anything to see it large. Videos play, and so does the sound of your words if you keep it. The arrow keys go to the next one and Esc goes back.
- **Use.** Copy it, drag it into another app or show it in Finder. **Bring back** holds a Magic Capture above the Dock again, to edit or paste.
- **Pin.** Pin a picture, a video or a Magic Capture on its card, with a right-click or on its large view, to keep it for good.
- **Delete.** Snaps go to the Trash. Words and Magic Captures you delete yourself are deleted for good, after a question, and from History too.

Names are read from pictures one at a time, at low priority, once for each file, and never while you are recording. The name read from a picture or video, and the one you give it, are notes on the file itself. They go wherever the file goes, also when you send a copy to someone, and are gone when the file is. Names you give to words and Magic Captures are in `Names.json`, next to the history.

Where the pointer was, your clicks and your words are notes on the video file too. They go with it to Drafts, the Trash and other folders, and are gone when it is. A copy you make in Finder has them. They are marked as private, which tells macOS to leave them out when a file is shared. The words wait for a quiet moment: nothing is written down while you record or dictate, and what was missed is done after the next start.

| What | Where it is | How long |
|---|---|---|
| Words, and their sound if you keep it | `~/Library/Application Support/Stilltype` | Until you delete them |
| Magic Captures | `~/.openspeech/shelf` | Pinned: until you delete them. Others: [at most 7 days, the newest 50](#how-long-captures-stay). 24 hours if you turn keeping off. |
| Pictures and videos | `~/Recordings/Snaps`, or the folders you choose | Pinned: until you delete them. Others: [at most 7 days, the newest 50](#how-long-captures-stay) |
| [Drafts](#cancelled-and-lost-recordings) | `~/Library/Application Support/Stilltype` | 7 days |
| Demos from the Features page | `~/Library/Application Support/Stilltype` | Until you delete them |

The top of the page shows how much space it all takes, and **Show in Finder** shows it for each kind. **Settings → Storage** shows the rest.

### How long captures stay

> New in 1.25.0. **Captures from before this update leave 7 days after it, unless you pin them.**

Pictures, videos and Magic Captures that are not pinned stay for at most 7 days, the newest 50 of them, counted together. Older ones go to your Mac's Trash. Pinned ones always stay. Words and dictations are not part of this.

- **Change it** under **Settings → Storage → Clearing**. **Keep the newest** takes 25, 50, 100, 250 or No limit. **For at most** takes 1, 3, 7, 30 or 90 days or No limit. When a stricter choice would move captures right away, OpenCapture asks first.
- **See it.** The Drive says how many it holds, each card says how long it has left, and it says when the oldest goes today or tomorrow. A note on Home says it once after the update.
- **Put back stays.** Put one back from the Trash and it is never cleared again.
- **Only its own.** A snap is cleared only if it still has the name OpenCapture gave it (`snap-` with the date and time). A file you renamed, or anything else in your folders, stays and is not counted.
- **In use stays.** A snap stays while a Magic Capture that is kept, a waiting prompt, a draft or a running recording uses it.
- **When.** A minute after OpenCapture opens, after a new capture, every hour and after you change a limit. Never while you record or paste. If the Trash will not take a file, as on some drives, it stays.
- Captures from before the update count as made on the day of the update, and the limit of 50 does not touch them before their 7 days are over. With no day limit, they still get 7 days.

## Shortcuts and widget

*This table is for the newest code. [The keys of 1.25.1](SETUP.md#7-shortcuts-in-1251) differ.*

| Action | Default | Availability |
|---|---|---|
| Hold to speak | ⌥ ⌘ | Press together to record, release to insert. Also [while the last words are still on their way](#one-after-another). |
| Lock hands-free | ⌥ ⌘ Space | From idle, while the last words are on their way, or during a hold |
| [Talk and send](#talk-and-send) | ⌃ ⌥ ⌘ D | Hold and let go, or tap and tap again, to paste and press Return |
| Finish locked recording | ⌥ ⌘ tap | Recording or paused |
| Pause or resume | Widget controls | Hands-free recording or paused |
| Cancel | Esc | Recording, paused, transcribing, cleaning, or changing the words on the card |
| Highlight | Hold ⇧ | Only [while you record](#highlight-show-an-ai-what-you-mean), speech or screen |
| Picture while you record | Tap ⇧ twice | Follows the highlight key. [Only while you record](#two-taps) |
| Take a picture | ⇧ ⌘ 2 | Press to [take a picture](#screen-snap) of an area, a window or the screen. While a video records it takes a picture. Ignored during a dictation. |
| Record the screen | ⌥ ⌘ 2 | Hold to record the display, and let go to finish. Or tap to start, and press again to finish. [Drag for an area, or click a window](#just-an-area-or-a-window). While you speak it [adds the screen](#add-the-screen-while-you-talk), and stops it again. |
| Record with your face | ⌥ ⇧ ⌘ 2 | The same, with your face |
| Pin the preview open or let it go back | ⌃ ⌥ ⌘ 2 | Only while a video records. Other apps keep these keys the rest of the time. |
| Lock a held recording | Space | While you hold either of the two record shortcuts |
| Capture in a session | ⌃ ⇧ A, W or S, with ⌘ for video | Only during a [session](#capture-while-you-talk): any hands-free dictation or a session |
| Paste Back | ⌃ ⌘ V | Idle. Pastes a waiting prompt with pictures first, if there is one. |

**Settings → Shortcuts** records replacement chords and also offers tap-to-toggle. The default hold has a 65 ms arming interval to filter ordinary Option–Command shortcuts. Another key, an extra modifier or a pointer gesture disarms a pending hold. Once recording starts, ordinary typing passes through, including Space, Return, Backspace and Tab. Escape cancels the active dictation, and asks first if there is something to lose. Pause and resume can be assigned a shortcut with a modifier; by default, use the widget buttons.

For hands-free dictation, press Space while holding ⌥⌘, then release all three keys. Keep speaking and tap ⌥⌘ again or click the checkmark to finish.

### One after another

*From 1.30.2.*

You never have to wait for the last recording. Press again as soon as you let go: the new one starts at once, and OpenCapture finishes the one before in the background.

- **In order.** The words arrive as you spoke them, each in the text box you are in when they are ready. **Talk and send** presses Return for its own words before the next ones go in.
- **Esc** acts on the recording that is running. The one before it goes on.
- **If the earlier one fails,** a recording of three seconds or more goes to [Drafts](#cancelled-and-lost-recordings), and OpenCapture says so when you are done speaking. With nothing after it, it asks as usual.
- **Undo** is there for the last paste only when nothing was started before it arrived.

Some things have to end first: a prompt with pictures that is being finished or pasted, an open [Transform](#transform-a-take) box, a draft being turned into words, words for the feedback box, or a snap or video being saved. Your press is remembered, and recording starts as soon as that is done. Let go of the keys before that, or press Esc, and nothing starts. In an open Transform box, the hands-free keys and Talk and send submit the box.

### Talk and send

*From 1.26.*

A second dictation shortcut, made for a mouse button. Hold **⌃⌥⌘D**, speak, and let go: your words are pasted and Return is pressed. A tap shorter than 0.4 seconds keeps recording hands-free, and the next press finishes and sends. It works in either activation mode, and it also finishes a dictation you started with the keyboard. Keyboard dictation never presses Return.

- **Mouse button.** Under **Settings → Shortcuts**, click **Talk and send button** and press the button you want (not left or right). Hold it to talk, or click once to start and once to finish. OpenCapture takes that button, so the app under the pointer does not get it.
- **Logitech (Logi Options+).** The button must send a plain mouse button, not a keyboard shortcut: for the MX Master's top button choose **Middle button**, then press it under **Talk and send button**. OpenCapture tells a press posted by mouse software from a real wheel click. If your wheel click starts Talk and send too, the two look the same to macOS: use another button. A keyboard shortcut in Options+ (⌃⌥⌘D) also works, but only as a click: it may tap the keys without holding them.
- **When Return is pressed.** Only when OpenCapture sees your words arrive in the text box, and you are still in the box where you finished. It is not pressed when the words were only copied or shown, the take was cancelled, or you moved elsewhere. Terminal and some other apps do not show what is in them, so there the words are pasted and you press Return yourself.
- **Other endings.** Finish with the checkmark or the dictation keys and nothing is sent.
- **Settings.** Under **Settings → Shortcuts**, choose other keys or turn **Press Return after pasting** off.

The dormant widget sits above the Dock across Spaces, and follows the Dock when it moves to another display. During capture it expands into a live audio waveform with elapsed time. Until the first sound arrives from the microphone it says **Starting…** instead, so start talking when the time appears. Rest the pointer on the dormant widget to open it: Speech, Screen, [Feedback](#feedback-storage-and-deletion) and Settings, shown as icons (a talking face for Speech, two eyes for Screen, a light bulb for Feedback), with a word and your keys above the one you point at, and the highlight circle beside them, which starts Speech with highlighting on. Screen records the display your pointer is on, right away. Settings opens a small box with the shortcuts, the two paste choices, the microphone and the camera, **Feedback**, and **All settings…** for the rest. The controls retract when the pointer leaves. Rest the pointer on any other control in the widget, the menu bar tray or the camera shelf to read what it does: the tooltip comes almost at once and shows your shortcut as keys where there is one. Clicking Speech starts a hands-free take. Pause, Resume and Finish are available during a hands-free take, and the button with the eyes [adds the screen](#add-the-screen-while-you-talk) to any take. If the microphone hears nothing for 4 seconds after you start, or for 15 seconds later on, the widget says **Can't hear you** with the microphone's name and a **Change** button. Recording goes on, and the warning goes away when sound comes in. Click the × or press Esc to cancel the active take while recording, paused, transcribing or cleaning up. A recording of three seconds or more is never thrown away without asking: see [Save this?](#cancelled-and-lost-recordings). Esc remains available alongside any custom cancel shortcut. Closing the studio window leaves the widget and global shortcuts running. In OpenCapture 1.6.2 or later, press **Command-Q** while the studio window is active to quit the app. Use **Settings → General → Show menu bar icon** to hide or restore the status item. **All settings…** in the widget and reopening OpenCapture from Applications both open the studio. Right-click the widget for the microphone, the camera, Give Feedback, Settings, Quit and an active Undo Last Paste action. The menu bar panel has the light bulb beside **Open**, and a right-click on the menu bar icon lists **Give Feedback…** above **Settings…**.

<a id="microphone-and-camera"></a>**Microphone and camera.** Right-click the widget and open **Microphone** or **Camera** to choose one. **Same as Mac**, the standard choice, follows **System Settings → Sound → Input**. A choice is only for OpenCapture and is used for dictation and videos. You can change the microphone during a dictation: the same recording goes on. If the chosen one is unplugged, the Mac's is used until it is back. A video keeps the microphone it started with; its camera can be changed with the arrow beside your face button in the recording pill. The same choices are **Microphone to use** in **Settings → General** and **Camera to use** in **Settings → Screen Snap**.

## Cancelled and lost recordings

> New in 1.13.0.

<img src="Verification/Widget/save-this.png" width="329" alt="The widget asks Save this? with the buttons Keep going, Save draft and Discard">

Press Esc or click the × on a recording of three seconds or more, and the widget asks **Save this?**

- **Keep going** takes the cancel back. A recording resumes hands-free, and a take that was already being processed is inserted as usual. After a lost microphone it says **Use it**, and after a failed transcription **Try again**.
- **Save draft** stops and keeps it.
- **Discard** deletes it now. A video goes to the Trash.

If you do nothing for five seconds, it is saved as a draft. Starting a new recording also saves the old one as a draft. A screen video asks the same when you click its ×, and goes on recording until you answer. Shorter recordings are dropped at once.

**Drafts** also keeps recordings of three seconds or more in which no words were heard, that could not be transcribed, or that were cut off because OpenCapture quit or crashed. It appears in the menu bar tray and in the OpenCapture window only when there is something in it. Play a draft to hear or see what it was, then choose **Turn into words**, **Turn into a prompt** or **Save the video**, or delete it. The words are copied and added to History. You cannot go on recording a draft.

Drafts stay in OpenCapture’s data folder on your Mac and are deleted after seven days. After a crash, a Magic Capture comes back with its sound and pictures. A video that was being recorded in a [session](#capture-while-you-talk) comes back up to its last seconds. Any other screen video cannot be rescued, but your voice in it comes back as a dictation.

## Spoken commands

Say the commands in English. The command parser runs before AI cleanup, so you can use spoken punctuation and layout even in Verbatim mode. The examples below show the formatting step. Light and Polished can also adjust capitalization and punctuation.

| Say | Result |
|---|---|
| Hello comma John period | Hello, John. |
| What is an Oxford comma question mark | What is an Oxford comma? |
| She said quote hello quote | She said "hello" |
| Note open parentheses beta close parentheses | Note (beta) |
| One new line two | One<br>two |
| First new paragraph Second | First<br><br>Second |
| Bullet point milk bullet point tea | • milk<br>• tea |
| Ship it. Wait until tomorrow scratch that | Ship it. |

- **Punctuation** — Say *comma*, *period* or *full stop*, *question mark*, *exclamation mark*, *colon* or *semicolon*. The parser handles common cases where recognition already added a mark.
- **Quotations** — Say *quote* twice in the same take to surround a phrase. You can also say *open quote* and *close quote*, *end quote* or *unquote*. Say *the word quote* when discussing the word itself.
- **Layout** — Say *new line* alone for a single break, at the end of a sentence to leave the cursor on the next line, or twice for a blank line. *Newline*, *next line* and *line break* also work. Say *the word new line* to keep the words. *Bullet point* creates a plain-text bullet.
- **Corrections** — Say *scratch that* to remove the preceding phrase in the current take. To undo text you already inserted, use **Undo Last Paste** within the time you set.

## Models and writing

OpenCapture uses a different local model for each job:

| Job | Model | Download | When it runs |
|---|---|---:|---|
| Speech to text | Parakeet TDT 0.6B v3 | Included | Every take |
| Cleanup | Utter 1.7B (or a Qwen3.5 model below) | Included | Every take in Light or Polished |
| Transform | Gemma 4 E4B (QAT Q4) | 4.22 GB, optional | Only when you use [Transform](#transform-a-take) |

**Start with the defaults.** Parakeet TDT 0.6B v3 turns speech into text using Core ML. OpenCapture applies spoken commands and your dictionary, then Utter Qwen3-1.7B edits the text locally using Metal. The selected cleanup model stays warm between dictations. The default pair took a median **125 ms** for recognition plus cleanup on 13 short recordings on the M3 Ultra. That timing excludes speaking and insertion. [Benchmark and examples](BENCHMARK.md)

### Choose how much editing you want

Go to **Settings → Words**.

| Mode | What happens |
|---|---|
| Verbatim | Keeps the recognizer’s words, applies commands and dictionary entries, and skips the cleanup model. Uses the least memory. |
| Light (default) | Removes filler words and stutters, resolves clear self-corrections and makes small spelling, grammar and punctuation edits. |
| Polished | Also smooths sentence structure and flow. Review names, numbers and technical wording in History when precision matters. |

For example, *“Um, let’s schedule it for Tuesday, actually no, Wednesday at five period”* can become **“Let’s schedule it for Wednesday at five.”** The model is instructed to preserve the original language. OpenCapture checks details such as numbers, negation and dictionary spellings and can fall back to the rule-based version. Ambiguous edits may still need correction.

OpenCapture checks every cleanup before using it. If it changes a number, drops a “not”, answers a question or loses a dictionary word, you get your own words with only filler words removed.

### Transform a take

While recording hands-free, click the wand button. Recording stops and a small box asks what to do with what you said: *make this a short email*, *bullet points*, *translate to Hebrew*. Press Return to insert the result, or Return on an empty box to insert the take as usual. Esc cancels, and asks **Save this?** first.

This is the **Reshape** step. It runs on your Mac over a private socket. Download **Gemma 4 E4B** under **Settings → Models** for the best results, especially outside English. OpenCapture picks it automatically, and otherwise uses Qwen3.5 4B or 2B if one is installed. You do not need to **Select** it: that button changes the cleanup model. The model is loaded only while a take is being transformed. History keeps both what you said and the result. Check translations and rewritten facts before sending.

Gemma was picked on seven short rewrite requests run on an M3 Ultra (email, bullets, checklist, formal tone, grammar, one line and Hebrew translation). It answered in 0.1 to 1.0 s once loaded and used up to 4.6 GB (4.29 GiB) while loaded, on top of the dictation models. That is a small informal check, mainly judged on the Hebrew translation, so read results before sending them. [Details](RESEARCH.md#transform-model)

### Optional cleanup models

For a different model, finish the current recording, open **Settings → Models**, click **Download** beside one model, then **Select** when the download finishes. Wait until it says **Ready**. Use Light or Polished to see the effect of changing models. To switch back, select **Utter 1.7B**. Parakeet stays in place throughout.

| Cleanup model | Additional download | Peak memory with Parakeet | When to try it |
|---|---:|---:|---|
| Utter 1.7B | Included | 2.7 GB | Start here for everyday dictation. Matched 26 of 28 reference edits. |
| Qwen3.5 0.8B | 533 MB | 1.1 GB | Smallest cleanup model when memory is tight |
| Qwen3.5 2B | 1.28 GB | 1.8 GB | Try a larger Qwen with less memory use than Utter in this test |
| Qwen3.5 4B | 2.74 GB | 3.6 GB | Try a larger multilingual model if you have memory to spare |

These figures are the highest sampled sum of resident memory of OpenCapture 1.25.1 and its model process, measured on December 29, 2026 on the 96 GB test Mac. With Verbatim, so no cleanup model, it was 0.7 GB. The app's own `--benchmark` mode ran Parakeet on 13 sound files, then each model on 28 texts and those 13 transcripts, sampled about every 0.1 s. No window was open, so with its windows the app can use a little more. Shared pages may count twice, and other apps change total memory needs. 1 GB is 1,000,000,000 bytes. [Details](BENCHMARK.md#memory)

Only optional model downloads need internet access after installation. The app verifies each download against a pinned SHA-256 and stores it locally. Installed alternatives use disk space even while inactive. Check **Settings → Storage** for totals.

### Personalize the result

- In **Dictionary**, add a spoken form and a written form for a name, company, abbreviation, technical term or phrase. For example, map *project home* to a frequently used URL. Longer matches take priority.
- In **Settings → Profiles**, enable **Apply formatting by destination app**, click **Choose application…**, pick a style and click **Save**. You can use different styles for email, messaging, code, notes and AI prompts.
- To change the app itself, open the Swift package in Xcode or your preferred editor. The [command parser and cleanup prompts](Sources/DictationCore/Formatting.swift) are a starting point for changes with your AI coding assistant.

## Add-ons

An add-on is a separate app that OpenCapture starts and lists in the menu bar. None is included. There are two versions.

- Put `<Name>.app` in `~/Library/Application Support/Stilltype/AddOns/`.
- Its `Info.plist` needs `CFBundleName`, `CFBundleExecutable` and `OpenCaptureAddOn` set to the number `1` or `2`. `OpenCaptureAddOnSymbol` (an SF Symbol name) and `OpenCaptureAddOnDetail` (a short line) are optional.
- It is started only if its signature is valid and made with the same certificate as OpenCapture's. A build with no certificate starts none.
- It is an app of its own to macOS, with its own permissions. It cannot use OpenCapture's, and OpenCapture passes it no audio, history or captures. A version 1 add-on gets no transcripts either. A version 2 add-on gets only the words said for it while you have taking jobs turned on: nothing else, and nothing leaves the Mac through OpenCapture.
- It gets `--add-on` and OpenCapture's process ID, and should quit when that process ends. Quitting OpenCapture asks it to quit.
- A version 1 add-on starts with OpenCapture. It also gets `--open` when a click starts it, and **Open** sends a running one the reopen event.

**Command Mode (1.51).** A version 2 add-on can set `OpenCaptureCommandMode` to the Boolean `true` in its Info.plist. Hold ⌃⇧Space to speak and release to finish. To lock hands-free, tap Return while holding the default shortcut. You can assign modifiers alone, such as ⌃⇧⌘, in **Settings → Shortcuts**. Tap Space while holding that combination to lock. Tap the shortcut again to finish. Or click the round button once to start and again to finish. Green means the microphone is on. Esc, starting a recording or reaching one minute cancels listening.

**Streaming commands (1.51).** Command Mode add-ons with `OpenCaptureCommandStream` set to Boolean `true` can act before you let go. Esc can stop pending work but cannot undo actions already performed. Each turn starts with `stream <turn>`, followed by cumulative `stream-part <turn> <words>` updates and either `stream-final <turn> <words>` or `stream-cancel <turn>`. The turn is a positive integer. Updates can revise earlier words. Reconcile the final words with completed actions to avoid repeating them. These lines replace the preview and command messages below. Other Command Mode add-ons wait for you to finish.

**Live preview (1.50).** While you hold the shortcut, OpenCapture transcribes on this Mac and shows your words in the widget. Pauses do not run anything. A Command Mode add-on can display its own preview instead by setting the Boolean `OpenCaptureCommandPreview` to `true`. Only then does it start at press and receive `preview`, followed by `preview <words>` for each changed draft. Each draft replaces the last one. `preview-end` closes the preview on release, cancellation or timeout. These messages are for display only and may arrive without a final command.

The final words with your dictionary are sent once as `command <words>` (4,000 bytes including the prefix, excluding the newline). They also go to History. No words are pasted. There are no listening, hearing, on, off or job messages in this mode. Each preview line also fits in 4,000 bytes. You can give a new command while the add-on is working.

**Version 2: continuous jobs.** With a version 2 add-on that does not opt into Command Mode, a click on the round button at rest, or ⌃⇧Space, turns taking jobs on. **While it is on, OpenCapture listens until you turn it off**, with the same click or shortcut. Just talk. While you speak, your Mac writes down the words so far and tells the add-on *(1.47)*. After each pause of 0.8 seconds *(1.47; about a second before)*, the words since the last one are saved in History and handed to the add-on, in the order you said them. The add-on gets them as recognized, with your dictionary, so the cleanup model cannot change what you meant; History shows the cleaned text. Nothing is pasted, and no sound leaves the Mac. It keeps listening while the add-on works, so you can add to a job or give the next one.

You always see it: a green button stays beside the widget, and where there is no room for it a green dot. Your dictation keys, highlighting, videos and pictures work as before. While you dictate or film, the microphone is yours and nothing of it goes into a job. Taking jobs turns itself off after 3 minutes of silence while the add-on is ready, when the Mac sleeps or locks, when you switch users, or when the add-on or the microphone is gone. Escape turns it off while the add-on is ready. It is always off when OpenCapture starts.

No words are lost. A sentence you did not finish when you turned it off, or began a dictation, stays in History and is handed to nobody. A long stretch with no speech noticed is written down too: words found go to History, and silence is thrown away. You can change the shortcut in **Settings → Shortcuts**. During a recording the round button still switches highlighting, and the guided tour is unchanged. If there are several add-ons of this kind, the first by file name gets the jobs.

- It is not started with OpenCapture, but the first time it is needed: a click on the button, or **Open** in the menu bar.
- It also gets `--socket` and the path of a Unix socket in a private folder that OpenCapture made and listens on. It connects to it.
- Lines are UTF-8 and end in a newline. To the add-on: `on` (first after taking jobs is turned on), `off`, `listening` (the microphone hears for a job), `quiet` (it does not), `hearing` (somebody began to speak), `hearing <words>` (the words so far), `heard nothing` (no `job` will come of what was heard), `job <words>`, `open` (show yourself) and `quit`. An add-on ignores lines it does not know. From it: `state ready`, `state working`, `state paused` or `state asks`, first right after it connects and again at every change. Other lines, and lines over 200 bytes, are ignored.
- The words are one line: line breaks and control characters become spaces. With `job ` or `hearing ` the line is at most 4,000 bytes. A longer job is not sent. Of longer words so far, the last part is sent.
- `hearing <words>` holds all words of the sentence being said, not only the new ones. It is sent when they change, at most about three times a second, and can differ from the next one and from the `job`. It ends with `job` or `heard nothing`. If the next sentence has begun by then, `hearing` follows again.
- A job is sent whatever state was said last, so the add-on decides what to do with one while it works. It is never sent again. If the add-on cannot be reached, a short message says so, and the words are in History.
- Both sides check each other. OpenCapture takes the connection only from a program that is signed with its certificate and runs from the add-on's own app. The add-on should check that the other end is the process it was given, signed with the same certificate, before it obeys a line.

## Updates

**Coming from OpenSpeech:** quit OpenSpeech, move **OpenCapture.app** to **Applications** and delete **OpenSpeech.app**. It is the same app to macOS, so permissions stay, and it reads the same settings, history and captures. The folders on your Mac keep their old names, so nothing has to move and links you gave an agent go on working. `Scripts/install.py` does all of this for you once OpenSpeech is closed.

OpenCapture never looks for new versions online. To update a download, quit OpenCapture and drag the new app to **Applications**. If you build it yourself, `Scripts/install.py` can leave the new version ready while you work:

- **Update ready, restart** appears in the menu bar panel, at the top of the window and in the right-click menu of the icon. OpenCapture closes, changes to the new version and opens again. Quitting changes to it too, and it is there the next time you open it.
- It is not offered while you dictate, record, transcribe, snap, film or record a demo, while a model downloads, or while you have typed something that is not saved.
- OpenCapture looks in `~/Library/Application Support/Stilltype/Update` every 10 seconds. It accepts only a higher version of itself that is complete and signed by the same identity as the installed app, so permissions stay.
- The two versions change places in one step of the file system. If macOS refuses, nothing changes and OpenCapture says so.
- The version before stays in that folder until the new one has loaded its models, and is then removed.

### What is new

After an update, a small window, **New since you were last here**, opens once, the first time you bring OpenCapture to the front. It lists what changed since the version you saw last, newest first. It does not open the first time you install, and never while you record, while words are on their way, during setup or in the guided tour: it waits for the next time. To read it again, right-click the menu bar icon and choose **What's New…**, or click **Show** next to **What's new** in **Settings → General**. The words come from [CHANGELOG.md](CHANGELOG.md), which is bundled with the app, so nothing is downloaded.

## Troubleshooting

| Symptom | What to do |
|---|---|
| Holding ⌥⌘ does nothing | Hold both keys until the waveform appears. Confirm all three rows in **Settings → General** are enabled. Check **Settings → Shortcuts** for changes or conflicts. |
| OpenCapture is already enabled but shortcuts fail after updating | Quit OpenCapture. In **Privacy & Security → Accessibility**, remove the old OpenCapture entry and use **+** to add the copy in Applications. Turn it on and reopen the app. From 1.7.1, **Allow** in **Settings → General** clears the outdated entry for you. Ad-hoc builds need fresh approval after every update; builds signed with the same identity do not. |
| **Can't hear you** or no speech is detected | The widget names the microphone in use. Click **Change** in the warning, or right-click the widget and open **Microphone**, and choose another one. Recording goes on. Speak and confirm the input meter moves. Verify the app’s Microphone permission. |
| A recording is gone | Click the menu bar icon and look for **Drafts**. Cancelled, silent and failed recordings of three seconds or more wait there for seven days. |
| A preview appears instead of a paste | Click an editable field and press **⌃⌘V**. If the app cannot verify the field, use **Copy** and paste manually. Some web editors expose limited accessibility information. |
| A model won’t load | Check free space and open **Settings → Models → Retry model preparation** if shown. For a failed optional download, reconnect and retry or select bundled Utter. Verbatim can run with speech recognition alone. |
| You closed the window or hid the menu icon | Hover above the Dock and open Settings, or reopen OpenCapture from Applications. Right-click the widget to quit. |

## Insertion and undo

OpenCapture finds the focused input field and its current selection when transcription and cleanup finish. You can click a different field, move the cursor, switch pages or switch applications while dictating. The text goes to the editor focused at delivery time. OpenCapture retries briefly if the focused editor is temporarily unavailable. For direct selected-text insertion, it verifies the current field and caret before editing without changing the clipboard. Terminal and web-style editors receive one native Paste event at their current caret. OpenCapture then puts back what you had on the clipboard: at once when it can verify the new value, and otherwise about 1.5 seconds later, so the app has time to read the paste. Something you copy in between stays. A snap that is pasted by itself follows the same rule. It skips native Paste for concealed, unmaterializable or oversized clipboard contents.

If OpenCapture finds no usable input field at delivery time, it opens a six-second preview above the Dock. The card shows the start of the text and **Copy**. Rest the pointer on it to read all of it, change it with **Add a prompt**, or close it. While the card says **Working on it**, press Esc (or your own Cancel keys) to stop the change: the words on the card and the clipboard stay as they were. At any other time the card leaves Esc to the app in front. The time stands still while the pointer is there. Clipboard fallback copies automatically when possible. A newer clipboard change during attempted delivery is preserved. A secure field also takes the clipboard path.

A confirmed paste flashes **Pasted** for under a second. If OpenCapture sends native Paste without an accessible receipt, it flashes **Paste sent** and puts your clipboard back a moment later. When the field can be read and nothing arrived in it, the words stay on the clipboard instead. If the selected field changes during the write itself, delivery can fall back to the clipboard. Check the field before using **⌃⌘V** to avoid inserting the same text twice.

<img src="Verification/Widget/fallback.png" width="374" alt="A small card that says Copied to clipboard, with the words and a Copy button">

Automatic insertion support depends on the target app’s macOS Accessibility implementation.

Undo targets the recorded field and inserted span. It checks the deadline, focus, expected full text and selection and restores replaced text where applicable. It never sends a global Command–Z. Choose **Undo Last Paste** from the menu bar or right-click the widget. The default window is five seconds. Adjust it from zero to 30 seconds in **Settings → General**.

## History and approved examples

**History** searches original and cleaned text, saved corrections, model and destination. Click a dictation in the list to read it and inspect both versions, model, profile, mode, timings and duration. **Copy** is on the row under the pointer and next to the text. Give feedback, click **Correct it** to save a corrected version, then explicitly turn on **Good example**. Editing a correction clears its approval.

**Export approved…** writes a UTF-8 JSONL file with one conversation per line. Each has system, user and assistant messages containing the editing prompt, original speech transcript and approved target. A thumbs-up alone does not approve a record. Approved corrections can become short style examples in later cleanup prompts. Two or more matching word/phrase corrections produce a dictionary suggestion for review. Training runs are separate from dictation. No model parameters change automatically.

Local files are under `~/Library/Application Support/Stilltype/`. Library.json stores history, settings, approval state and the dictionary. It is written in the background, and quitting waits for it. Models contains optional installed GGUFs. Temporary contains active takes, each until its words are in Library.json. Drafts holds [cancelled and lost recordings](#cancelled-and-lost-recordings) for seven days. The audio of a completed take is removed unless audio retention is on. The next launch moves what a crash left in Temporary to Drafts. Retained WAVs are accessible from History. Model downloads are the app’s outbound network operation. Inference calls use a filesystem Unix socket in a private directory.

## Memory and CPU use

The bottom of the menu bar tray and menu shows what OpenCapture and its cleanup model are using now, plus the peak memory since launch. Readings are taken every five seconds, or every second while either is open. They stay on your Mac and are not saved.

| Meter | Green | Orange | Red |
|---|---|---|---|
| Memory | Under 3 GB | 3 GB | 5 GB |
| CPU, 1 minute average | Under 40% | 40% | 100% |

CPU is measured like Activity Monitor: 100% is one full core. On Macs with less than about 12 GB of memory, the memory limits drop to 25% and 40% of what is installed. The larger 4B cleanup model can sit in orange during normal use. GPU use is not shown.

## Feedback, storage and deletion

Click the light bulb to leave an idea or a problem: in the widget (rest the pointer on it), or at the bottom of the menu bar panel. It is also in the widget's Settings box, and as **Give Feedback…** when you right-click the widget or the menu bar icon. Type it, or choose **Speak** and talk. Return saves and Escape closes. If you close it or start something else, the words are kept until OpenCapture quits.

It also opens while something is being recorded, turned into words or pasted. Then the box has its own place just above the recording bar, without **Speak**. The app in front stays in front, and the recording goes on. What you type there, Return and Escape included, does nothing to the recording, and ⇧ for a capital does not highlight. Your shortcuts with ⌃ or ⌘ still work. When the words are ready, the box lets go of the keyboard so they reach your app, and it stays until you save or close it. It is never in your pictures or videos.

The **Feedback** page lists every note, and you can write one there too. OpenCapture saves each note and app version locally. A separately configured collector can send feedback to a tracker. OpenCapture reads its optional `feedback-results.json` beside the library every 15 seconds while Feedback is open. Each matching note shows its latest reported status, owner and Linear link when available. New fixes appear together until your next visit. Saved locally means no receipt is available. Deleting a note does not withdraw an external ticket. To give your notes to a coding agent, run `python3 Scripts/feedback.py`. It prints only the notes, never your dictations.

Transcription-specific ratings, corrections and approval for training live in **History**.

**Settings → Storage** shows file sizes for recordings, the local library, diagnostics, temporary audio, Magic Captures, snaps, drafts, feature demos and models, with a combined total. Choose a dictation in History to delete its audio while keeping the text and approval, or delete the dictation and its recording together. Storage also provides bulk deletion. Every deletion you start there asks for confirmation. **Clearing** sets [how long captures stay](#how-long-captures-stay). Files you exported elsewhere remain under your control.

The optional local diagnostics contain event times, matched actions, model identity, processing durations, how long a recording took to start or to change display, how long the words of a video took, permission state and delivery outcomes such as a missing field or changed target. They exclude transcript text, audio and clipboard contents. View recent events, reveal the JSONL files, switch logging off or clear the logs in Storage. The current and previous log files together are capped at approximately 1 MiB.

## Build and verify

The source uses Swift Package Manager with a pinned FluidAudio commit. This release was built on arm64 macOS 27.2.1 with Swift 6.4.4 and Apple Command Line Tools. Minimum deployment target is macOS 15. The builder signs with a self-signed local identity. The app has not been Developer ID signed or notarized.

From this source directory, use a cache and output path you own. The first build needs network access for pinned source, runtime and model files.

```sh
python3 Scripts/build-app.py --cache "$PWD/.cache" --output "$PWD/dist/OpenCapture.app"
python3 Scripts/fixtures.py "$PWD/Verification"
swift test -c release --scratch-path "$PWD/.cache/build"
```

GitHub runs the Swift and Python tests on every pull request. Its Mac is a small virtual machine, so a few tests are turned off there, each with its reason. They run on your Mac.

To build and install in one go, run `python3 Scripts/install.py`. Add `--app` with a path to install a build you already have. If OpenCapture is closed, it is replaced at once. If it is open, the new version waits and OpenCapture offers [**Update ready, restart**](#updates). Only a higher version than the installed one can wait.

Each build is about 2 GB. After installing one, run `python3 Scripts/clean.py` to remove the other copies and build output. It keeps the downloaded models. Add `--dry-run` to see the list first.

The builder verifies the runtime archive and model files, collects the required dylibs, compiles the worker supervisor, generates the icon, and signs and verifies the app. By default it signs with a self-signed identity that it creates on first use in `~/.config/openspeech-signing`, in its own keychain. macOS ties Accessibility approval to the signature, so reusing this identity keeps shortcuts working across builds. Keep that folder private and back it up: losing it means approving the app once more. Set `--identity` to another code-signing identity, or to `-` for an ad-hoc build. Xcode can open Package.swift. Use the packaging command to produce a standalone app with weights and runtime.

For a repeatable, silent capture-to-insertion check, set APP to the built app. This exercises the production audio graph using a muted player, pause/resume, both models, actual NSTextView editing, undo, recall, a private clipboard and persistent history.

```sh
APP="$PWD/dist/OpenCapture.app"
"$APP/Contents/MacOS/OpenCapture" --verify-workflow \
  "$APP/Contents/Resources" "$APP/Contents/Helpers/Inference/OpenCapture Dictation Cleanup" \
  "$PWD/Verification/Audio/dictation-1.wav" "$PWD/workflow.json"
```

The external-editor test exercises real system keyboard events and the production Accessibility delivery path. Quit the ordinary studio window’s app using the menu-bar **Quit OpenCapture** command before this test so only the test process receives global keys. Approve the packaged app’s Accessibility access first.

```sh
swiftc Scripts/test-editor.swift -o "$PWD/.cache/OpenCaptureTestEditor"
open -n -W -a "$APP" --args --verify-desktop \
  "$PWD/Verification/Audio/dictation-1.wav" "$PWD/.cache/OpenCaptureTestEditor" "$PWD/desktop.json"
```

Append `--web` after the desktop report path to exercise a real WebKit textarea. Both desktop variants close the studio and check the persistent widget, hands-free lock, pause/resume, automatic insertion, changing the selected field during processing, Paste Back into a second selected field and the timed clipboard preview.

To run the separate integration tests against two native fields, two WebKit fields, and the widget, grant Accessibility to the test runner and use the following command. The foreground tests require an uninterrupted desktop while they open and close their test editors.

```sh
OPENCAPTURE_TEST_EDITOR="$PWD/.cache/OpenCaptureTestEditor" OPENCAPTURE_TEST_APP="$APP" \
  swift test -c release --scratch-path "$PWD/.cache/build"
```

Set `OPENCAPTURE_TEST_CHROME=1` to add the Chrome selection-and-undo check. Foreground changes can cause guarded undo to decline.

The optional physical-microphone check uses the normal running app, holds and releases the default recording chord while a dedicated editor is focused, and plays a short known phrase through the current output. It requires the speaker and microphone to be within acoustic range and leaves the resulting take in normal history. The system volume is untouched.

```sh
swift Scripts/live-check.swift "$PWD/.cache/OpenCaptureTestEditor" \
  "$PWD/Verification/Audio/dictation-1.wav" "$PWD/acoustic.json"
```

## Reproduce the model comparison

The verification directory includes the text cases, human speech samples, references and raw results. Generate the five synthetic WAV fixtures on your own Mac with `python3 Scripts/fixtures.py "$PWD/Verification"`. To rerun every cleanup candidate, populate a benchmark resource folder and pass it to the release binary.

```sh
BENCH="$PWD/.cache/benchmark"
mkdir -p "$BENCH/Models" "$BENCH/Results"
cp Resources/Models.json Resources/DefaultModel.txt "$BENCH/"
python3 Scripts/assets.py "$BENCH/Models" speech 0.8B 2B 4B Utter
"$APP/Contents/MacOS/OpenCapture" --benchmark "$BENCH" \
  "$APP/Contents/Helpers/Inference/OpenCapture Dictation Cleanup" "$PWD/Verification" "$BENCH/Results"
python3 Scripts/assets.py "$BENCH" Cohere2 CohereNano
"$APP/Contents/MacOS/OpenCapture" --compare-speech CohereNano "$BENCH/CohereNano" \
  "$PWD/Verification" "$BENCH/Results/cohere-nano.json"
"$APP/Contents/MacOS/OpenCapture" --compare-speech Cohere2 "$BENCH/Cohere2" \
  "$PWD/Verification" "$BENCH/Results/cohere-2.json"
python3 Scripts/score.py "$BENCH/Results"
```

[Measured quality and latency](BENCHMARK.md) · [Repository and model research](RESEARCH.md) · [Component attribution](Licenses/ATTRIBUTION.md)


## License

OpenCapture’s source is distributed under the MIT License. Models, runtime components and the LibriSpeech fixtures retain their upstream licenses. [MIT license](LICENSE) · [Third-party notices](Licenses/ATTRIBUTION.md)
