# OpenCapture features

Everything OpenCapture can do, and how. The same list is in the app under **Features**, with your own shortcuts in it. The keys below are the ones OpenCapture starts with.

This file is made from `Sources/Studio/FeatureCatalog.swift`. Change the text there. [AGENTS.md](AGENTS.md#build-and-test) has the command that writes it again.

## Contents

**Speak**

- [Speak, and your words are pasted](#dictate)
- [Talk without holding any keys](#hands-free)
- [Talk and send with one button](#talk-and-send)
- [Tap once instead of holding](#tap-to-toggle)
- [Pause, then carry on](#pause)
- [Stop an accidental cancel](#save-this)
- [Know when the microphone is silent](#quiet-microphone)
- [Choose the microphone and camera](#choose-microphone)
- [Say punctuation and new lines](#spoken-commands)
- [Turn speech into an email or list](#transform)
- [Choose how much gets cleaned up](#writing-modes)
- [Write differently in each app](#app-profiles)
- [Teach it names and terms](#dictionary)

**Highlight**

- [Circle things while you record](#circle-things)
- [Show an AI what you mean](#magic-capture)
- [Take pictures and videos while you talk](#capture-session)
- [Edit a prompt before you paste](#edit-prompt)
- [Get your last prompt back](#bring-back)

**Screen Snap**

- [Take a picture of your screen](#snap-picture)
- [Record your screen with one shortcut](#snap-record)
- [Record just an area or a window](#record-area)
- [See that your screen is recorded](#record-glow)
- [Add your screen while you talk](#add-screen)
- [Two taps take a picture](#tap-picture)
- [Take a picture while you record](#snap-during-video)
- [See what is being recorded](#snap-preview)
- [Read what you said in a video](#snap-said)
- [Film your screen with your voice](#snap-video)
- [Choose where snaps are saved](#snap-folder)
- [Show your face in a video](#snap-face)
- [Paste every snap by itself](#snap-paste)

**After you capture**

- [Catch words that had no text box](#result-card)
- [Change your words after speaking](#add-words)
- [Ask something about a snap](#snap-prompt)
- [Copy, pin or toss a snap](#snap-actions)
- [Paste the last thing again](#paste-back)
- [Take back the last paste](#undo-paste)

**Find it again**

- [Find anything in your Drive](#drive)
- [Old captures clear themselves](#clearing)
- [Every capture has a name](#capture-names)
- [See everything you captured](#tray)
- [Show only one kind of capture](#tray-filters)
- [Capture Shelf](#camera-shelf)
- [Rescue a lost recording](#drafts)
- [Search everything you said](#history)
- [Correct, approve and export dictations](#corrections)
- [Keep the sound of your dictations](#retained-audio)

**OpenCapture**

- [See your day at a glance](#home)
- [Search everything from one place](#search)
- [Start anything from the widget](#widget)
- [Choose your own keys](#shortcuts)
- [Change settings from the widget](#quick-settings)
- [Find every setting](#settings)
- [Pick the model that edits](#models)
- [Take the guided tour again](#setup)
- [Leave an idea or a problem](#feedback)
- [See and delete what is stored](#storage)
- [Update with one click](#update)
- [See what is new](#whats-new)
- [See memory and processor use](#usage)
- [Look up any feature](#features)
- [Record a demo of a feature](#demos)

## Speak

<a id="dictate"></a>
### Speak, and your words are pasted

Click in a text box in any app. Hold ⌥⌘, speak, and let go. Your words are pasted at the cursor.

- The words go to the text box you are in when they are ready, so you can move on while you speak.
- You can type with the other hand. Ordinary keys still work while it records.
- Speak again right away. The next recording starts while the last words are still on their way, and they arrive in order.
- Your voice becomes text on this Mac. No account and no internet needed.

*Since 1.6 or earlier*

<a id="hands-free"></a>
### Talk without holding any keys

Press ⌥⌘Space, or rest the pointer on the widget above the Dock and click **Speech**. Let go and keep talking. To finish, press ⌥⌘ again or click the checkmark.

- You can also press ⌥⌘Space in the middle of a hold.
- The checkmark, **Pause** and the wand appear in the widget only when you are hands-free.

*Since 1.6 or earlier*

<a id="talk-and-send"></a>
### Talk and send with one button

Hold ⌃⌥⌘D, speak, and let go. Or tap it, speak, and tap it again. Your words are pasted and Return is pressed, so a message goes off in one go.

- Use a mouse button itself: in **Settings → Shortcuts**, click **Talk and send button** and press it. Hold it to talk, or click it to start and again to finish.
- Mouse software can also press ⌃⌥⌘D for you. Some software only taps the keys, so holding does not work that way.
- Return is pressed only when OpenCapture sees your words arrive in the text box. In Terminal and other places it cannot check, the words are pasted and Return is yours.
- Finish with the checkmark or the dictation keys and nothing is sent.
- Turn **Press Return after pasting** off, or choose other keys, in **Settings → Shortcuts**.

*New in 1.26.0*

<a id="tap-to-toggle"></a>
### Tap once instead of holding

Open **Settings → Shortcuts** and set **Activation** to **Tap to toggle**. Then tap ⌥⌘ to start and tap it again to finish.

- **Hold to talk** is the usual setting.

*Since 1.6 or earlier*

<a id="pause"></a>
### Pause, then carry on

While you record hands-free, click **Pause** in the widget. Click **Resume** to carry on in the same recording.

- Want a key for it? Choose one next to **Pause / resume** in **Settings → Shortcuts**.
- If the screen is on too, it rests as well and comes back when you resume.
- A video that began with **Screen** cannot be paused.

*Since 1.6 or earlier*

<a id="save-this"></a>
### Stop an accidental cancel

Press Esc or click the x on a recording of 3 seconds or more, and OpenCapture asks **Save this?** Choose **Keep going**, **Save draft** or **Discard**.

- If you do nothing for 5 seconds, it is saved as a draft.
- Cancelling a screen video with its x asks the same.
- Shorter recordings are dropped at once.
- Starting a new recording also saves the old one as a draft.

*New in 1.13.0*

<a id="quiet-microphone"></a>
### Know when the microphone is silent

If the microphone hears nothing for 4 seconds after you start, the widget says **Can't hear you** with the microphone's name. Click **Change** to choose another one.

- Recording goes on, and the warning goes away when sound comes in.
- If the sound stops later in a recording, it warns after 15 seconds. Pauses to think are left alone.

*New in 1.14.0*

<a id="choose-microphone"></a>
### Choose the microphone and camera

Right-click the widget and open **Microphone** or **Camera**. Pick one, or **Same as Mac** to use what your Mac uses.

- It works while you dictate. The same recording goes on with the new microphone.
- The choice is only for OpenCapture. Your Mac's sound input stays as it is.
- If the one you chose is unplugged, the Mac's is used until it is back.
- A video keeps the microphone it started with. The camera can be changed while it records, with the arrow beside your face button.
- Both are also in the small settings of the widget, and in **Settings → General** and **Settings → Screen Snap**.

*New in 1.22.0*

<a id="spoken-commands"></a>
### Say punctuation and new lines

Say the mark or the break as you talk. **Hello comma world period** becomes **Hello, world.** Say **new line**, **new paragraph** or **bullet point** to lay out the text.

- Marks: comma, period, full stop, question mark, exclamation mark, colon.
- Say **quote** before and after a phrase to put it in quotation marks.
- Say **scratch that** to drop the phrase you just said.
- Commands are in English and work in every writing mode.

*Since 1.6 or earlier*

<a id="transform"></a>
### Turn speech into an email or list

While you record hands-free, click the wand, **Add a prompt**. Type what to do with your words, such as **make this a short email**, and press Return. The result is inserted.

- Press Return on an empty box to insert your words as usual.
- It needs a Gemma or Qwen model from **Settings → Models**. The model runs on this Mac.
- **History** keeps what you said and the result. Check names, numbers and translations.

*New in 1.7.0*

<a id="writing-modes"></a>
### Choose how much gets cleaned up

Open **Settings → Words** and choose **Verbatim**, **Light** or **Polished** next to **Cleanup**.

- **Verbatim** keeps your words and only applies spoken commands and your dictionary.
- **Light** removes filler words and stutters and makes small corrections. It is the usual setting.
- **Polished** also smooths grammar and flow. Check names and numbers.

*Since 1.6 or earlier*

<a id="app-profiles"></a>
### Write differently in each app

Open **Settings → Profiles** and turn on **Apply formatting by destination app**. Click **Choose application…**, pick a style, and click **Save**.

- Styles: General, Email, Messaging, Coding, Notes and AI prompts.
- Mail, Messages, Notes and Xcode already have one.
- Styles need **Light** or **Polished**.

*Since 1.6 or earlier*

<a id="dictionary"></a>
### Teach it names and terms

Open **Dictionary**. Type how you say it, then how it should be written, and click **Add entry**.

- It also works as a shortcut. Say a short phrase to write a long one, such as a web address.
- When you make the same correction twice in **History**, it is suggested here. Click **Accept** to add it.

*Since 1.6 or earlier*

## Highlight

<a id="circle-things"></a>
### Circle things while you record

Record with ⌥⌘ or ⌥⌘2. While you do, hold ⇧ and draw a circle around something with the pointer. No clicking. Let go of ⇧ and the line is gone.

- The circle beside the widget does it without holding a key. At rest, one click starts hands-free **Speech** with highlighting on, and a small line over the pill says to draw a circle until you do. During a recording it switches highlighting on or off. It is off again when the recording ends.
- In **Command Mode**, hold ⌃⇧Space to speak. For hands-free use, tap Return while holding it. If you assign a shortcut like ⌃⇧⌘ in **Settings → Shortcuts**, tap Space while holding it instead. Tap the shortcut again to finish. You can also click the circle to start and finish.
- A streaming add-on can act while you speak. Other Command Mode add-ons wait until you finish. Esc stops pending work. It cannot undo completed actions. Listening stops after one minute.
- In T3 Code, automatic paste, Paste Back and saved prompts send the words first and all pictures and videos together. **Paste all** also sends files together.
- With a continuous jobs add-on, a click on the circle at rest, or ⌃⇧Space, turns taking jobs on: it listens until you turn it off, tells the add-on your words while you say them, and hands each sentence over when you pause. Holding ⇧ still highlights.
- A green line follows the pointer, so you see what you draw. Come back near the start and the circle closes by itself. Circles, ovals and boxes count, however sloppy. A zigzag, an arrow or a wedge does not.
- Circle the same thing again and it stays one picture, with its number at both places in your words. If the screen there has changed, or you circle something small inside a large circle, that is a new picture.
- In a dictation each circle gets a number and becomes a picture next to the words you were saying. In a video of the screen the line is in the video. A video of one window cannot have it.
- ⇧ types nothing and keeps its own job in the app you are in: a capital letter or an arrow with it down goes there and draws nothing. A click or a scroll goes there too, and you can go on circling. Dragging draws nothing. Choose another key next to **Highlight** in **Settings → Shortcuts**.
- A note under the pointer reminds you of the key. Turn it off with **Show the key under the pointer** in **Settings → Highlight**.
- While you record, a small sound wave sits under the pointer and moves with your voice, with a red dot before it while a video records. It is never in a video or a picture. Turn it off with **Show the sound wave under the pointer** in **Settings → Highlight**.
- Pictures need **Screen Recording**. Without it, your words are still kept.

*New in 1.31.0*

<a id="magic-capture"></a>
### Show an AI what you mean

Click in the text box of an AI app. Hold ⌥⌘ and talk. Hold ⇧ as well and circle what you mean. Let go, and your words and pictures are pasted.

- The Claude, ChatGPT, Codex, T3 Code and Slack apps get your words with numbers for the pictures, then the pictures. A terminal gets the paths of the files.
- Browsers and other apps get your words, a link to each file and then the pictures. Code editors get the words and links only.
- Rather have links? Choose **Links** next to **Pictures arrive as** in **Settings → Highlight**.
- You can decide halfway. What you said before the first circle is in the prompt too.
- Circle nothing and it is an ordinary dictation, also when highlighting was on.
- Turn off **Paste when I let go** in **Settings → Highlight** to check each prompt first.
- Each prompt is kept in the **Drive** as a Magic Capture, with its pictures. Old ones that are not pinned go to the Trash.

*New in 1.9.0*

<a id="capture-session"></a>
### Take pictures and videos while you talk

Click the circle beside the widget: it turns green and hands-free **Speech** starts. Keep talking. Press ⌃⇧A for an area, ⌃⇧W for the window under the pointer or ⌃⇧S for the whole screen. Add ⌘ for a video. When you finish, it is all one prompt.

- In any hands-free dictation the same keys work from the start.
- What you capture is a small stack beside the recording pill. Click it for all of it, where the live preview is. Click it again, or anywhere else, to close it.
- Click to choose several, then **Paste**, **Copy** or drag them into any app. Recording goes on.
- **Delete all**, or **Delete 2** with two chosen, moves them to the Trash. **Undo** over the pill brings them back.
- To finish a video and go on talking, press its ⌃⇧ keys again or click the open eyes that are lit in the pill. ⌥⌘2 ends the whole recording.
- Pictures and videos are saved in the **Drive** at once, also if you cancel.

*New in 1.21.0*

<a id="edit-prompt"></a>
### Edit a prompt before you paste

After you circled something hands-free, click the wand to finish and open the prompt above the Dock. Change the words or remove a picture. Then click a text box and press ⌃⌘V.

- It also opens by itself when there is no text box, when no words were heard, or when a circle has no picture.
- Fold it away and it waits. The widget shows a small tray, and ⌃⌘V still pastes it.
- **Copy** puts the words and a link to each picture on the clipboard. **Clear** throws a prompt away that you have not pasted or copied.

*New in 1.9.0*

<a id="bring-back"></a>
### Get your last prompt back

After a prompt is pasted, click **Bring back** on its card. Later, find it in the **Drive** or the menu bar and choose **Bring back**. It opens again, ready to edit or paste.

- **Previous** on an open prompt shows the one you had before it.
- Every prompt you made is in the **Drive**, also after OpenCapture quits.

*New in 1.9.1*

## Screen Snap

<a id="snap-picture"></a>
### Take a picture of your screen

Press ⇧⌘2. Drag an area, click a window, or press Return for the whole screen. The picture is saved and copied.

- Press Esc to give up.
- The widget and the picker are never in the picture.
- **Take a Picture…** in the menu bar opens the same picker.
- Snaps are ordinary files in **Recordings/Snaps** in your home folder, or in a folder you choose. Old ones that are not pinned go to the Trash.
- It needs **Screen Recording** permission.

*New in 1.10.0*

<a id="snap-record"></a>
### Record your screen with one shortcut

Hold ⌥⌘2 and the display under the pointer is recorded until you let go. Or tap it, and press ⌥⌘2 again to finish.

- Drag to make it just an area, or click a window, in the first 3 seconds.
- While you hold, press Space to lock the recording. Let go and use your hands, then press ⌥⌘2 to finish.
- Esc while you hold cancels it. After 3 seconds it asks first.
- ⌥⇧⌘2 works the same and always adds your face for that video. ⌥⌘2 and Video in the picker follow **Show my face in videos** in **Settings → Screen Snap**.
- Move the pointer to another display and rest it there, and the same video goes on with that display.
- Either of the two finishes a video that runs, however it was started.
- Or click **Screen** in the widget, the menu bar or on **Home**.
- While you speak, ⌥⌘2 adds the screen to what you are saying. Pressed again, it finishes it all.
- Change both under **Settings → Shortcuts**.

*New in 1.23.0*

<a id="record-area"></a>
### Record just an area or a window

Start with ⌥⌘2 or **Screen**. The whole screen records at once. In the first 3 seconds, drag to make it just that area, or click a window to make it just that window.

- Do nothing and the whole screen goes on. Esc or any other key does the same, and still reaches your app.
- It works while you hold ⌥⌘2, with ⌥⇧⌘2, and when you add the screen while you talk.
- You get one file in the shape of what you chose, without the rest of your screen. Your voice is in it from the start.
- Click the **×** on the top edge of the area or window to change it. Drag a new area or click a window. Esc brings back your previous selection.
- While you choose again, the screen goes dark in the video. Your camera and voice keep going in the same file.

*New in 1.38.0*

<a id="record-glow"></a>
### See that your screen is recorded

While the screen is recorded, a soft red glow runs around what is in the video: the display, the area or the window.

- It moves along with the window, and to another display when the video does.
- It is dim while the recording is paused, and gone as soon as the screen stops.
- It is never in a video or a picture, and clicks go through it.
- Turn it off with **Glow around what is recorded** in **Settings → Screen Snap**.

*New in 1.38.0*

<a id="add-screen"></a>
### Add your screen while you talk

While you speak, click the closed eyes in the recording pill or press ⌥⌘2. They open, and the display under the pointer is recorded too. Click the eyes again and the screen stops, while your voice goes on. ⌥⌘2 then ends the whole recording.

- As often as you like, in one recording. Your voice has no gaps.
- While the screen is recorded, ⌥⌘2 finishes your voice and the screen together, as the checkmark does. A line under the pill says which keys end it.
- The left of the pill shows what is being recorded now: your voice, or your voice and the screen.
- It works for a recording that began with **Screen** too, when **Record my voice in videos** is on.
- When you finish it is one prompt: your words in order, with a mark where each video began. The videos are in the **Drive** too.
- If the screen cannot be recorded, your voice goes on.

*New in 1.33.0*

<a id="tap-picture"></a>
### Two taps take a picture

While you record anything, tap ⇧ twice quickly. A picture of the display under the pointer is taken.

- In a dictation the picture joins your words. In a video it is saved and the video goes on.
- The picture button in the recording pill does the same.
- A capital letter, or a click or an arrow with ⇧ down, never takes one.
- Holding ⇧ still highlights.
- A picture or video key pressed while your last words are still being written runs as soon as they are done.

*New in 1.37.0*

<a id="snap-during-video"></a>
### Take a picture while you record

While a video records, press ⇧⌘2 or click the picture button in the pill. A picture of the display under the pointer is saved, and the video goes on.

- Tapping ⇧ twice takes one too.
- Take as many as you like. Each one is an ordinary snap.
- **Picture saved** shows over the pill.

*New in 1.23.0*

<a id="snap-preview"></a>
### See what is being recorded

While a video records, the top of a live picture looks out over the pill. Rest the pointer on it or on the pill, or click it, and it grows. Leave, and it goes back.

- Click the grown picture, or press ⌃⌥⌘2, to pin it open. Do it again to let it go back.
- Next time it is as you left it.
- While only its top shows, it is redrawn less often. It is never in the video.

*New in 1.29.0*

<a id="snap-said"></a>
### Read what you said in a video

Your words are written down on this Mac just after a video is saved. They are on its card above the Dock, and under the video in the Drive.

- **Copy words** copies the text. **With times and pointer** adds when you said each line, on which display your pointer was and where, for an agent that cannot watch the video.
- Search in the Drive finds a video by what you said in it.
- The words, the pointer and your clicks are kept with the video file and are gone when it is. Never which keys you pressed.
- Words need **Record my voice in videos**. During a dictation they are in the prompt already.
- Turn it off with **Keep what you pointed at and said** in **Settings → Screen Snap**.

*New in 1.29.0*

<a id="snap-video"></a>
### Film your screen with your voice

Press ⌥⌘2 or click **Screen**, and talk. Your screen and your voice are in one video. Press ⌥⌘2 again or click the checkmark to finish.

- Turn your voice off with **Record my voice in videos** in **Settings → Screen Snap**.
- Drag in the first 3 seconds for just an area, or click a window.
- The wand finishes the video and lets you add a prompt to it.
- The menu bar icon finishes the video too.

*New in 1.10.0*

<a id="snap-folder"></a>
### Choose where snaps are saved

Under **Settings → Screen Snap**, press **Change…** to pick a folder for pictures, and another for videos if you want them apart.

- **Reset** goes back. The standard folder is **Recordings/Snaps** in your home folder.
- Changing folders moves and deletes nothing, and snaps in folders you chose before stay listed.
- In a folder you choose, only files OpenCapture saved there are listed, counted or tossed.
- If the folder is missing, such as on an unplugged drive, the snap goes to the standard folder and you are told.

*New in 1.15.0*

<a id="snap-face"></a>
### Show your face in a video

Press ⌥⇧⌘2 and the screen records with your face in a round bubble. Drag it where you want it, also while recording.

- **Show my face in videos** in **Settings → Screen Snap** is the saved camera choice for ⌥⌘2 and Video in the ⇧⌘2 picker.
- While the screen records, click the person button in the pill to show your live face in the bottom right corner, or where you left it. Click again to hide it. The video goes on.
- The small arrow beside it picks the camera. It takes the one you chose, else the Mac's, else any that is connected.
- ⌥⇧⌘2 is always with your face and leaves the saved camera choice alone. The next video follows that choice.
- It works for an area, a window and the whole screen. In a window video the bubble sits inside the window.
- The camera is on only while your face is set up or in a video, and you are mirrored, as on screen.
- Without a camera, or with it unplugged or not allowed, the screen is still recorded and OpenCapture says so.
- It needs **Camera** permission, asked when you first turn it on. The picture stays on this Mac.

*New in 1.16.0*

<a id="snap-paste"></a>
### Paste every snap by itself

Open **Settings → Screen Snap** and set **Paste a snap by itself** to **Snap** or **Path**. The next snap goes straight to your cursor.

- **Snap** pastes the picture or video. **Path** pastes where the file is.
- Terminals always get the path.
- It starts **Off**, so a snap is only copied. One that is pasted does not stay on the clipboard.

*New in 1.10.0*

## After you capture

<a id="result-card"></a>
### Catch words that had no text box

When there is nowhere to paste, your words are copied and shown on a card above the Dock. Paste them yourself, or click a text box and press ⌃⌘V.

- The card is small and closes after a few seconds. Rest the pointer on it to read everything and keep it open.
- Words that were pasted are not copied, so what you had on the clipboard stays there.
- **Copy** copies the words again. They are also in **History**.

*Since 1.6 or earlier*

<a id="add-words"></a>
### Change your words after speaking

Rest the pointer on the card that shows your words and click **Add a prompt**. Type what to change, such as **shorter**, and press Return. The new words are copied.

- It needs a Gemma or Qwen model from **Settings → Models**.
- Press Esc while it works to stop. Your words stay as they were.
- If the change does not work, your words stay as they were.

*New in 1.10.0*

<a id="snap-prompt"></a>
### Ask something about a snap

Rest the pointer on the card of a new snap and click **Add a prompt**. Type your question and press Return. Your words and the snap are pasted together.

- With no text box, it waits above the Dock. Click one and press ⌃⌘V.
- Clearing the prompt never deletes the snap.

*New in 1.10.0*

<a id="snap-actions"></a>
### Copy, pin or toss a snap

Rest the pointer on the card of a new snap. It opens with **Copy** and icons for **Path**, **Pin** and **Toss**. Snaps under the camera and in the menu bar have the same four.

- **Copy** copies the picture or video. **Path** copies where the file is.
- **Pin** keeps a snap easy to find, and it is never cleared.
- **Toss** moves it to the Trash. Click **Undo** to bring it back.
- Rest the pointer on the picture in the card to see it large, or drag it into another app.

*New in 1.10.0*

<a id="paste-back"></a>
### Paste the last thing again

Click in a text box and press ⌃⌘V. Paste your last capture again, including its pictures and videos.

- A prompt with pictures that is waiting is pasted first.
- A screen video in a speech capture goes with its words to destinations that accept files.
- If you corrected the words in **History**, you get the corrected ones.
- **Paste Back** is also in the menu bar.

*Since 1.6 or earlier*

<a id="undo-paste"></a>
### Take back the last paste

Right-click the widget or the menu bar icon and choose **Undo Last Paste**. The words are taken out and what was there before comes back.

- It is there for 5 seconds after a paste. Change that with **Time to undo** in **Settings → General**.
- It only undoes when the text box is still as OpenCapture left it.
- It takes back dictated words. After a prompt with pictures, use the app's own undo.
- Some apps cannot confirm a paste. There, use the app's own undo.

*Since 1.6 or earlier*

## Find it again

<a id="drive"></a>
### Find anything in your Drive

Open **Drive** in the OpenCapture window. Everything you said, circled, snapped and filmed is there, newest first. Search, or choose **Words**, **Magic Captures**, **Pictures**, **Videos** or **Pinned**. Click one to see it large.

- Search by name, by what was said, the app, the kind or the day, such as **video December 27**.
- Copy it, play it, show it in Finder, or drag it into another app. **Bring back** holds a Magic Capture again.
- Rest the pointer on a card for **Copy**, **Pin** and more. The size at the top is everything together, and **Show in Finder** has it for each kind.
- Everything stays on this Mac. Words are kept until you delete them.
- Pictures, videos and Magic Captures that are not pinned go to the Trash after a while. Each card says how long it has.
- Turn off **Keep Magic Captures in the Drive** in **Settings → Highlight** to delete their pictures after 24 hours.

*New in 1.13.0*

<a id="clearing"></a>
### Old captures clear themselves

Pictures, videos and Magic Captures that are not pinned stay for at most 7 days, the newest 50 of them. Older ones go to the Trash. Change both numbers under **Keep the newest** and **For at most** in **Settings → Storage**.

- **Pin** one in the **Drive** to keep it for good. Words and dictations are not cleared.
- Put one back from the Trash and it stays from then on.
- Captures from before this arrived stay for another 7 days.
- Only files OpenCapture made are cleared. One you renamed in Finder stays.
- Something in use stays, such as a picture in a Magic Capture or a draft.

*New in 1.25.0*

<a id="capture-names"></a>
### Every capture has a name

Open **Drive**. Each card has a short name. Words and Magic Captures are named from what you said, pictures and videos from the largest text in them. To choose your own, right-click a card and choose **Rename…**, or open it and click the pencil.

- Your name always wins. Leave it empty to get the automatic one back.
- Text in pictures is read on this Mac, one at a time, and never while you are recording.
- A picture or video with no text to read is called **Picture** or **Video** with the time.
- Files are never renamed or moved, so links you gave an agent go on working.
- Search finds names.

*New in 1.17.0*

<a id="tray"></a>
### See everything you captured

Click the OpenCapture icon in the menu bar. Choose a recording by date and time, newest first. See all its words, pictures and videos together.

- **Copy last prompt** copies your latest dictation or prompt. **Copy entire prompt with photos** includes numbered file links.
- Choose **Paste** to send pictures where supported. Hover or use the keyboard to copy a single item.
- Drag a snap from the list into another app.
- **Open the Drive…** shows the same things large, with a search.
- Right-click the icon for a plain menu with your last three dictations.
- Hide or show the icon with **Show menu bar icon** in **Settings → General**.

*New in 1.10.0*

<a id="tray-filters"></a>
### Show only one kind of capture

Click the menu bar icon, then **Words**, **Pictures**, **Videos**, **Prompts** or **Pinned**. Click **Clear filter** to see everything again.

- The list always opens with everything in it.

*New in 1.12.0*

<a id="camera-shelf"></a>
### Capture Shelf

Rest the pointer on the camera at the top of your screen. Pinned and recent snaps drop down. Drag one into any app.

- The number of captures shows at the top: a small pill on a display without a camera housing, or just under the camera. With nothing on the shelf there is no number.
- Captures show their age and time, newest first. Pins sit in a smaller row above. Hover or click a capture to see its transcript and attachments below. Drag the top thumbnail for the transcript and files together, or drag one attachment below.
- **Remove Attachment** takes one item off the shelf. **Clear Capture** clears the selected recording or standalone snap. **Clear Shelf** clears across recordings. Clearing keeps pinned snaps and the attachments of pinned prompts.
- Your files and saved prompts stay intact. **Undo** puts items back on the shelf. **Toss** moves a file to the Trash.
- A video plays when the pointer rests on it, with buttons to mute it and open it large. It is silent while you record. With Reduce Motion, click **Play**.
- After a recording that saved two or more captures, a small space over the pill says how many, with **Delete** and **Keep**. Doing nothing keeps them, and **Undo** brings deleted ones back.
- After other recordings that captured something, it drops down by itself and shows what was saved. **Last recording** and **All** switch between the two. Turn that off with **Drop the shelf after a recording** in **Settings → Screen Snap**.
- It also opens while you record.
- Turn it off with **Show snaps under the camera** in **Settings → Screen Snap**.

*New in 1.10.0*

<a id="drafts"></a>
### Rescue a lost recording

Open **Drafts** in the menu bar tray or in the OpenCapture window. Play the recording and see its picture or sound. Then choose **Turn into words**, **Turn into a prompt**, **Save the video** or **Delete**.

- Recordings of 3 seconds or more wait here when they were cancelled, had no words heard, failed, or were cut off by a quit or crash.
- **Drafts** shows only when there are any.
- A draft cannot be continued.
- Drafts stay on this Mac and are deleted after 7 days.
- A video cut off by a crash cannot be rescued.

*New in 1.13.0*

<a id="history"></a>
### Search everything you said

Open **History** and type in **Search everything you said**. Click a dictation to read all of it and see what was heard. Click **Copy** to use it again.

- The search looks at the words, the name, the app they went to and the model.
- Delete one dictation from its details, or all of them in **Settings → Storage**.

*Since 1.6 or earlier*

<a id="corrections"></a>
### Correct, approve and export dictations

In **History**, choose a dictation and click **Correct it**. Fix the text and click **Save correction**. Turn on **Good example**, then click **Export approved…** at the top.

- Approved examples show the cleanup model how you like to write.
- The export is a JSONL file for training a model of your own.
- Changing a correction clears its approval.

*Since 1.6 or earlier*

<a id="retained-audio"></a>
### Keep the sound of your dictations

Open **Settings → Words** and turn on **Keep the sound of dictations**. In **History**, click **Play** to hear a dictation, or **Show audio in Finder** to find the file.

- It starts off, so the sound is deleted when the words are ready.
- **Delete audio…** removes the sound and keeps the words.

*Since 1.6 or earlier*

## OpenCapture

<a id="home"></a>
### See your day at a glance

Open the OpenCapture window. **Home** shows what needs you, what is happening now, what you just captured, and today by the hour.

- **Needs you** holds permissions that are missing, drafts you can rescue, a prompt that waits to be pasted, and words worth adding to the dictionary.
- Click **Speech** or **Screen** to start. The keys next to them do the same from any app.
- Click a capture under **Just captured** or **Today** to see it large.

*New in 1.18.0*

<a id="search"></a>
### Search everything from one place

In the OpenCapture window, press **⌘K** or click the search bar at the top. Type a word and press Return to open the first result.

- It finds captures, settings, features and pages.
- Use the up and down arrows to choose another result. Press Esc to close it.

*New in 1.18.0*

<a id="widget"></a>
### Start anything from the widget

Rest the pointer on the small bar above the Dock. It opens with **Speech**, **Screen** and **Settings**, and the highlight circle beside them. Click one to start. The circle starts **Speech** with highlighting on.

- The name of each icon and your keys for it show above it.
- **Screen** records the display the pointer is on, right away. Click the checkmark or press ⌥⌘2 to finish.
- Rest the pointer on any other button to read what it does.
- It stays when you close the OpenCapture window. Right-click it to quit.

*New in 1.10.0*

<a id="shortcuts"></a>
### Choose your own keys

Open **Settings → Shortcuts**. Click the keys next to an action and press the new ones.

- OpenCapture tells you when two shortcuts would get in each other's way.
- **Restore default shortcuts** brings back the first ones.

*Since 1.6 or earlier*

<a id="quick-settings"></a>
### Change settings from the widget

Rest the pointer on the widget and click **Settings**. Change the shortcuts, what is pasted by itself, the microphone and the camera. Click **All settings…** for the rest.

- Click the keys next to a name, then press the new ones.
- **Feedback** opens a box for an idea or a problem.

*New in 1.10.0*

<a id="settings"></a>
### Find every setting

Open **Settings** and pick a part on the left, or type what you are looking for in **Search settings**.

- **General** shows the permissions OpenCapture needs. Click **Allow** next to one that is missing.
- The window is dark. Choose **Light** or **Match Mac** next to **Appearance** in **General**.
- **Words**, **Highlight** and **Screen Snap** each have their own part. All keys are together in **Shortcuts**.
- **Screen Recording** is only for what you circle, snaps, videos and demos.

*Since 1.6 or earlier*

<a id="models"></a>
### Pick the model that edits

Open **Settings → Models**. Click **Download** next to a model, then **Select** when it is ready.

- The two models for everyday dictation come with the app, so you can skip this.
- Gemma is for changing your words with the wand. You do not need to select it.
- Only the download uses the internet. Every model runs on this Mac.

*Since 1.6 or earlier*

<a id="setup"></a>
### Take the guided tour again

Open **Settings → General** and click **Show me how it works**. A spotlight leads you through speaking, snapping and circling, and you try each one.

- Words you practice with are not pasted anywhere.
- **Esc** or **End tour** ends it. It also closes by itself.

*New in 1.9.0*

<a id="feedback"></a>
### Leave an idea or a problem

Rest the pointer on the widget and click the light bulb, **Feedback**. Type a note, or click **Speak** and talk. Press Return to save.

- The light bulb is also in the menu bar panel, and **Give Feedback…** is in the list a right-click on the menu bar icon or the widget opens.
- It works while you record too. The box sits above the recording bar, without **Speak**, and what you type does nothing to the recording.
- If you close the box, your words are kept until OpenCapture quits.
- The **Feedback** page lists your local notes. If you use a separate feedback service, it can send notes to your tracker and show progress, issue links and new fixes here.

*New in 1.11.0*

<a id="storage"></a>
### See and delete what is stored

Open **Settings → Storage** to see how much space everything takes. Delete retained audio, dictations or logs with the buttons there.

- OpenCapture saves your history, settings and feedback on this Mac.
- Diagnostic logs hold times, models and errors, never your words. Turn them off with **Keep local diagnostic logs**.

*Since 1.6 or earlier*

<a id="update"></a>
### Update with one click

When a newer version is ready on this Mac, click **Update ready, restart** in the menu bar panel or at the top of the OpenCapture window. It closes and opens again as the new version.

- The button waits until you are done. It is not there while you dictate, record, film, or have words that are not saved.
- Quitting OpenCapture switches to the new version too. It is there the next time you open it.
- Your settings, history, recordings and permissions stay as they are.
- OpenCapture never looks online. The new version is one that you, or someone who builds it for you, put on this Mac.

*New in 1.19.0*

<a id="whats-new"></a>
### See what is new

After an update, **New since you were last here** opens once, the first time you bring OpenCapture to the front. It lists what changed since the version you saw last.

- To read it again, right-click the menu bar icon and choose **What's New…**, or click **Show** next to **What's new** in **Settings → General**.
- It never opens while you record, while words are on their way, or during setup and the guided tour. It waits for the next time.
- The words come with the app. Nothing is downloaded.

*New in 1.46.0*

<a id="usage"></a>
### See memory and processor use

Click the menu bar icon and look at **Usage** at the bottom. It shows what OpenCapture and its cleanup model use now.

- The bars turn orange, then red, when use is high.

*New in 1.6.8*

<a id="features"></a>
### Look up any feature

Open **Features** and search in your own words, or click the question mark next to a page title. Click a feature to read how it works. **Take me there** opens the right page.

*New in 1.13.0*

<a id="demos"></a>
### Record a demo of a feature

Open a feature on the **Features** page and click **Record a demo**. Your whole screen is filmed while you show it. Click **Finish** at the top of the screen, and the clip is there.

- The widget is in the video, and everything in OpenCapture still works.
- **Copy** the clip, drag it into another app, or click **Show in Finder**.
- **Record again** replaces the clip. The old one goes to the Trash.
- Clips stay on this Mac until you share them. It needs **Screen Recording** permission.

*New in 1.13.0*
