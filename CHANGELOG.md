# Changelog

## 1.52.4

- **Follow your feedback.** With a feedback service connected, see who picked up a note, open its Linear issue and catch up on fixes since your last visit.

## 1.52.3

- **⌥⌘2 works while you highlight.** Hold ⇧ to draw over a screen video and the screen shortcut still stops it.
- **Remember your camera choice.** The normal screen video shortcut and Video in the picker follow **Show my face in videos**. The face shortcut still always adds your face for that video.
- A screen video from a speech capture goes with the words when the destination accepts files.
- Screen shortcut, camera choice and completed video paste coverage (ARI-1468). <!-- developers -->

## 1.52.2

- Activity Monitor shows **OpenCapture Dictation Cleanup** and **OpenCapture Model Supervisor**, so you can see which app runs each process.
- Name the bundled inference helpers (ARI-1460). <!-- developers -->

## 1.52.1

- **Paste Back** (⌃⌘V) now includes the screenshots and videos from your last capture even after you’ve pasted it once.
- **Capture Shelf** shows one thumbnail per capture, newest first, with pins above. Hover to see the transcript and attachments. Drag the whole capture or just one file.
- Restore attachments on repeat paste (ARI-1444). <!-- developers -->

## 1.52.0

- **Change what you record.** Click the × on the top edge of a selected area or window, then drag a new area or click another window. Your camera and microphone stay on. Esc brings back your previous selection.
- **Paste files together in T3 Code.** Paste all, Paste Back and saved prompts now send multiple pictures and videos together, just like automatic paste.
- Recording source changes and batch paste coverage (ARI-1443, ARI-1441). <!-- developers -->

## 1.51.0

- **Paste a whole capture into T3 Code.** Finish speaking and your words arrive first, followed by your screenshots and videos together.
- **Hands-free commands.** Assign a shortcut like ⌃⇧⌘ and tap Space while holding it to lock. With the default ⌃⇧Space, tap Return instead. Tap the shortcut again to finish.
- **Streaming commands.** Compatible add-ons can begin working while you speak. Esc stops pending work but cannot undo completed actions.
- Batch delivery and the optional Command Mode streaming protocol (ARI-1441, ARI-1442). <!-- developers -->

## 1.50.0

- **See your command as you speak.** Hold ⌃⇧Space and watch the words appear. Pause between steps, then release to run the whole command. Esc cancels.
- ARI-1415 adds the optional version 2 `OpenCaptureCommandPreview` flag and preview messages. <!-- developers -->

## 1.49.0

- **Command Mode.** With a compatible add-on, hold ⌃⇧Space to speak and release to run one command. Pause between steps as long as you need within a minute. Esc cancels before release.
- **Capture Shelf.** Find pictures and videos by recording time. Remove one attachment, clear a recording or clear the shelf. Clearing keeps pins and leaves files and prompts intact. **Undo** puts things back.
- Capture Shelf grouping and clearing tests (ARI-1410). <!-- developers -->
- ARI-1408 adds the version 2 `OpenCaptureCommandMode` flag and the `command <words>` line. <!-- developers -->

## 1.48.0

- **Find a recording in the menu bar.** Each recording has a date and time. Choose one to read every word and see the pictures and videos where they belong.
- **Copy last prompt** copies the latest words and file links. Choose **Paste** on an older prompt to send the pictures to apps that accept them.
- Recording history and paste tests (ARI-1407). <!-- developers -->

## 1.47.0

- **Add-ons get your words while you say them.** While jobs are on, an add-on is told what is heard so far, and each sentence is handed over after a pause of 0.8 seconds instead of 1.2.
- **Your words, not a rewrite.** An add-on now gets the words as recognized, with your dictionary, without waiting for the cleanup model. History still shows the cleaned text.
- For add-on developers: new lines `hearing`, `hearing <words>` and `heard nothing`. <!-- developers -->

## 1.46.0

- **New since you were last here.** After an update a small window lists what changed, once, the first time you bring OpenCapture to the front. It never opens while you record, during setup or in the tour.
- To read it again, right-click the menu bar icon and choose **What's New…**, or click **Show** next to **What's new** in **Settings → General**.

## 1.45.1

- **Your clipboard stays yours.** What OpenCapture pastes no longer stays on the clipboard, also in Terminal and other apps that cannot confirm a paste, and for a snap that is pasted by itself. What you had copied is back about a second and a half later. Only what was not pasted anywhere is copied.
- Clipboard history apps that follow the usual marks skip what is only there for a paste.

## 1.45.0

- **A note is one click away.** A light bulb is now in the widget, between Screen and Settings, and at the bottom of the menu bar panel. A right-click on the menu bar icon lists **Give Feedback…** too.
- **It opens while you record.** The box sits above the recording bar, and typing, Return and Escape there do nothing to the recording. When the words are ready they go to the app in front, not into the box.

## 1.44.2

- The line beside the name is gone again. Only **OpenCapture** stands there.

