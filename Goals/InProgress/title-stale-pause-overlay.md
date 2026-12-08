---
id: title-stale-pause-overlay
title: Clear the pause state when returning to the title screen
status: inprogress
priority: 4
track: feature
depends: []
blocked-by: []
areas: [app-host, ui]
complexity: 2
---

## Why

After Pause -> Quit to Menu, `GameModel.returnToTitle()` keeps `isPaused`
set, and the title's display state passes `pauseOpen: isPaused`, so the
title screen draws the pause overlay (with Save & Quit hit regions) on top
of the title buttons. Found during sandbox-in-app-mode, which only cleared it
on the path into the scenario list.

## Scope

Clear the pause state (and anything else that only belongs to a run, if
found) when returning to the title. No change to pause behaviour inside a
run. Out of scope: other title-screen changes.

## Acceptance

- A GameModel test: new run -> pause (`.pauseGame`) -> quit to menu
  (`.pauseQuitMenu`) leaves `appScreen == .title` and
  `displayState.pauseOpen == false`, and Escape on the title still does
  nothing.
- A Release screenctl capture of the title after Quit to Menu shows no
  pause overlay.
- Existing GameModelTitleScreenTests and GameModelSandboxTests pass.

## Result
