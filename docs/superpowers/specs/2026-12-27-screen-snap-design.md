# Screen Snap and one widget for three modes: design

Status: approved, in build for 1.10.0.

## What it is

OpenSpeech captures three things, each with its own shortcut and icon:

| Mode | Default | What you get |
|---|---|---|
| Speech | hold ⌥⌘ | Your words, pasted (unchanged) |
| Magic Capture | hold ⌃⌥ | Your words and what you circled, pasted when you let go. This was "agent mode" |
| Screen Snap | press ⇧⌘2 | A picture or video of the screen, saved, copied and ready to use |

Everything stays on the Mac.

## Widget

- **Icons only.** Resting the pointer on the widget opens it: Speech, Magic Capture, Snap, a divider, Settings. A word and the shortcut appear above an icon while the pointer is on it. VoiceOver reads the same words.
- **Icons.** Speech is a talking mouth in outline with sound waves above it. Magic Capture is a pointer with sparkles. Snap is four viewfinder corners around a dot. They are drawn as shapes in code.
- **A held prompt** is an icon with a dot, not a sentence.
- **Settings** opens a small box above the widget: the three shortcuts, "Paste Magic Capture when I let go", "Paste a snap" (Off, Snap, Path), and "All settings…".

## One pill

Recording looks the same in every mode: wave, mode icon, time, wand (add a prompt), done, cancel. A snap video uses it too.

The result looks the same in every mode: a title such as "Copied to clipboard", the contents, a wand, Copy, close, and a line that runs down. It stays while the pointer is on it. Words show text. Magic Capture shows its pictures and words with "Bring back". A snap shows its picture with Copy, Path, Pin and Toss.

The wand means "let me add to this":

| On | It does |
|---|---|
| Speech | Changes the words with the local model (Transform) |
| Magic Capture, recording | Finishes and opens the prompt for editing instead of pasting |
| Magic Capture, pasted | Brings the prompt back |
| A snap | Takes your words and makes a prompt of words and snap, then pastes it |

## Magic Capture pastes on release

Letting go pastes the prompt where the cursor is, like dictation. The prompt opens above the Dock and waits, as before, when there is no text box, when no words were heard, when circles could not be pictured, during setup, or when the setting is off.

## Screen Snap

1. Press ⇧⌘2. The screen darkens slightly.
2. Drag an area, click a window, or press Return for the whole screen. A bar switches between Picture and Video. Esc gives up.
3. A picture is taken when you let go. A video starts, with your voice if "Record my voice in videos" is on. ⇧⌘2 or Done ends it.
4. The result appears in the widget. Rest on it for a large picture. Drag it into any app.

The picker, the widget and the camera shelf are never in the picture. The OpenSpeech window is an ordinary window, so it is.

**Storage.** `~/Recordings/Snaps/`, ordinary PNG and MP4 files named without spaces. The folder is the record, so changes made in Finder are respected. Nothing is deleted on a timer. Toss moves a file to the Trash and can be undone. Cancelling a video tosses it the same way.

**Pasting.** Every snap is copied. Pasting it by itself is off by default. In a terminal the path is pasted, because a terminal cannot take a picture.

## Camera shelf and menu bar

- **Camera shelf.** Resting the pointer on the camera housing drops down pinned and recent snaps. Copy, path, pin, toss, reveal and drag out work there. A display without a camera housing gets a thin tab at the top centre, shown only while there are snaps. It can be turned off.
- **Menu bar.** Clicking the icon opens a tray with Snaps, Words and Prompts, plus the commands the menu had. Right-click opens the plain menu.

## Approaches considered

| Approach | Verdict |
|---|---|
| A small picker of our own and macOS's screen recorder | **Chosen.** Works for everyone who has OpenSpeech. macOS 15, our minimum, writes the video file itself |
| Copy a full recording module from another app | About 2,900 lines tied to its own editor and file format |
| Hand off to another recording app | Needs that app installed, and leaves this one half a feature |

## Not in this version

Several screens in one recording, pausing a video, sound from other apps, editing.

## Tests

- Finish, cancel, failure and early finish of a video each leave a clear state and never lose a file.
- The picker returns the right place on a second display, and nothing for a slip of the hand.
- Paste follows the setting and the kind of app. The clipboard keeps the snap.
- Magic Capture pastes on release, and holds in each case listed above.
- A new shortcut cannot clash with the others. Older libraries still open, and older versions still open the new library.
- Pins survive a restart. Toss can be undone.
