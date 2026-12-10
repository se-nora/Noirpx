---
id: cave-bottom-freeze
title: Cave Run freezes on reaching the bottom of the cave
status: inprogress
priority: 1
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [app-host, ui, hud]
runner: claude
---

## Why

Nora: entering the bottom layer of a Cave Run freezes the game with the
character stuck in mid air.

Likely cause, from reading the code (not yet reproduced): `CaveRun` sets
`levelComplete` when the body's bottom row reaches `exitBandY` (world bottom +
height/16), and `advance` then returns early on every tick until `nextLevel()`
is called. `GameModel.nextLevel()` has no caller in `AppleHost`, so the run
latches for good, wherever the character is, falling included.

## Scope

- Reproduce first: a test, or the `--headless` capture mode, that drives a run
  into the exit band and shows the tick content no longer changing. If the
  cause differs from the one above, fix the real one and say so in `## Result`.
- The host calls `nextLevel` exactly once when completion latches.
- Without `.noSanctuary` that enters the sanctuary, which the app's HUD cannot
  show yet. Add one Continue control to the shared HUD factory that emits the
  existing `.exitSanctuary` action tag, so the player always gets to the next
  level.
- Keep it minimal: the shop panel, wand editing, exit readout, play time and
  save disabling stay in `level-complete-transition-wiring`.
- Check that saving in the sanctuary cannot lose the run (saving there throws
  today). If it can, block it here.

## Acceptance

- An `AppleHostTests` test: completion sends exactly one `.nextLevel` and yields
  a sanctuary bundle; the `.exitSanctuary` tag then yields a playing level-2
  bundle that advances.
- With `.noSanctuary`, level 2 starts directly.
- A component test pins the Continue hit region to `.exitSanctuary`.
- Screenshots of a macOS Release run driven by `--headless` show the descent
  into the band, the sanctuary with Continue, and level 2.
- `## Result` names the cause and says whether Nora's symptom was reproduced.