## 1.44.1

- A short line beside the name, at the top of the window and on the first setup screen.

## 1.44.0

- **Your camera is in the recording bar.** While the screen records, click the button with a person in a frame to show your live face in the bottom right corner, and click again to hide it. The arrow beside it picks the camera, and another one takes over if it is unplugged. The picture button now looks like a picture, not a camera.
- **The record keys end the whole recording.** While the screen is recording, ⌥⌘2 finishes everything. The eyes button alone stops the screen and leaves your voice going. A line under the bar says which keys end the recording.
- **Fewer pictures.** Circle the same thing again and it stays one picture, with its number at both places in your words. A changed screen still gets a new picture. Zigzags, arrows, wedges and scribbles no longer count as circles.
- A click or a scroll with ⇧ held no longer ends highlighting while you record.
- **Delete** in the strip of captures, for all of them or the ones you chose, with **Undo**. After a recording that saved two or more captures you can delete some or all of them, or keep them. Escape and doing nothing keep them.
- The strip opens with a click on the small stack, no longer when the pointer passes over it. It takes the place of the live preview and is only as wide as it needs to be.
- The top of the live preview looks out over the bar while a video records, and grows when you rest on it or click it.
- **Clearing the shelf is fast.** **Archive** is now also under the large preview. After **Archive** or **Toss** the next capture takes its place at once, so you can go through many without moving the pointer. **Undo** brings back the whole run.
- A small sound wave beside the pointer moves with your voice while something records, with a red dot while a video does. Turn it off with **Show the sound wave under the pointer** in **Settings → Highlight**.
- **Hold ⇧ to highlight** is a little smaller.
- Circled pictures you remove go to the Trash.

## 1.42.0

- Taking jobs for an add-on is now on or off. Click the round button at rest, or press ⌃⇧Space, and just talk: each pause makes the words since the last one a job, also while the add-on works on an earlier one. Click or press again to turn it off. A green button shows that it is on.
- While it is on OpenCapture listens until it is turned off. It turns itself off after 3 minutes of silence, and when the Mac sleeps or locks. Dictation works as before.
- For add-ons: new lines `on`, `off`, `listening` and `quiet`. `warm` is gone. <!-- developers -->

## 1.41.0

- An add-on can now take spoken jobs. With such an add-on, the round button beside the pill takes a job when nothing is being recorded: click it, say what to do and click again. The words are saved in History and handed to the add-on instead of being pasted. During another recording the button still switches highlighting. Without such an add-on nothing changes.
- An add-on of this kind starts the first time it is needed, not with OpenCapture.

## 1.40.1

- The highlight button is back beside the pill, as it was before 1.40.0. Click it at rest to speak with highlighting on, or during a recording to switch highlighting on and off.
- An add-on no longer has a button beside the pill. It is opened from the menu bar list only.

## 1.40.0

- Each add-on now has a round button beside the pill that opens it. With no add-on there is no round button.
- The highlight circle is gone: hold ⇧, or your own highlight key, to highlight. One click on the circle at rest used to start speech with highlighting on, and that goes away with the button.
- The tip at the pointer now reads **Hold ⇧ to highlight**. Two taps still take a picture.

## 1.39.0

- The shelf is easy to find. On a display without a camera housing, the thin line at the top is now a small dark pill with the number of captures in it. Under a camera housing, the number peeks out just below it. It bumps once when the number goes up, unless Reduce Motion is on.
- **Archive** takes one capture off the shelf: rest the pointer on it and click the box button. **Clear** takes off everything at once. Both have **Undo**. No file is moved or deleted, pinned ones included, and what you archived stays off after a restart. **Toss** still moves a file to the Trash.
- A video plays with sound when the pointer rests on it, small or large, with buttons to mute it (remembered) and to open it large. It is silent while you record, and stops when a recording begins. With Reduce Motion it waits for **Play**.
- The shelf now holds every capture that is not archived, not only the first 12.

## 1.38.0

- **Screen** is one thing now. Press **⌥⌘2** or click **Screen** and the whole display records at once. For about 3 seconds you can drag to make it just an area, or click a window to make it just that window. Do nothing and the whole screen goes on. It works while you hold the keys, with your face, and when you add the screen while you talk.
- You get one file in the shape of what you chose, without bars and without the rest of your screen, and your voice is in it from the start. If the choice cannot be recorded, the whole screen goes on and OpenCapture says so.
- A soft red glow runs around what is being recorded: along the edges of the display, or around the area or window. It is dim while paused and gone as soon as the screen stops. It is never in a video or a picture. Turn it off with **Glow around what is recorded** in **Settings → Screen Snap**.
- The list at the pill has one row for **Screen**. **⇧⌘2** works as before, and is called **Take a picture** in the settings and the menu bar.
- **Highlight** in that list shows **+ ⇧**: you add Shift while you record.

## 1.37.1

