---
id: save-v4-tests
title: SaveResume v4 — deterministic replay equivalence tests
status: inprogress
priority: 4
track: noita
depends: [save-v4-full-roundtrip]
blocked-by: []
areas: [persistence-core]
group: run-save-resume
---

## Why

The codec and CaveRun integration must prove deterministic replay: a run saved at tick M, loaded, and advanced N more ticks must produce byte-for-byte identical `SimulationSnapshot.digest` and `CaveRun.sessionDigest` at every tick compared to an unsaved control given identical inputs. This is the core correctness guarantee for save/resume.

## Scope

**In scope (Tests/SimulationCoreTests/SaveResumeTests.swift extensions):**
- `testFullRunResumeDeterministic`: Create `CaveRun`, advance 200 ticks with realistic activity (movement, wand casts, creature kills, gold pickup, perk selection, damage taken, flask use). At tick 200: `makeSaveState` with captured `WandRuntimeState` (all wands), encode, decode, `CaveRun.restore`, then advance 200 more ticks with **identical input sequence**. Assert `sessionDigest` equals control at every tick 201..400.
- `testResumeAfterLevelTransition`: Advance to level 2 (post-sanctuary exit), save, load, verify level/biome/goal/fallLimit correct, resume plays deterministically.
- `testResumeWithWandCooldowns`: Save mid-cooldown on active wand + secondary wand, load, verify cooldowns tick down identically, wand RNG state matches.
- `testResumeWithCreaturesAndHazards`: Save with alive creatures (various kinds/states), biome hazards (falling ice), worm excavation totals, load, verify all fields match and creatures continue deterministically.
- `testTerminalOutcomeResume`: Save a `.died` run (causeOfDeath set), load, verify outcome stays `.died`, `advance()` early-returns, no state mutation.
- `testV3FallbackReplay`: Load a v3 save (simulation only), wrap in fresh level-1 run via fallback defaults, advance — no crash, deterministic from that point (though not matching original post-level-1 run).

**Test helpers needed:**
- `makeTestRun(seed: UInt64, actions: [(UInt64, InputPayload)]) -> CaveRun` — advances run with recorded inputs.
- `captureWandRuntime(run: CaveRun) -> [WandRuntimeState]` — reads from `SimulationWorker` or test double.
- `assertRunMatches(decoded: CaveRun, control: CaveRun, fromTick: UInt64, toTick: UInt64)` — tick-by-tick digest equality.

**Out of scope:**
- Core codec/integration code (parent goals)
- File I/O, UI tests

## Acceptance

- [ ] `testFullRunResumeDeterministic` passes: 200 tick save → load → 200 tick resume = control at every tick
- [ ] `testResumeAfterLevelTransition` passes: level/biome/goal/fallLimit correct post-load
- [ ] `testResumeWithWandCooldowns` passes: cooldowns, mana, RNG, modifier queue, pending aim all match
- [ ] `testResumeWithCreaturesAndHazards` passes: all creature/hazard fields match, behavior identical
- [ ] `testTerminalOutcomeResume` passes: died run stays died
- [ ] `testV3FallbackReplay` passes: v3 loads without crash, deterministic from load point
- [ ] `swift test --parallel -c release` passes; no flakiness

## Result

Merge summary pending. Deterministic replay equivalence proven for full run state.