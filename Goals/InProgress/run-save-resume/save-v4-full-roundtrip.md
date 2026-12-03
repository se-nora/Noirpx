---
id: save-v4-full-roundtrip
title: CaveRun.makeSaveState / restore — full round-trip integration
status: inprogress
priority: 3
track: noita
depends: [save-v4-run-state, save-v4-backward-compat]
blocked-by: []
areas: [persistence-core]
group: run-save-resume
---

## Why

`SaveCodec` v4 encodes `RunSaveState`, but `CaveRun` is the authoritative run object holding all session state. This goal connects them: `CaveRun.makeSaveState(wandRuntime:)` assembles a complete `RunSaveState` from all `CaveRun` fields, and `CaveRun.restore(from:)` reconstructs a fully runnable `CaveRun` from a decoded `RunSaveState`. This is the integration point for save/load.

## Scope

**In scope (Sources/SimulationCore/Session/CaveRun.swift):**
- `public func makeSaveState(wandRuntime: [WandRuntimeState]) throws -> RunSaveState`
  - Assembles every authoritative field: simulation (via `simulation.makeSaveState()`), character (full `FixtureCharacter` state including `lastLandingImpactVelocity`, `levitationEnergy`, perk bools), runProgression (level, outcome, causeOfDeath, lastDamageCause, damageProtectionTimer, runStartTick, runGold, runKills, health, perkMaxHealthBonus, perkFasterManaRegenMultiplier, levelComplete, fallLimit, maxGlobalExcavations, globalExcavatedCells), perks (activePerks sorted by description), flask, wands (loadout from `wands` array), wandRuntime (passed in), worldMeta (width, height, spawn, goal, extents from `world`), creatures (full `Creature` state including segmentedBody, statuses), creatureBookkeeping (nextCreatureId, wormExcavationTotals), biomeHazards (full `BiomeHazard` state), nextHazardId.
  - **Guard:** throws `SaveError.sanctuaryActive` if `sanctuaryState != .notInSanctuary`.
  - World metadata must exactly match `CaveWorldGenerator` output for the seed/level.
- `public static func restore(from state: RunSaveState) throws -> CaveRun`
  - Regenerates `CaveWorld` from `state.worldMeta` (validate extents/spawn/goal match; cells derived from `state.chunks` non-empty entries).
  - Builds `Simulation` via `Simulation(seed:tick:randomState:worldRect:chunks:commands:)` (validates digest).
  - Restores character via `FixtureCharacter` restoring initializer.
  - Restores creatures array (sorted by id), wands array (loadout), flask, perks, runProgression fields, creatureBookkeeping, biomeHazards (sorted by id), nextHazardId.
  - Assigns `sanctuaryState = .notInSanctuary` (enforced by encode guard).
  - Returns fully initialized `CaveRun` ready to `advance()`.
- Deprecate `encodedCaveRun()` (thin wrapper calling `makeSaveState` with empty wandRuntime for legacy test compatibility).
- Deprecate `loadCaveRun(from:)` (use `restore(from:)` + assign).
- Unit tests: `SaveCodecTests.testV4SanctuaryThrows` (makeSaveState throws when sanctuary active).

**Out of scope:**
- `WandController.saveRuntimeState/restoreRuntimeState` (separate goal)
- Deterministic replay tests (separate goal `save-v4-tests`)
- File I/O, UI

## Acceptance

- [ ] `makeSaveState` assembles all fields per architect wire format (§3.1); throws `sanctuaryActive` when `sanctuaryState == .inSanctuary`
- [ ] `restore(from:)` reconstructs a `CaveRun` that is `Equatable` to original (after `makeSaveState` round-trip)
- [ ] World metadata validation: mismatch throws `SaveError.worldMetadataMismatch`
- [ ] `testV4SanctuaryThrows` passes
- [ ] `swift test --parallel -c release` passes; no regressions

## Result

Merge summary pending. CaveRun ↔ RunSaveState round-trip complete with sanctuary guard.