- Screen videos have your voice again with every microphone. Since 1.29.0 a microphone that records in 24 bits, as many USB ones do, gave a video without sound, and the level in the pill did not move.
- If a video ever comes out without the sound it should have, your voice is no longer thrown away. It goes to Drafts, and OpenCapture says so.
- OpenCapture no longer quits by itself when a screen video has been saved. The video was kept, but it was not copied and nothing was shown.

## 1.37.0

- Tap the highlight key twice during any recording, held, hands-free or a video, to take a picture of the display under the pointer. In a dictation it joins your words. A capital letter, ⇧click or ⇧ with an arrow never takes one.
- The camera button is in the pill during a dictation too, and the tip at the pointer now reads **⇧ highlight · ⇧⇧ picture**.
- What you capture while recording is now a small stack beside the pill, so it no longer covers what you type in. Rest the pointer on it, or click it, for everything.
- When a recording that captured something ends, the shelf under the camera drops down and shows what was saved, with a switch between **Last recording** and **All**. Turn it off with **Drop the shelf after a recording** in **Settings → Screen Snap**. You can also open the shelf during a recording.
- ⌃⇧A, ⌃⇧W and ⌃⇧S work from the start of a hands-free dictation, not only after the first circle.
- After a click on the circle at rest, a small line over the pill says **Draw a circle around something** until the first circle.
- A picture or video key pressed while your last words are still being written is no longer lost. It runs as soon as they are done, unless you cancel, start something else or ten seconds pass.
- The tour no longer waits for a video. When a step is done, or you skip it or end the tour, a video that still records is finished and saved. It says so when you film by accident in any step, and when it heard no words it tells you what to do.
- Videos you made in the tour are not pasted into another app, also when they finish after it.
- Cleanup is used more often. It used to be thrown away when it wrote "five" as 5 or 1000 as 1,000, put quotes around a name, or wrote "I don't, I don't" once.
- Cleanup can no longer turn "I cannot do it" into "I can do it", or "there is no reason" into "there is a reason". The words you said are used instead.

## 1.36.0

- Add-ons: a place for local add-on apps. One signed with the same certificate as OpenCapture gets a row in the menu bar list. None is included.

## 1.33.0

- Add your screen while you talk, and take it away again. The recording pill has a new button with two closed eyes. Click it, or press **⌥⌘2**: the eyes open and the display under your pointer is recorded too. Do it again and they close: the screen stops while your voice goes on, without a gap. As often as you like, in one recording. The buttons stay where they are, so a second click lands on the same one.
- It works for a recording that began with **Screen** too: click the button and it goes on as speech, with everything you said from the start. It needs **Record my voice in videos**.
- The left of the pill shows what is being recorded now: only your voice, or your voice and the screen. The line is red while the screen is on. The time is that of the whole recording and never starts over.
- One **Finish** ends everything. You get one prompt: every word in order, with a mark where each video began, and the videos with it. They are in the Drive as well. Never add the screen and it is an ordinary dictation. Leave it on from beginning to end and it is an ordinary video.
- Pausing a recording rests the screen too, and it comes back when you resume.
- If the screen cannot be recorded or stops by itself, OpenCapture says so and your voice goes on. If a video that began with **Screen** cannot be saved, what you said in it goes to Drafts. After a crash it does too.
- **⌥⌘2** and **⌥⇧⌘2** used to do nothing during a dictation. In the first second of holding the dictation keys they still start a video instead.

## 1.32.4

- A prompt with pictures now pastes the pictures themselves in many more places. T3 Code and Slack get your words with `[image 1]` markers and then each picture, like Claude and ChatGPT. Web browsers and other apps get your words with a link to each file and then the pictures, so nothing is lost when an app ignores them. These new places were not tried by hand yet.
- Code editors such as VS Code, Cursor, Zed, Xcode and the JetBrains apps still get links only, because a picture pasted there can be written into your project. Terminals still get paths.
- **Paste** in the working space follows the same rules. In a code editor it now pastes the paths, and in an app OpenCapture does not know, a picture goes without its file link, so a plain text box no longer gets a path from it.
- Choose **Links** next to **Pictures arrive as** under **Settings → Highlight** to get links instead of pictures. Terminals keep getting paths.
- After a prompt with pictures is pasted, **Undo Last Paste** is no longer offered. Before, it could still try to take out the dictation you pasted just before.

## 1.32.3

- The highlight key is **⇧** now. Hold it while you record and draw. It was ⌃. A key you chose yourself stays. If ⇧ is part of your recording keys, the first free of ⌃, ⌥, ⌘ and fn is used.
- Typing with ⇧ during a recording never highlights: a capital letter, ⇧ with an arrow, ⇧click, ⇧drag and ⇧⌘2 go where they always went.
- The note at the pointer is now a small **Hold ⇧ to highlight** tip beside the arrow, the size of the other tips.
- The circle beside the widget does more. At rest, one click starts hands-free **Speech** with highlighting on. During a recording it switches highlighting on or off. It is off again when the recording ends, so it is never green while nothing records.

