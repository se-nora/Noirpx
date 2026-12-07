---
id: world-streaming-title-entry
title: "Streamed run" entry on the title screen
status: planning
priority: 40
complexity: 3
track: noita
depends: [world-streaming-host-integration, world-streaming-host-verification, save-slots-ui-title]
blocked-by: []
areas: [app-host, ui]
---

## Why
`world-streaming-host-integration` lets the app walk the 16,384 × 32,768
streamed world, but only through the `noirpx.settings.debug.streamedRun`
launch argument, because `save-slots-ui-title` was rewriting the title screen.
Players and testers should start a streamed run without a shell.

## Scope
Add a "Streamed run" entry to the title screen once `save-slots-ui-title` has
landed, built from the title screen's existing display-list components. It
starts a `StreamedRun` at `.spawnPad` through the existing run-start path and
loading screen. Decide whether the mode stays process-wide (the worker's
`streamedRunStart` is fixed at init) or becomes per run start; the launch
argument keeps working either way. Out of scope: HUD, map, vitals, save and
load of a streamed run, and any change to `StreamedRun` or `StreamedWorld`.

## Acceptance
- The title screen shows the entry; choosing it shows the loading screen and
  then the character on the spawn pad of the streamed world; New Run and Restart
  keep that mode.
- The other title entries still start Cave Run, and a default launch is
  unchanged.
- A host test selects the entry and gets a bundle with a non-nil residency
  mask; the title screen's layout and hit-region tests still pass.
- Release screenshots of the title with the entry and of the first streamed
  frame, recorded with `goalq.py visual`.

## Result
- The title screen has a Streamed Run button (between Daily Run and Continue).
  The streamed mode belongs to the run start, not the process; the launch
  argument still selects another start and makes New Run streamed.
- The debug panel heading reads STREAMED RUN in a streamed run.
- Presentation tests: 663 run, 1 skipped, 0 failures. Host tests: 248 run; the
  only failures are `testAllMusicStemsLoadAsMono44100` and
  `testRapidTransitionsABC`, which fail the same way on `main` at 73237c4a.
- Release app on macOS: title button, spawn pad, Restart, New Run and title New
  Run back to Cave Run checked. iOS not built or run.
- No showcase scenario: scenarios drive the sandbox simulation, and this change
  is a title button and host wiring.
- Started before `world-streaming-host-verification`; its Release screenshots
  are not part of this change.
