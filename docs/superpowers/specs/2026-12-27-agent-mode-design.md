# Agent mode and first launch: design

Status: approved and built in 1.9.0.

## What it is

Agent mode is a second hold shortcut. Hold it, talk, and circle things on screen. Each circle becomes a numbered picture placed at the word being spoken. Words and pictures wait on a shelf above the Dock until they are pasted into an AI agent. OpenSpeech prepares the prompt. It does not answer it or carry out tasks.

## Shortcuts

| Action | Default | If dictation is already ⌃⌥ |
|---|---|---|
| Dictate (unchanged) | ⌥⌘ | ⌃⌥ |
| Agent mode | ⌃⌥ | ⌥⌘ |
| Paste | ⌃⌘V | ⌃⌘V |

Both can be changed in Settings. Existing dictation shortcuts are never changed. If any other saved shortcut conflicts, agent mode starts unassigned. Paste inserts the shelf when it holds something, otherwise the last transcript, as today.

## Interaction

1. **Hold.** The widget shows the waveform and "Agent". A green trail follows the pointer. No clicking.
2. **Circle.** Closing a loop takes one picture of that area with a margin, including the drawn circle. A number appears at once.
3. **Release.** The shelf opens with the pictures and editable words. Pictures can be removed. Every hold starts a new prompt at picture 1; an unpasted one stays reachable with Previous. (1.9.0 added to the same prompt, which was confusing in use.)
4. **Move.** Switching apps folds the shelf into the widget with a count.
5. **Paste.** The shelf empties after a paste, with an undo. Esc cancels a hold, as it does for dictation.

Version one holds one prompt at a time. With no circles, the words still go to the shelf.

## Paste

Tested on a Mac Studio (M3 Ultra) on 2026-12-27 with two small PNG files. Nothing was sent.

| App | Result |
|---|---|
| Claude app | Words, then both files in a second paste: both arrive |
| ChatGPT app | Words, then each picture in its own paste: both arrive. Words, then both files together: not tested as a pair |
| Claude Code 2.1.358 | A pasted file path becomes an attached picture, inside the sentence |
| Codex CLI 0.180.0 | Same as Claude Code |
| Slack | Not tested |

Putting words and pictures on the clipboard together fails: Claude keeps one picture at most or drops the words, and ChatGPT keeps only the words or only the pictures.

So OpenSpeech uses:

- **Desktop apps:** paste the words with `[image 1]` markers, then paste each picture file on its own.
- **Terminals:** paste word, path, word, path in order, so each picture lands in place. Line breaks are removed so that nothing can run by accident.
- **Anything else, or if a paste can't be confirmed:** words followed by a list of file paths. "Copy with links" does the same by hand.

Focus is checked before every paste. If it moves, OpenSpeech stops and keeps the shelf. The clipboard is restored only if it still holds OpenSpeech's content.

## Picture folder

`~/.openspeech/shelf/<id>/1.png`, readable only by the user. The path has no spaces, so agents can open it. Pictures are always written here, even when pasting works. They are deleted after 24 hours or when the shelf is cleared. "Show in Finder" opens the folder. Paths work only for agents on the same Mac.

OpenSpeech never uploads pictures. Whatever app they are pasted into may.

## First launch

1. Microphone and Accessibility.
2. Try dictating. The keys light up while they are held, and the words appear in the window.
3. Try agent mode. Asks for Screen Recording here only, and can be skipped. Setup resumes here if macOS restarts the app.

People who already use OpenSpeech see only step 3, once.

## Build order

1. Second hold shortcut, trail, circle detection and pictures.
2. Word timing, shelf and picture folder.
3. Paste per app, with links as the fallback.
4. First launch.

## Tests

- Both holds start the right mode and never each other, including shared ⌥.
- Circle detection accepts loops and ignores ordinary movement, checked against recorded pointer paths.
- Pictures land after the right word, using word timings.
- Paste stops when focus moves, and never overwrites a newer clipboard.
- Pictures are deleted on time and only inside the shelf folder.
- Repeat the live paste checks, adding Slack and ChatGPT with both files together.