## 1.32.1

- New icons for what you say and what you see. **Speech** is a face from the side, talking. **Screen** is two eyes.
- Tooltips come almost at once, and at once when you move to the next control. They fade in briefly, or not at all with **Reduce Motion**.
- Tooltips look like the widget, and show your own shortcuts as keys.
- **⇧⌘2** always opens on **Picture**. It used to open on what you used last, so somebody who had filmed once got a video when they wanted a picture. **V** is still one key away.
- The picture step of the tour can no longer get stuck on a video. It says when a video is recording, and a picture you take during one counts. The steps say more clearly what to press and what to do with the mouse.
- The highlight key also works when you press it first, or at the same moment as the keys you talk with.

## 1.32.0

- A guided tour you take by doing. The screen dims, a spotlight moves to the one thing that matters, and your own shortcuts light up while you hold them. Talk, use the widget, take a picture, circle it while you talk and paste it again, in a practice window where nothing goes into another app. It takes about a minute and a half and closes by itself.
- **Show me** on each card draws the step for you. **Skip**, **End tour** or **Esc** get you out at any time.
- New users get the tour after the permissions page, which takes the place of the two practice pages. Everyone else is asked once, and **Not now** is remembered. Start it again from **Settings → General → Show me how it works**.

## 1.31.0

- One recorder with fewer buttons. The widget now has **Speech**, **Screen** and **Settings**. **Magic Capture** is no longer a separate way to record: it is a switch, in the circle beside the widget.
- Highlight whenever you want. Hold **⌃** while you record and a green line follows the pointer. Let go and it is gone. Click the circle to keep it on. Green means on, and it stays on until you click it again. The line is no longer there all the time.
- In a dictation, what you circle becomes pictures next to your words, as before. You can decide halfway: what you said before the first circle is in the prompt too. Circle nothing and it is an ordinary dictation.
- In a video of a display or an area, the line you draw is in the video. A video of one window cannot have it, and OpenCapture says so.
- A note under the pointer shows the key while you record. Turn it off under **Settings → Highlight**, and choose another key under **Settings → Shortcuts**.
- **Screen** in the widget starts a video of the display your pointer is on right away. **⇧⌘2** still picks an area, a window or a picture, and so does **Area or Window…** in the menu bar.
- **⌃⌥** still works as before, with highlighting on from beginning to end. It is called **Speech with highlighting** in **Settings → Shortcuts**.
- The light bulb for feedback moved from beside the widget into its **Settings**.
- A video you move to the Trash just as its words are being written down no longer loses them.

## 1.30.2

- Start the next recording right away. The dictation keys, hands-free, **Talk and send**, its mouse button and the Magic Capture keys now work while your last words are still being written down, cleaned up or pasted. Before, OpenCapture ignored you until that was done. On an Apple M3 Ultra that was about 0.7 seconds after a 13-second recording, and now the next one starts in under a millisecond (measured with the real models, without the time the microphone takes to open). The words arrive in the order you spoke them, each in the text box you are in when they are ready.
- Esc cancels the recording that is running, never the one before it. **Talk and send** presses Return for its own words only, before the next ones go in. If the earlier recording cannot be turned into words it goes to Drafts, and OpenCapture says so once you are done speaking.
- When the next recording really has to wait, your press is remembered and it starts as soon as it can: while a Magic Capture is being finished or pasted, while a snap or video is being saved, and while a draft is being turned into words.
- You can speak while the models are still loading after opening the app. The words follow when they are ready.
- The history file is written in the background, so a long history no longer holds up your next press. The recording is kept until its words are safely on disk.

## 1.30.1

- While the microphone starts, the widget says **Starting…** instead of showing a line and a time that stands still at 0:00. The line and the time come together, when the first sound has arrived. Before, it could look ready for some seconds while what you said was lost.
- The current microphone is kept prepared between recordings, without listening, so a press only has to start it.
- A recording starts quickly when a Bluetooth headset is the Mac's microphone and speaker. OpenCapture now opens only the microphone it records from, and never the speaker.
- A microphone you chose, such as a USB microphone, works again while a Bluetooth headset is connected. Before, it could fail with **Microphone not responding**.

## 1.30.0

- **Talk and send** can sit on a mouse button itself. Choose it under **Settings → Shortcuts → Talk and send button**, then hold it to talk and let go to paste and press Return, or click to start and click again to finish. This works where mouse software only taps a keyboard shortcut.

## 1.29.1

- Press Esc, or your own Cancel keys, while the card says **Working on it** to stop changing your words. The card and the clipboard keep what they had, and the model stops working on it at once. Before, Esc did nothing there.

## 1.29.0

