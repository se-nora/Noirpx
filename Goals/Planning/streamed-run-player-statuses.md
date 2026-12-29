---
id: streamed-run-player-statuses
title: Streamed run carries player statuses, their gates and the HUD rows
status: planning
priority: 32
complexity: 6
track: noita
depends: [player-status-effects]
blocked-by: []
areas: [sim-rules, streaming, hud]
runner: claude
---

## Why

`player-status-effects` made a frozen or stunned player stop moving and casting
and put the status rows in the HUD, but only in the Cave Run. The streamed run
(`StreamedRun`, advanced by `advanceStreamedRun` in `AppleHost/SimulationWorker.swift`)
has no player statuses: its cast gate near line 1100 still calls
`held.shouldAttemptCast(isCasting:)` without an attack-blocked flag, and
`docs/interfaces/hud.md` says the streamed run publishes no statuses. The same
status on the same player therefore does nothing in a streamed run.

## Scope

- Give the streamed run the player status slots and the water step the Cave Run
  uses (`StatusSlots.applyWaterContact()`), and read movement and attack gating
  from `StatusSlots.blocks(_:)`, not a second table.
- Pass the streamed run's attack-blocked flag to
  `HeldInput.shouldAttemptCast(isCasting:attackBlocked:)` in
  `advanceStreamedRun`, and ignore walk, jump and levitation input while
  movement is blocked.
- Publish the statuses through `DisplayListState.playerStatuses` so the existing
  `HudBar` rows draw them; update `docs/interfaces/hud.md` and the PLAN.md
  "Survival kit" row, which both say the streamed run has no statuses.
- If `streamed-perks-core` has landed, Fire Immunity also blocks the burning
  status as in the Cave Run, and PLAN.md's note about its narrower streamed
  coverage is updated.
- Out of scope: new status sources for the streamed run (hazard mapping is
  `player-status-hazard-mapping`'s), falling ice and the flask in the streamed
  run, and any new status.
- Showcase: extend or add a scenario that shows a streamed-run player frozen or
  stunned; if no scenario fits, say why in `## Result`.

## Acceptance

- A streamed-run test: a stunned player given walk and jump input for the
  status duration does not change horizontal position; the tick after expiry the
  same input moves it.
- A streamed-run test: a frozen player's cast input starts no cast for the
  duration, and a cast starts on the first tick after expiry.
- A streamed-run test: water contact makes the player wet and removes burning,
  with the same durations as the Cave Run test.
- A GamePresentation test: the streamed run's published display list carries the
  active statuses in `CreatureStatus.allCases` order and none when no status is
  active.
- The Cave Run tests of `player-status-effects` pass unmodified.
- The streamed run replay stays deterministic: same seed and inputs give the
  same digest across two runs.
- macOS app builds and launches muted; a capture of a streamed run with a status
  shows the HUD status row (path in the QA evidence).
