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

## Result

Entering the bottom of a Cave Run now moves on to the sanctuary, and its new
Continue button leads to level 2. With `.noSanctuary`, level 2 starts directly.

**Cause** (the one suspected above): `CaveRun` latches `levelComplete` at the
exit band and stops advancing until `nextLevel()`, and `GameModel.nextLevel()`
had no caller. The host now requests it once per run generation.

**Reproduced:** yes, by the new regression test on `main` (37977308), not by
hand in a windowed app. The character fell into the band, no `.nextLevel` was
sent, the level stayed 1 and the tick stayed at 160.

**Saving in the sanctuary** cannot lose the run: Save and Save & Quit are
refused there (the run stays, the slot is not written) and nothing autosaves.

Also added: the headless `sanctuary` route and its macOS-only `dig-to-exit`
command.

**No showcase scenario:** the change is in the app host and HUD. Scenarios drive
the simulation core only, so they show neither the level request nor the
Continue button.

**Unverified and left open**

- Physical iOS device, and real-window mouse or touch on the Continue button.
- Continue has no keyboard or controller binding (added to
  `level-complete-transition-wiring`).
- If building the next level failed in the simulation worker (possible only on
  the `.noSanctuary` path), the host would request it again on every frame.
  This is worker behavior the change did not touch
  (`level-request-failure-fail-closed`).
- The paused capture shows the menu over black (existing pause overlay). That it
  is the sanctuary rests on the greyed Save & Quit and on Continue being listed
  before and after the pause.
- The captured run reached the band through `dig-to-exit`, not by a player's
  digging.