- A recording follows you to another display. Start one with **⌥⌘2** or **⌥⇧⌘2**, or of a whole display in a Magic Capture session. Rest the pointer on another display for a moment and the same video goes on there, with your face if it was in it. It stays one file, in the size it started with. A display you picked yourself with **⇧⌘2** stays the one you picked.
- See what is being recorded. Rest the pointer on the recording pill and a small live picture opens above it. Click it or press **⌃⌥⌘2** to keep it open, and again to hide it. It is not in the video. The keys are ours only while a video records, and you can change them under **Settings → Shortcuts**.
- Read what you said in a video. Your words are written down on this Mac just after the video is saved, so saving never waits for them. They are on the card above the Dock, and in the Drive under the large video, where you can copy them. Search finds a video by them.
- A video remembers where your pointer was, on which display, and where you clicked. **With times and pointer** copies every line you said with its time and that place, for an agent that cannot watch a video. Never which keys you pressed.
- The pointer, clicks and words are kept with the video file on this Mac, and go with it to Drafts, another folder or the Trash. Turn it off with **Keep what you pointed at and said** under **Settings → Screen Snap**.
- The local diagnostics note how long a change of display and writing down the words took. Numbers only.

## 1.28.0

- Hold to record. Hold **⌥⌘2** and your screen and voice are recorded until you let go. Tap it and the recording keeps going until you press it again, as before. **⌥⇧⌘2** works the same, with your face.
- While you hold, press **Space** to lock the recording and let go of the keys. Your hands are free, and the same keys finish it. The app you are in does not get that Space. **Esc** while you hold cancels, and asks first if there are three seconds or more to lose.
- A recording starts sooner. OpenCapture already knows what is on your screens when you press, instead of asking macOS then. On an Apple M3 Ultra the first recording after opening began in about 50 ms instead of 200, and later ones in about 37 ms instead of 54 (screen only, measured outside the app).
- A video with your face no longer waits for the camera, which could take up to 2.5 seconds. Your screen and voice are recorded at once, and your face joins when the camera is ready. If the camera never comes, the video is saved without it and says so.
- The local diagnostics note how long each recording took to start. Numbers only.

## 1.27.0

- **Talk and send** can be held. Hold **⌃⌥⌘D** or the mouse button, speak and let go: your words are pasted and Return is pressed. A short tap works as before.

## 1.26.0

- **Talk and send**, a second dictation shortcut for a mouse button: **⌃⌥⌘D**. Press it to start a hands-free dictation and press it again to paste your words and press Return.
- Return is pressed only when your words are seen to arrive in the text box you are in. Never after a copy to the clipboard, a cancelled take or a change of focus, and not in Terminal, where the words cannot be checked.
- Change the keys, or turn **Press Return after pasting** off, under **Settings → Shortcuts**. Keyboard dictation never presses Return.

## 1.25.2

- The shelf under the camera goes away as soon as the pointer leaves it. It used to wait about half a second.
- Drag a snap out of the shelf and the shelf gets out of the way while you are still dragging. It used to stay until you let go.
- The shelf opens with the snaps it already knows and reads your folders afterwards, so many snaps no longer hold it up. It drops down a little faster.
- Opened with VoiceOver, the shelf stays open until you close it with Escape, use it or click elsewhere. It used to close by itself because the pointer was not on it.

## 1.25.1

- A simpler icon: one plain shape, round with a point at its top left, without the waves of 1.24.0. It is in the Dock, the menu bar, the window and the widget.

## 1.25.0

- Old captures now clear themselves. Pictures, videos and Magic Captures that are not pinned stay for at most 7 days, the newest 50 of them. Older ones go to your Mac's Trash. Words and dictations are not touched.
- Captures from before this update leave 7 days after it, unless you pin them. Put one back from the Trash and it stays from then on.
- Change both numbers, or turn a limit off, under **Settings → Storage**. A stricter choice asks before it moves anything.
- You can now pin a Magic Capture, on its card, in its menu, on the large view and in the menu bar list.
- The **Drive** says how many it holds, and each card says how long it has left.

## 1.24.0

- A new icon: one shape that speaks and points, with a point at its top left and waves leaving it. It is in the Dock, the menu bar, the window and the widget.

## 1.23.1

- A circle in Magic Capture is round where it closes, on screen and in the saved picture. It closes as soon as you are almost back at the start, and that last part, about a twelfth of the way around, used to be a straight line.
- The number of a circle sits on the line, and is larger.
- A tall or wide picture is shown whole on its card in the Drive, instead of only its middle.
- The number of pictures in a Magic Capture is under its card in the Drive, so it no longer covers the picture.

## 1.23.0

- Record your screen with one shortcut. **⌥⌘2** records the whole display under the pointer at once, and finishes it when pressed again. **⌥⇧⌘2** does the same with your face. Both can be changed in **Settings → Shortcuts**.
- While a video records, **⇧⌘2** now takes a picture and the video goes on. It used to finish the video. The recording pill has a camera button that does the same.
- The picker shows **Picture**, **Video** and **Video + face** side by side, and opens on the one you used last. Press **P**, **V**, or **C** or **F**.
- During a hands-free Magic Capture, the record keys add a video of the display to it.

## 1.22.0

