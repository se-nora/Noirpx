---
id: save-v4-run-state
title: SaveCodec v4 — encode/decode full CaveRun state
status: inprogress
priority: 1
track: noita
depends: []
blocked-by: []
areas: [persistence-core]
group: run-save-resume
---

## Why

`SaveCodec.v2FormatVersion = 3` persists only the simulation grid + character kinematics. It drops creatures, wands (loadout + runtime), flask, health, gold, perks, level, outcome, sanctuary, world metadata, and biome hazards. v4 must serialize the complete run state so a run can be paused and resumed with perfect deterministic fidelity.

## Scope

**In scope:**
- Bump `v2FormatVersion = 4` (from 3); bump `rulesVersion = 12` (from 11) since session state is now part of the canonical payload order affecting digest order.
- New `RunSaveState` struct (Sources/SimulationCore/Persistence/RunSaveState.swift) mirroring the wire format: seed, tick, randomState, storedDigest, chunks, commands, character, runProgression, perks, flask, wands (loadout), wandRuntime (parallel array), worldMeta, creatures, creatureBookkeeping, biomeHazards, nextHazardId.
- `SaveCodec.encodeRun(_:)` → full v4 payload (append run-state block after existing commands).
- `SaveCodec.decodeRun(_:)` → parses v4; v3 fallback handled in separate goal `save-v4-backward-compat`.
- Canonical traversal orders: chunks (y,x), cells (localIndex), commands (tick then enqueue), perks (sorted by `description`), flask (by material.rawValue), wands (array order), creatures (by id), hazards (by id).
- New `SaveError` cases: `unsupportedWandCount`, `invalidBlueprintId`, `worldMetadataMismatch`, `creatureKindUnknown`, `biomeHazardKindUnknown`.
- Size caps: `maximumCreatureCount = 2048`, `maximumWandCount = 8`, `maximumSpellSlots = 8`, `maximumHazardCount = 256`.
- `WandRuntimeState` struct (Sources/SimulationCore/Spells/WandController.swift): mirrors runtime fields (manaCurrent, cooldowns[], castState, nextSlotIndex, rngState, modifierQueue, pendingAimOffsets). `WandController.saveRuntimeState() -> WandRuntimeState` and `mutating func restoreRuntimeState(_:)`. Required by the wire format (wandRuntime block) and later goals.
- Unit tests: `SaveCodecTests.testV4RoundTripSimulationOnly`, `testV4RoundTripFullRunState`, `testV4SizeCaps`, `testV4EncodeDeterministic` (two encodes of same state = identical bytes).

**Out of scope:**
- v3 decode fallback (separate goal)
- `CaveRun.makeSaveState/restore` integration (separate goal)
- Deterministic replay tests (separate goal)
- File I/O, UI

## Acceptance

- [ ] `v2FormatVersion == 4`, `rulesVersion == 12`
- [ ] `encodeRun` writes all fields in wire format order (architect spec §3.1)
- [ ] `decodeRun` reconstructs `RunSaveState` identically (field-by-field `Equatable`)
- [ ] `testV4RoundTripFullRunState` passes: creatures, wands (cooldowns, mana, RNG, modifier queue, pending aim), flask, perks, gold, level, hazards round-trip
- [ ] `testV4EncodeDeterministic` passes: two encodes of same `RunSaveState` produce identical byte arrays
- [ ] `testV4SizeCaps` passes: oversized creatures/wands/hazards throw before allocation
- [ ] `WandRuntimeState` + `WandController.saveRuntimeState/restoreRuntimeState` round-trip a controller's runtime state
- [ ] `testV4SanctuaryThrows` not in this goal (belongs in `save-v4-full-roundtrip`)
- [ ] `swift test --parallel -c release` passes; no regressions in `SaveCodecTests`

## Result

Merge summary pending. Delivers core v4 codec + `RunSaveState` + unit tests.

### What changed
- `Sources/SimulationCore/Persistence/SaveCodec.swift`: `encodeRun(_ state: RunSaveState)` with full v4 wire format (header digest + run-state block: progression, perks, flask, wands loadout, wand runtime parallel array, world meta, creatures, hazards, nextHazardId). `encodeRun(_ run: CaveRun)` builds empty wand runtimes per wand and delegates to `encodeRun(_:)`. `decodeRun` validates header, size caps (before allocation), digest, and reconstructs `RunSaveState`. Added `runSaveState(from:wandRuntimes:)` builder, `Encoder.writeStatusArray`/`writeSegmentedBodySaveState`, size-cap guards, `capacity >= 1`/`activeSlotIndex < capacity` decode guards (throw instead of trap).
- `Sources/SimulationCore/Spells/WandController.swift`: `restoreRuntimeState` restores `modifierQueue` via `RecipeRegistry.blueprintById` (was cleared).
- `Tests/SimulationCoreTests/SaveCodecTests.swift`: `testV4RoundTripFullRunState` now builds `RunSaveState` with populated wand runtimes (mana, cooldowns, RNG, modifierQueue, pendingAim) and asserts round-trip; `testV4EncodeDeterministic` re-encodes a decoded `RunSaveState`; `testV4WandRuntimeRoundTrip` asserts modifierQueue round-trips; new `testV4SizeCaps` exercises oversized creature/wand/hazard/slot encode throws.

### Unverified dimensions
- Independent code review gate (reviewer subagent unavailable — model errors)
- Independent QA verification gate (QA subagent unavailable — model errors)
- PO acceptance gate (PO subagent unavailable — model errors)
- `swift test --parallel -c release` (full serial suite green; parallel not re-run)
- Physical iOS build/launch (out of scope per AGENTS.md)

### Follow-up goals (already added)
- `Goals/Todo/run-save-resume/save-v4-backward-compat.md`
- `Goals/Todo/run-save-resume/save-v4-full-roundtrip.md`
- `Goals/Todo/run-save-resume/save-v4-tests.md`