---
id: random-starting-wand
title: Random starting wand/spell per run seed
status: inprogress
priority: 20
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [sim-engine, gameplay]
group: cave-run
---

## Why

Every run currently starts with the same fixed wand/spell loadout, so the first minutes of a run are identical across seeds. Noita randomizes the starting wand per run. Making the initial wand seed-derived gives each run a distinct feel from the first cast while staying deterministic (same seed → same wand).

## Scope

1. **Seed-derived wand generation** in `SimulationCore` (e.g. `WandFactory.startingWand(seed:)` or similar):
   - Pick a small random spell set from the standard registry (1–3 spells, weighted toward simple projectiles)
   - Pick mana/capacity/shuffle/reload stats within sane starting ranges
   - Deterministic: pure function of the run seed (and level, if per-level)
2. **Wire into `CaveRun`**: `CaveRun.init(seed:...)` builds the starting wand from the seed instead of the current fixed default; expose it via the existing wand accessor on the session/character
3. **Keep crafting/wand-edit able to replace it** — no change to those systems, just the initial state
4. **UI**: HUD/wand bar shows the generated wand automatically (no change expected, but verify slot rendering handles any spell combination)

## Acceptance

- [ ] Same seed → identical starting wand (bit-identical spell list + stats)
- [ ] Different seeds → different starting wands (test across e.g. 64 seeds, assert not all identical)
- [ ] Starting wand is always castable (mana ≥ cost of first spell or at least one affordable spell)
- [ ] Unit test: `testStartingWand_deterministicPerSeed`, `testStartingWand_variesAcrossSeeds`, `testStartingWand_alwaysCastable`
- [ ] Replay/determinism tests still pass (`CaveRunTests.testDeterministicReplay` etc.)
- [ ] `scripts/checks.sh --full` passes

## Implementation Notes

- Use the existing seeded RNG pattern in the codebase (same one world gen uses) — do not introduce a new RNG
- Keep the pool small and Noita-like: a few projectile spells, avoid complex modifiers at start
- Document the generation ranges in `docs/interfaces/` if they become user-visible