---
id: replay-recorder-debug-toggle
title: Start and stop replay recording from the debug panel
status: planning
priority: 40
track: infra
depends: [replay-recorder]
blocked-by: []
areas: [app-host, hud]
---

## Why

Replay recording starts only with the `--record-replay` launch argument, read
once at launch. The original recorder goal asked for a toggle in the debug
panel so a tester can start and stop a recording during a session.

## Scope

- Add a debug-panel control that starts and stops recording on the running
  worker, using the existing `ReplayRecorder` start/stop API, and shows whether
  a file is open and its path.
- Add its entry to the UI catalog.

## Acceptance

- The toggle starts a new replay file and stops it, shown in a UI catalog
  picture.
- With the toggle off and no launch argument, nothing is recorded.