- Choose the microphone and camera on the widget. Right-click it, at any moment, and open **Microphone** or **Camera**. Both are also in the small Settings box of the widget, and in **Settings** as **Microphone to use** and **Camera to use**. **Same as Mac** is the standard choice, and your Mac's own sound input is never changed.
- Change the microphone while you dictate, and the same recording goes on with the new one. If the one you chose is unplugged, OpenCapture uses the Mac's until it is back. A video keeps the microphone and camera it started with.
- **Can't hear you** now has a **Change** button that lists your microphones. It used to open System Settings.

## 1.21.0

- Capture while you talk. A hands-free Magic Capture (hold ⌃⌥ and tap Space) is now a session: it goes on listening while you circle things, take pictures and record videos. **⌃⇧A** takes an area, **⌃⇧W** the window under the pointer and **⌃⇧S** the whole screen. Add **⌘** for a video, and press the same keys again to finish it. ⇧⌘2 works too. These keys belong to OpenCapture only while a session runs.
- See what you captured, in order, in a working space above the recording pill. Rest the pointer on one to see it large. Click to choose several, then paste them, copy them or drag them into any app, while the recording goes on. Click **captured** in the pill to fold the space away.
- Pictures and videos are saved in the Drive the moment they are made, and are part of the prompt when you finish. Cancelling, quitting or a crash keeps them. After a crash, a Magic Capture in Drafts now has its pictures too.
- Fix videos with your face in them, which could fail once they were longer than two seconds. macOS 27.2 gave up on writing the file (error -16341), and in a test on an Apple M3 Ultra that happened to about half of them.
- Fix a circle that was lost when a Magic Capture was cancelled while macOS was still taking its picture.

## 1.20.0

- OpenSpeech is now **OpenCapture**, because it does more than speech: say it, circle it, snap it or film it. Settings, history, captures, shortcuts and permissions stay as they are.
- A new icon, a pill that circles a point. It is in the Dock, the menu bar, the window and the widget.
- `Scripts/install.py` replaces OpenSpeech with OpenCapture. OpenSpeech has to be closed this once. Later versions wait for **Update ready, restart** again. <!-- developers -->

## 1.19.0

- Show **Update ready, restart** when a newer version is ready on this Mac, in the menu bar panel, at the top of the window and in the right-click menu. OpenSpeech closes, changes to the new version in one step and opens again. Quitting changes to it too. Nothing is offered while you dictate, record, film or have words that are not saved. OpenSpeech checks that the new version is complete and signed like the one you have, so permissions stay. It downloads nothing.
- Add `Scripts/install.py`, which builds and installs. When OpenSpeech is open it leaves the new version waiting for the button instead of asking you to quit. The version before is kept until the new one has started well. <!-- developers -->

## 1.18.0

- A new look for the whole app. The window is dark, with a slim row of icons on the left and quiet cards. Color shows only where something is live or waits for you. Choose **Light** or **Match Mac** next to **Appearance** in **Settings → General**.
- Add **Home**, the first page. It shows what needs you, what is happening now, what you just captured, and today by the hour. Rescue a draft, allow a missing permission or add a word you keep correcting to the dictionary from there.
- Search everything with **⌘K** or the bar at the top of the window: captures, settings, features and pages.
- The card above the Dock is small, with one button. Rest the pointer on it to open it with the picture, all the words and every action. The time stands still while the pointer is on it, also on **Moved to Trash** and **Saved in Drafts**.
- In the recording pill, the checkmark is now the last button. The x is before it, and is no longer red.
- Settings have eight parts and a search. Cleanup and keeping sound moved from General to **Words**. **Magic Capture** and **Screen Snap** have a part of their own, and all keys are together in **Shortcuts**. Every setting is still there and keeps its value.
- History shows the list and the whole dictation side by side. A click opens a dictation, and **Copy** is on the row and next to the text. A click used to copy, on the first page too. Play the sound of a dictation there if you keep it.
- Drive cards are larger, with **Copy**, **Pin** and more under the pointer.

## 1.17.0

- Every capture in the Drive has a short name. Words and Magic Captures are named from what you said. Pictures and videos are named from the largest text in them, read on your Mac, and are called **Picture** or **Video** with the time when there is none. Names show on the card, on the large view and in the menu bar list, and search finds them.
- Rename any capture with **Rename…**. Your name always wins, and leaving it empty brings the automatic name back. Files are never renamed or moved, so links you gave an agent go on working.

## 1.16.0

- Show your face in screen videos. Choose **Video** in the Snap picker and turn the camera on, or use **Show my face in videos** in Settings. You appear in a round bubble that you can drag, in area, window and whole screen videos. It is off until you turn it on, and the camera runs only while such a video is set up or recorded. If the camera is missing, refused, busy or unplugged, the screen is still recorded and OpenSpeech says so.

## 1.15.0

