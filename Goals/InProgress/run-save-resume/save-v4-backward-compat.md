---
id: save-v4-backward-compat
title: SaveCodec v4 — v3 decode fallback with defaults
status: inprogress
priority: 2
track: noita
depends: [save-v4-run-state]
blocked-by: []
areas: [persistence-core]
group: run-save-resume
---

## Why

v3 saves (format version 3) exist in tests and potentially in local dev data. v4 must decode them gracefully, restoring the v3 simulation grid exactly while supplying sensible defaults for all new v4 fields. This avoids data loss for pre-release test fixtures and ensures a clean version boundary.

## Scope

**In scope:**
- In `SaveCodec.decodeRun`, detect `formatVersion == 3` (Cave Run v2 format version 3).
- Parse v3 payload (simulation, character, chunks, commands) using existing v3 decode path.
- Return `RunSaveState` with v3 simulation + **documented defaults** for all new fields per architect spec §3.5:

| Field | Default |
|-------|---------|
| `runProgression` | level=1, outcome=.playing, causeOfDeath=nil, lastDamageCause=nil, damageProtectionTimer=0, runStartTick=0, runGold=0, runKills=0, health=3, perkMaxHealthBonus=0, perkFasterManaRegenMul=1.0, levelComplete=false, fallLimit=-4, maxGlobalExcavations=0, globalExcavatedCells=0 |
| `perks` | `[]` |
| `flask` | `Flask()` (empty, capacity 16) |
| `wands` | Two starting wands per `CaveRun.init` (firebolt/ice_shard+waterjet) |
| `wandRuntime` | Full mana, idle castState, rngState = `seed &+ wandIndex * 0x9e3779b97f4a7c15` |
| `worldMeta` | Regenerated from `seed`, level=1 via `CaveWorldGenerator` (extents, spawn, goal, size from generated world) |
| `creatures` | `[]` |
| `creatureBookkeeping` | nextCreatureId=1, wormExcavationTotals=empty |
| `biomeHazards` | `[]` |
| `nextHazardId` | 1 |

- `formatVersion == 1` (Beacon Run v1) remains rejected with `SaveError.unknownFormatVersion(1)`.
- Unit tests: `SaveCodecTests.testV3FallbackDefaults`, `testV1Rejected`.

**Out of scope:**
- v4 encode/decode (parent goal `save-v4-run-state`)
- Migration tooling (not needed; v3 is pre-release only)
- `CaveRun.restore` integration

## Acceptance

- [ ] Decoding a hand-crafted v3 blob produces `RunSaveState` with v3 simulation grid exactly + all defaults above
- [ ] `sessionDigest` of restored simulation matches original v3 payload digest
- [ ] `testV3FallbackDefaults` passes: no crash, all new fields have documented defaults
- [ ] `testV1Rejected` passes: v1 Beacon Run throws `unknownFormatVersion(1)`
- [ ] `swift test --parallel -c release` passes

## Result

v3 backward compatibility implemented: `decodeRun` routes formatVersion=3 to `decodeCaveRunAsRunSaveState`, restoring v3 simulation grid exactly and supplying documented defaults for all v4 fields (progression, perks, flask, wands, wandRuntime, worldMeta, creatures, hazards). v1 (formatVersion=1) rejected via `unknownFormatVersion(1)`. Both unit tests pass in Debug and Release.

Unverified dimensions: none — all acceptance criteria covered by automated tests (testV3FallbackDefaults, testV1Rejected, full release suite green).