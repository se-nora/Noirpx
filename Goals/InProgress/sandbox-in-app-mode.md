---
id: sandbox-in-app-mode
title: Add a Sandbox entry to the title screen that plays showcase scenarios
status: inprogress
priority: 4
track: feature
runner: claude
complexity: 7
depends: [sandbox-showcase-mode]
blocked-by: []
areas: [app-host, ui]
---

## Why

Nora and players should be able to watch and replay a showcase scenario in the
real game view, not only as a rendered video.

## Scope

- Add a title-screen "Sandbox" entry and a list of the scenario catalog, on
  macOS and by touch on iOS (touch selection may be checked by build only).
- Drive the existing library scenario runner through the simulation worker and
  the normal rendering path. Rendering only consumes published state.
- At the end of the time box the scenario holds or restarts (document which);
  the player can restart it and return to the title.
- Sandbox runs do not touch save data, run stats or daily seeds.

Non-goals: a level editor or in-game scenario authoring; scenario sharing.

## Acceptance

- The title screen shows Sandbox with no overlapping or clipped buttons,
  covered by a layout test.
- In a Release macOS build, selecting a scenario plays it, and restart and
  return to title work, shown by `screenctl` before/after captures.
- A test shows save slots and daily-best values are unchanged after a sandbox
  run.
- A test shows the app path reaches the same final digest as the headless
  runner.
- The new controls have accessibility labels.
- The iOS Simulator app build links `SandboxScenarios`.
- The macOS Debug build, the iOS Simulator build and
  `scripts/checks.sh --quick` pass.