- Choose where screen pictures and videos are saved, under **Settings → Shortcuts**. Videos can have a folder of their own. The standard folder is still `~/Recordings/Snaps`. Changing it moves, copies and deletes nothing, and snaps in folders you chose before stay listed.
- In a folder you choose, OpenSpeech lists, counts and tosses only the files it saved there.
- When a chosen folder is missing or cannot be written, save to `~/Recordings/Snaps` and say so. Videos are recorded there first and then moved, so a drive that goes away cannot take one.

## 1.14.0

- Warn while you are recording when the microphone hears nothing. The widget says **Can't hear you** with the microphone's name and a **Sound Settings** button, 4 seconds after you start or 15 seconds after the sound stops. Recording goes on, and the warning goes away when sound comes in. You used to find out only after you had finished.

## 1.13.0

- Ask **Save this?** when a recording of three seconds or more is cancelled, with **Keep going**, **Save draft** and **Discard**. Without an answer it is saved as a draft after five seconds. It used to be deleted. Cancelling a screen video asks the same.
- Add **Drafts**, for recordings that were cancelled, had no words, could not be transcribed, or were cut off by a quit or a crash. Play one to see what it was, then turn it into words or a prompt, or save the video. Drafts appear in the menu bar tray and the window only when there are any, stay on this Mac, and are deleted after seven days.
- Add the **Drive**, a page with everything you said, circled, snapped and filmed. Search it, show one kind, see anything large, play it, copy it, drag it out or delete it. It shows how much space each kind takes, and it all stays on this Mac.
- Keep every Magic Capture, with its words and pictures, until you delete it. The pictures used to be deleted after 24 hours and the prompt was gone when OpenSpeech quit. **Keep Magic Captures in the Drive** in Settings turns this off.
- Deleting a dictation also deletes the Magic Capture it belongs to.
- Add a **Features** page that explains everything OpenSpeech can do, with search. The question mark next to a page title opens the right entry. `FEATURES.md` is made from the same text.
- Record a demo of any feature with one click. It films the whole screen with the widget in it, and the clip stays on this Mac until you share it.
- Recordings of two to three seconds are now dropped at once when cancelled. They used to have the countdown too.

## 1.12.0

- Open the menu bar tray on the last thing you captured, with words, pictures, videos and prompts in one list, newest first. One click shows only one kind or only pinned snaps, and **Clear filter** shows everything again. Click anything to copy it.
- Show tooltips in the widget, the menu bar tray, the camera shelf and the snap picker. macOS hides an app's own tooltips while another app is in front, so they never appeared there.

## 1.11.0

- Add a **feedback** circle next to the widget. Rest the pointer on the widget, choose the light bulb, and type or say an idea or a problem. Notes go to the Feedback page and stay on this Mac.
- Add `Scripts/feedback.py`, which prints only your feedback notes, so a coding agent can work from them. <!-- developers -->

## 1.10.0

- Add **Screen Snap**. Press **⇧⌘2**, then drag an area, click a window or press Return for the whole screen, as a picture or a video. Snaps are saved as ordinary files in `~/Recordings/Snaps`, copied, and shown in the widget with Copy, Path, Pin and Toss. Toss moves a file to the Trash and can be undone.
- Rename agent mode to **Magic Capture**.
- Magic Capture now pastes as soon as you let go. The prompt still opens above the Dock when there is no text box, when no words were heard, when circles could not be pictured, during setup, or when **Paste when I let go** is off.
- Show the widget as icons for Speech, Magic Capture, Snap and Settings, with one recording pill and one result card for all three.
- Keep pinned and recent snaps under the camera, and open a tray of snaps, words and prompts from the menu bar icon. Right-click opens the plain menu.
- Keep a prompt that was waiting when the next one is pasted. It used to be replaced.
- Start recording as soon as a paste is done when you are already holding the keys. That hold used to be ignored.
- Open the prompt, and say so, when macOS gave no picture for a circle.
- Stop waiting when macOS never answers a request for a picture. A Magic Capture prompt could hang on it before.

## 1.9.2

- Show the recording as soon as you start one while a prompt is open, and keep that prompt folded afterwards. It used to open again by itself.
- Show only your words in a waiting prompt, without `[image 1]` in the text. The pictures keep their numbers, and their places in the sentence are added when you paste.
- Paste only the pictures, or their links, when you said nothing.

## 1.9.1

- Fix a freeze when a recording started while macOS was switching microphones, for example as Bluetooth hearing devices or headphones connected. The microphone now opens in the background. If it does not respond within 4 seconds, OpenSpeech says so and the next recording works.
- Start every agent prompt fresh. Holding the agent keys again used to add to the waiting prompt, so old pictures piled up and numbers kept counting. **Previous** brings back a prompt you had not pasted.
- Say when no words were heard, and name the microphone in use. Agent mode used to keep the pictures and stay silent about the missing words.
- Ignore very small pointer wiggles in agent mode.

## 1.9.0

