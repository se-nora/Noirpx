---
id: save-load-runs
title: Save and load for Cave Run persistence
status: planning
priority: 28
track: persistence
depends: []
areas: [persistence-core, persistence-io, app-host, sim-engine]
---

## Why
Save codec exists (`SaveCodec`) but is not wired for Cave Run. Player cannot save a run and resume later. Noita's permadeath with run summary requires: save on quit/sanctuary, load on resume, delete on death. This unblocks run structure (sanctuary between levels, run summary on death).

## Scope
- `CaveRun` state serialization: world seed, current level/depth, player state (position, health, gold, inventory, wand, spells known), world modifications (mined terrain, placed materials), creature states, RNG state
- Save trigger: pause menu "Save & Quit", sanctuary "Save", background app suspension
- Save slots: 3 slots + quicksave (extend save-slots-ui-title work)
- Load: title screen "Continue" loads latest save; pause menu "Load" shows slots
- Delete on death: permadeath = save slot wiped, run summary shown
- Save format: extend `SaveFormat` with Cave Run section (versioned, backward compatible)
- Validation: corrupted save → error message, slot marked corrupted, recoverable via save-corrupted-handling
- Determinism: loaded run replays identically from save point (same inputs = same future)

## Acceptance
- Start run → play 5 minutes → Save & Quit → app terminates
- Relaunch app → Continue → run resumes at exact tick, position, health, gold, world state
- Die → run summary screen (time, depth, gold, kills, cause) → save slot cleared
- Corrupted save file → "Save corrupted" message in picker, slot recoverable
- Save/load round-trip: 100-tick replay before save, 100-tick after load = identical to 200-tick continuous
- Save file size ≤ 500 KB for typical run (incremental snapshot helps)
- Load time ≤ 2 s (Release, M3)