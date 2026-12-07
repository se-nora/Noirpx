---
id: save-slots-ui-pause
title: Pause overlay "Save & Quit" + slot picker
status: inprogress
priority: 8
complexity: 5
track: noita
depends: [save-load-game-model, pause-settings-menu, main-menu-title-screen, save-slots-ui-title]
blocked-by: []
areas: [app-host, ui]
group: run-save-resume
runner: claude
---

## Why

Players need to choose where a run is saved and never lose another save by accident. "Save & Quit" on the pause overlay opens the 3-slot picker, asks before overwriting, writes the run, and returns to the title screen.

## Scope

**Starting point.** The pause overlay already lists "Save & Quit" (`.pauseSaveQuit`). `main-menu-title-screen` may have wired it to save straight into slot 1 without asking; this goal replaces that. `save-slots-ui-title` delivers the shared slot picker and slot status model; `run-load-transition` makes saving report success or failure before the run is left. Re-check both on `main`.

**In scope (AppleHost + GamePresentation UI components):**
- "Save & Quit" opens the shared picker in `save` mode.
- Empty slot: saves immediately.
- Occupied or corrupted slot: overwrite confirmation (with the existing run's metadata when readable); confirm saves, cancel writes nothing. A corrupted slot is never treated as empty.
- "Save & Quit" is disabled while `sanctuaryState != .notInSanctuary` and for hardcore runs, which cannot be saved.
- Return to title only after the save succeeded.

**Out of scope:**
- Title-screen Continue list (`save-slots-ui-title`)
- Corrupted-slot delete action (`save-corrupted-handling`)
- Health and wand preview (`save-slot-card-preview`)
- Codec, store and save format changes
- The pause menu's other entries

## Acceptance

- [ ] "Save & Quit" has no hit region in sanctuary and in a hardcore run (layout tests)
- [ ] "Save & Quit" opens the 3-slot picker and writes nothing until a slot is chosen
- [ ] Empty slot saves immediately; occupied and corrupted slots require confirmation; cancel leaves the slot files byte-identical (tests with a temporary save folder)
- [ ] After a successful save the app is on the title screen and the picker shows the new run; after a failed save the run stays and the error is shown
- [ ] UI uses `GameUI` components; each new action has an accessibility label
- [ ] Manual macOS Debug: play, pause, Save & Quit, pick a slot, relaunch, Continue shows it. Back up `~/Documents/noirpx/saves` first and restore it afterwards
- [ ] `scripts/checks.sh <worktree> --full` passes (Release tests and macOS Debug build)

## Result