- Add **agent mode**. Hold ⌃⌥ (or ⌥⌘ if you dictate with ⌃⌥), talk, and circle things on screen. Each circle becomes a numbered picture placed next to the words you were saying. The words and pictures wait above the Dock, where you can edit them, until **⌃⌘V** pastes them into an AI agent. Pictures are saved in a private folder on this Mac for up to 24 hours.
- Add a short first-launch setup: allow two permissions, try dictating, try agent mode. If you already use OpenSpeech, you see only the last step, once. **Settings → General → Show me how it works** replays it.
- ⌃⌘V pastes the waiting prompt when there is one. Otherwise it pastes the last transcript, as before.

## 1.8.3

- Stop **Keep this recording** from restarting the countdown. When transcription failed, Keep retried the same audio, failed again and started a new countdown, so the button seemed to do nothing. A failed retry now ends the take with a clear message. A take with no speech in it skips the countdown and says **No speech heard**.

## 1.8.2

- Keep the widget above the Dock when you use more than one display. It could sit behind the Dock after the Dock moved to another display, because macOS kept reporting the old position. The widget now follows the Dock's real position.

## 1.8.1

- Press the dictation shortcut during the Cancelling countdown to drop that take at once and start a new recording. It no longer keeps the cancelled take.
- Fix Paste Back and insertion in Chrome fields that accept text from Accessibility but show nothing. When the field is left untouched, OpenSpeech now pastes the text instead.

## 1.8.0

- Copy a recent dictation from the menu bar. The last three are listed under Paste Back: click one to copy it, rest the pointer on it to read all of it, or choose **See History…**.
- Copy from the app. On Dictation and History, click a dictation to copy it. Resting the pointer on one expands it, and **See more** opens its details.

## 1.7.1

- Keep shortcuts working after an update. Builds are now signed with one stable local identity, so macOS keeps the Accessibility and Microphone approvals. Moving to this version from an earlier one needs approval one last time.
- Make Enable work when System Settings already shows OpenSpeech as on. The app clears its own outdated approval before asking again.
- Send Keyboard to Accessibility when that is the missing permission, instead of an Input Monitoring list without OpenSpeech in it.

## 1.7.0

- Add **Transform** to the hands-free recording widget. It stops the take, opens a small box for what to do with it ("make this an email", "bullet points", "translate to Hebrew"), and Return inserts the result. Return on an empty box inserts the take as usual.
- Add the Reshape AI node, which runs on a local model with no network access. It uses Gemma 4 E4B when downloaded (Settings, 4.2 GB), otherwise Qwen3.5 4B or 2B. The model loads only while a take is being transformed.

## 1.6.10

- Use far less CPU while recording: about 3% of one core instead of about 117% in our release-build test on an M3 Ultra. The widget waveform looks the same but no longer redraws the whole app.
- Redraw less while idle.
- Average the CPU meter over a full minute from the start, so loading the models at launch does not show red.

## 1.6.9

- Keep recording when a Bluetooth microphone changes mode or another audio device disconnects. The app reconnects to the current microphone and continues the same take.
- Press the dictation shortcut during the Cancelling countdown to finish and insert the take.

## 1.6.8

- Show memory and CPU meters at the bottom of the menu bar menu. They cover OpenSpeech and its cleanup model, and turn orange and then red when usage passes set limits.

## 1.6.7

- Keep Space to lock, Escape and Paste Back working while another app has Secure Input on, such as a password prompt left open in Terminal.
- Show a five-second Cancelling countdown with a Keep this recording button before a take is discarded. It covers the red ×, Escape, microphone interruptions and failed transcriptions. Takes under two seconds are still discarded at once.

## 1.6.6

- Insert at the focused field and cursor when transcription and cleanup finish, including after moving the cursor, changing pages or switching apps during dictation.
- Retry briefly when a focused editor is temporarily unavailable, and use native Paste for editable controls that cannot report a usable accessibility selection.
- Keep Undo bound to the field that actually received the transcript.

## 1.6.5

- Let Space, Return and other ordinary typing keys pass through while recording, paused or processing. Escape remains the sole unmodified control key; Pause and Resume use the widget by default. Remove older unmodified shortcuts on upgrade.
- Insert at the updated caret in the original focused editor after typing during dictation. Undo preserves the manually typed text.

## 1.6.4

- Use native Paste in Terminal and web-style editors whose accessibility values change or are unavailable. Keep delivery bound to the original focused application, window and editor.
- Report when Paste has been sent but the editor cannot confirm its result. Keep the transcript available on the clipboard in that case.

## 1.6.3

- Add a red cancel button to the recording, paused, and processing widget. Escape cancels an active dictation even when a custom cancel shortcut is configured.
- Keep the original dictation field through transient app activation changes and verify the saved field immediately before insertion.

## 1.6.2

- Restore Command-Q to quit OpenSpeech when its window is active.
- Detect disabled or invalid global keyboard listeners, clean them up, and reconnect when Accessibility is available.
- Release keyboard listeners when access is revoked or the app quits.
