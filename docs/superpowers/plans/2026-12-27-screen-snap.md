# Screen Snap Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One icon-only widget for Speech, Magic Capture and Screen Snap, with snaps kept in one place.

**Architecture:** `Snap.swift` holds the store and the protocols. `SnapMode.swift` is a `Studio` extension with every action. Views only call those actions. The picker and the recorder sit behind protocols, so tests need no screen.

**Tech Stack:** Swift 6.2 tools in Swift 5 mode, SwiftUI, AppKit, ScreenCaptureKit, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-27-screen-snap-design.md`

## Global Constraints

- macOS 15 minimum. No new dependency.
- Nothing leaves the Mac. No private names, links or recordings in the repository.
- New preferences are optional, so older and newer versions open the same library. `Action` gets no new case.
- User-facing name is "Magic Capture". Code keeps `agent` names.
- No em dashes. Plain, short words.
- Tests never take over the keyboard, play sound, use the real clipboard, or write outside a temporary folder.
- Each task edits only the files listed under it.

## Review Focus

- Finish pressed before a video has started: one complete file, no stuck state. (Foundation)
- A second display left of or above the first: the snap shows what was picked. (Task 1)
- The display or window goes away while recording: what was written is kept. (Foundation, Task 1)
- A dictation shortcut pressed while snapping: ignored, and the snap goes on. (Foundation)
- A library with a snap shortcut that now equals another shortcut: the snap shortcut moves aside. (Task 4)

### Foundation (done first)

**Files:** `Snap.swift`, `SnapMode.swift`, hooks in `Store.swift`, `Agent.swift`, `LocalData.swift`, `Tests/StudioTests/SnapTests.swift`

**Produces:** `Studio.snap()`, `finishSnap(adding:)`, `cancelSnap()`, `snapState`, `snapSeconds`, `shownSnap`, `shownPrompt`, `showsResult`, `largeSnap`, `addWords()`, `closeWords()`, `submitWords()`, `adding`, `addition`, `working`, `showsQuickSettings`, `copySnap`, `copyPath`, `pinSnap(_:_:)`, `tossSnap`, `undoToss()`, `revealSnap`, `snaps: SnapStore`, protocols `SnapPicking` and `SnapFilming`, and `pasteShelf(orOpen:)`.

### Task 1: Picker, picture and video

**Files:** Create `SnapPicker.swift`, `SnapCapture.swift`, `Tests/StudioTests/SnapCaptureTests.swift`
**Produces:** `SnapPicker: SnapPicking`, `SnapFilm: SnapFilming`, `SnapCapture.picture(_:hidden:) async throws -> CGImage`

- [ ] Tests for the area sums: drag in any direction, clipped to its display, under 12 x 12 points is a click, and conversion to a display's own places for a display at negative coordinates
- [ ] Picker panels, one per display
- [ ] Picture and video through one content filter
- [ ] Live check of a picture and a 2 second silent video, only where Screen Recording is allowed

### Task 2: Widget

**Files:** Modify `Indicator.swift`. Create `ModeIcon.swift`, `ResultCard.swift`, `QuickSettings.swift`, `WidgetSize.swift`, `Tests/StudioTests/WidgetLookTests.swift`. Update sizes in `WidgetTests.swift`
**Produces:** `WidgetSize.of(_ s: Studio) -> NSSize`, `ModeIcon(mode:size:)`, `SnapActions(s:snap:)`, `SnapDrag` view modifier

- [ ] Icons, open widget with words on hover, held icon
- [ ] Recording pill for all modes, result card for all results, prompt field
- [ ] Settings box
- [ ] Pictures of every state, written only when `OPENSPEECH_VIEW_CAPTURES` is set

### Task 3: Camera shelf and menu bar tray

**Files:** Create `CameraShelf.swift`, `Tray.swift`, `Tests/StudioTests/TrayTests.swift`. Modify `App.swift`
**Produces:** `CameraShelf(studio:)` with `windows: [CGWindowID]`, `TrayView(s:usage:close:)`

- [ ] Place under the camera housing or at the top centre, tested as sums
- [ ] Shelf content and drag out
- [ ] Tray popover on click, plain menu on right-click
- [ ] App wiring: picker, film and picture, `WidgetSize`, own windows, typing in the panel

### Task 4: Shortcut, paste on release, settings and words

**Files:** Modify `Store.swift`, `Agent.swift`, `MacIntegration.swift`, `Options.swift`, `Setup.swift`, `README.md`, `CHANGELOG.md`, `Scripts/build-app.py`. Create `Tests/StudioTests/ModeTests.swift`
**Produces:** `Studio.snapShortcut: BindingKey?`, `learnSnap()`, `learningSnap`, `setSnap(_:)`, `Keys.snapKey`, `Keys.onSnap`, `Studio.magicPastes`

- [ ] Snap shortcut in the event tap: fires once per press, swallowed, ignored while learning
- [ ] Clash checks both ways, default only when free
- [ ] Magic Capture pastes on release, held in each listed case
- [ ] Settings rows and new names everywhere
