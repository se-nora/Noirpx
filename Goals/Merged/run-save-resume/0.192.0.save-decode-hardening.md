---
id: save-decode-hardening
title: A damaged save is rejected with an error instead of crashing the app
status: done
priority: 6
complexity: 5
track: noita
depends: [save-v4-tests, save-load-game-model]
blocked-by: []
areas: [persistence-core]
group: run-save-resume
merged-version: 0.192.0
---

## Why

A damaged save file must cost the player at most that one run, never a crash or a hang. The save digest covers only seed, tick, random state and the chunk grid, so damage to the rest of the run data passes verification and reaches `CaveRun.restore` and the simulation worker.

## Scope

**Starting point.** `SaveCodec.decodeRun` checks every read against the buffer length, but not the meaning of many values. Found by code reading on 2026-12-05 (not reproduced; confirm each with a failing test first):

1. Wand count 0 is accepted; the worker's load path and `CaveRun` index `wands[0]`.
2. A level below 0 traps in `UInt64(state.level)` in `restore`; levels below 1 are never rejected.
3. A very small or negative world height traps while the biome config is built.
4. Duplicate creature ids in worm excavations trap in `Dictionary(uniqueKeysWithValues:)`.
5. A negative flask count traps; a huge one loops for billions of iterations.
6. A wand `nextSlotIndex` at or above capacity indexes out of range on the first cast (confirm the valid range against the live `WandController`).
7. A negative biome hazard size traps on the first tick; a huge one hangs.
8. A small payload declaring many empty chunks allocates tens of megabytes per copy.

**In scope (`SimulationCore`):**
- `decodeRun` rejects such values with a `SaveError` that names the field; `restore` rejects them too when handed a bad `RunSaveState` directly.
- Bounds come from the existing runtime limits (for example the chunk count the simulation world can hold), not from new literals that a larger world would silently break.
- A rule that rejects a value must accept everything the game can itself save.

**Out of scope:**
- `AppleHost`, `GamePresentation` and `GamePersistence` (the file size cap and delete action are `save-corrupted-handling`)
- The encode path, save format, format and rules versions, digest coverage and replay goldens
- Repairing or partially loading a damaged save

## Acceptance

- [ ] Each of the eight cases has a test with a valid digest that gets a `SaveError`, with no trap, hang or large allocation; cases reachable through `CaveRun.restore` are also tested there. A case that turns out not to be reachable is recorded in `## Result` with the reason
- [ ] A seeded mutation sweep (fixed seed and case count, at least 500 byte flips and truncations of a real encoded save, including the run-data block) never traps: each case throws `SaveError`, or restores and advances 10 ticks with casting, using a `WandController` built as the worker's load path builds it
- [ ] Legitimate saves still load, including v3 saves and values at the accepted limits; decode then re-encode of a valid save gives identical bytes; existing round-trip, replay and golden tests pass unchanged
- [ ] `swift test --filter SaveDecodeHardening -c release --scratch-path .build` passes and takes under 2 minutes of test time
- [ ] `scripts/checks.sh <worktree> --full` passes (Release tests and macOS Debug build)

## Result

Merged on main.
