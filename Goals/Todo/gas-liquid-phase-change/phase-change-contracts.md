---
id: phase-change-contracts
runner: claude
title: Contract docs updates and digest/rules version bump for phase change expansion
status: todo
priority: 49
complexity: 2
epic: materials
depends: [phase-change-integration]
blocked-by: []
areas: [docs]
group: gas-liquid-phase-change
---

## Why

Phase change expansion/contraction changes simulation rules (cell counts, positions, thermal state). Contracts must document the new behavior, and digest/rules versions must bump so saves/replays are correctly rejected.

## Scope

**1. `docs/interfaces/materials-reactions.md`** — Add section "Phase change expansion/contraction":
- Expansion factor K per material (from catalog, default water=3, oil=3, acid=4, lava=4, blood=2, slime=2, magicLiquid=1)
- Expansion: liquid→gas spawns K gas cells into empty/displaceable neighbors (8-dir, rotated by x&7); source becomes gas; never overwrites solids
- Contraction: gas→liquid requires K-1 adjacent gas neighbors; source becomes liquid, neighbors become empty; deferred if insufficient neighbors
- Displaceable gases: hardness == 0 (steam, fire)
- Per-tick global cap: default 64 events/tick (catalog `maxPhaseChangeEventsPerTick`)
- Deterministic: seeded RNG only; neighbor order rotated by source.x & 7
- Digest version and rules version each go up by one from their value on `main`

**2. `docs/interfaces/snapshots-digest.md`** — Add note:
- Digest version and rules version raised for phase change expansion/contraction
- No digest layout change — existing per-cell material/thermal bytes capture new cell counts/positions

**3. Versions** — Raise `SaveCodec.rulesVersion` (`Sources/SimulationCore/Persistence/SaveCodec.swift`) and `SimulationSnapshot.digestVersion` (`Sources/SimulationCore/Session/SimulationSnapshot.swift`, which SaveCodec reads) by one each
- Old saves/replays correctly rejected via `SaveError.unsupportedRulesVersion`

**4. `Sources/SimulationCore/Materials/MaterialBehavior.swift`** — Add static accessors (delegating to catalog once it exists; hardcoded defaults for now matching catalog design):
```swift
static var expansionFactor: UInt8 { MaterialProperties.catalog[self.material].expansionFactor }
static var phasePair: (liquid: Material, gas: Material)? { MaterialProperties.catalog[self.material].phasePair }
```

## Acceptance

- materials-reactions.md documents all expansion/contraction rules with K values per liquid
- snapshots-digest.md notes version bumps
- `SaveCodec.rulesVersion` and `SimulationSnapshot.digestVersion` are each one higher than on `main` before this goal
- MaterialBehavior has static accessors for expansionFactor/phasePair
- No doc drift: blueprints are present-tense, no history/changelog

## Evidence Required

- git diff shows only the 4 files changed with documented additions
- swift build succeeds
- No test failures from version bump (SaveCodec tests handle version mismatch)