---
id: gas-ignition-sweep-tests
title: Gas ignition sweep fixture tests
status: todo
priority: 53
complexity: 4
track: noita
depends: [gas-ignition-sweep-kind]
blocked-by: []
areas: [sim-rules]
runner: claude
group: world-dynamic-events-gas
---

## Why

Deterministic fixture tests for `gasIgnitionSweep` event. Verifies the event fires correctly, explosions occur at flammable cells with 35% probability, chain depth cap of 3 is respected, biome weights apply, viewport proximity works, and digests are stable across runs.

## Scope

### Files to create
- `Tests/SimulationCore/WorldEventGasIgnitionSweepTests.swift` — new test file

### Test cases
1. **`testGasIgnitionSweepFiresAtFlammables`** — Seed a run with known flammable layout (pitch, oil, blood, gunpowder) in a 16×16 region. Trigger event manually via scheduler test hook. Verify `pendingExplosions` enqueued at correct positions matching seeded RNG rolls.

2. **`testGasIgnitionSweepIgnitionProbability`** — Same seed, count explosions over 100 runs with different event seeds (or advance to multiple events). Verify ~35% of flammable cells ignite (within statistical bounds for deterministic RNG).

3. **`testGasIgnitionSweepExplosionCap`** — Dense flammable region (all 256 cells flammable). Verify exactly 16 explosions enqueued (hard cap).

4. **`testGasIgnitionSweepChainDepthCap`** — Region with gunpowder chain (gunpowder → explosion → neighboring gunpowder). Verify total processed explosions ≤ 3 (dedicated cap for this event type) even though global `maxChainDepth = 8`.

5. **`testGasIgnitionSweepExplosionPower`** — Verify `ExplosionInput.power == 50` so heat falloff reaches pitch (100), oil (80), blood (60) thresholds at distance 1-2. Verify `power - hardness > 0` for oil (5) and blood (5).

6. **`testGasIgnitionSweepDigestStable`** — Same seed, 600 ticks, two in-process runs → identical digests at ticks 1, 300, 600.

7. **`testGasIgnitionSweepBiomeWeights`** — (Requires `gas-ignition-sweep-biome-affinity`) Collapsed Mine generates more events than Frozen Vault over 600 ticks.

8. **`testGasIgnitionSweepViewportProximity`** — (Requires `gas-ignition-sweep-viewport-proximity`) Event region center within ±1 chunk of active chunks.

9. **`testGasIgnitionSweepChunkEdges`** — Region crosses chunk boundary; all flammables in both chunks scanned.

10. **`testGasIgnitionSweepEmptyRegion`** — Region with no flammables → zero explosions, no crash.

11. **`testGasIgnitionSweepGunpowderIncluded`** — Gunpowder cells included in scan (contact-explodes), steam cells excluded (not flammable by heat).

### Non-Goals
- Visual/HUD tests (handled by `world-dynamic-events-hud`)
- Performance benchmarks (separate perf goal if needed)

## Acceptance

- All 11 tests pass in `swift test --parallel -c release`
- Tests are deterministic (no flakes over 10 runs)
- Tests cover all acceptance criteria from sibling sub-goals
- No new test infrastructure required (uses existing `CaveRun` fixture pattern)

## Result