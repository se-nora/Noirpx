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

## Result

Title screen gains "Sandbox" (New Run, Daily Run, Continue, Sandbox,
Settings, Quit) opening a paged list of `SandboxCatalog.all`. A scenario plays
in the app: `SimulationWorker` gets a sandbox mode (exclusive with the cave
run) that steps `SandboxRunner` only, never past `durationTicks`, ignoring all
player input; bundles carry `runGeneration` and the scenario camera, and the
renderer frames with the scenario camera (no follow/shake), re-uploads visible
chunks per sandbox tick, and never reports a sandbox viewport to the model.
At the end of the time box playback HOLDS with "Finished" (PLAN.md, README).
A compact opaque top-left panel shows title, Restart and Title; R restarts,
Escape returns to the title from playback and list. Sandbox never touches
saves, daily best, session bests, discovery, title seed or modifiers; death in
a scenario opens no summary. SimulationCore and golden digests unchanged.

Evidence: app-path digest and tick equal headless for every catalog scenario
(SandboxWorkerTests); AppleHostTests 221/0; focused GamePresentation /
SandboxScenarios tests 90/0; `checks.sh --quick` pass incl. iOS Simulator
build; Release visual check PASS (12 captures). Review APPROVE, QA ACCEPT WITH
LIMITS, PO ACCEPT (cycle 2, after the full-width opaque band was replaced by
the compact panel).

No showcase scenario: this change is the in-app player for the existing
showcase scenarios; no simulation rules or content changed.

Unverified:
- in-app frame vs headless render (same viewport math, no pixel comparison);
- iPhone touch and an iOS Simulator run (build only); phone-portrait framing
  (~59 of 128 columns); panel placement under iOS safe-area insets;
- 480x270 with the save-slot line (six buttons need ~146 px, 133 available);
- real VoiceOver; on-device performance incl. per-tick visible-chunk refresh;
- paging a real 20+ scenario catalog in the app (synthetic tests only);
- R key and mid-run restart without before/after captures (model tests);
- untested minors: sandbox guards in `startTitleRun`/`dailyRun`,
  `SnapshotBundle.fromIncremental` defaulting `runGeneration` to 0, positive
  generation bump on `.nextLevel`/`.exitSanctuary`;
- HUD fills are always opaque, so the panel is opaque by design.

Follow-ups filed: `title-stale-pause-overlay`, `wand-slot-strip-in-app`,
`daily-best-depth-recorded`, `hud-alpha-compositing`,
`renderer-skipped-bundle-chunks`.
