---
id: world-dynamic-events-debris-tests
title: Debris shower fixture + deterministic digest tests
status: todo
priority: 52
complexity: 4
track: noita
depends: [world-dynamic-events-debris]
blocked-by: []
areas: [sim-engine]
runner: claude
group: world-dynamic-events
---

## Why

The `fallingDebrisShower` event touches spawn geometry, the rigid-body command
budget, the body-count cap, and the digest. Its correctness is only visible in
end-to-end runs: bodies must actually appear, fall, collide, and despawn, and
replay must be byte-identical for a given seed. This goal adds the fixture and
deterministic tests that lock those behaviors so later event work cannot
silently regress them.

## Scope

### Files to create

- `Tests/SimulationCoreTests/WorldDynamicEventsDebrisTests.swift`

### Fixture

- Seeds: 42 (primary), 64 (variance).
- World: 256×128, 600 ticks, no player input.
- Build two independent `CaveRun(seed: 42, ...)` instances and advance them in
  lockstep; capture `simulation.snapshot` each tick.
- Helper `rigidBodies(in snapshot: SimulationSnapshot) -> [RigidBodySnapshot]`.

### Test cases

1. `testDebrisShowerKindExists` — `WorldEventKind.allCases` contains three
   cases including `.fallingDebrisShower`.
2. `testDebrisShowerPlanGeneration` — `generatePlan` yields at least one
   `.fallingDebrisShower` entry for seeds 42 and 64 at 256×128 over 600 ticks.
3. `testDebrisShowerDeterministicParams` — same seed → identical
   `triggerTick`, `center`, `radius`, `intensity` across two `CaveRun`
   instances.
4. `testDebrisShowerClearance` — across seeds 1, 2, 3, 4, 42, 64, 100, 200 at
   256×128 and 512×256, every debris `center` is in-bounds and Chebyshev
   distance ≥ 6 from the spawn pad and goal.
5. `testDebrisShowerSpawnCommands` — at a known `triggerTick`, inspect the
   queued entity commands for `currentTick + 1`: count is `8 * intensity` (or
   fewer when a column lacks a ceiling) and each spawn has the computed size,
   negative-`y` velocity, `mass == 256`, `restitution == 64`,
   `lifetimeTicks == 120`, and strictly increasing IDs.
6. `testDebrisShowerCeilingGeometry` — for every spawned body, its AABB lies
   entirely in previously empty space and its top edge sits directly under a
   `blocksCharacter` cell (i.e. origin `y == ceilingY - height`).
7. `testDebrisShowerFallAndCollide` — 60 ticks after spawn: at least one body
   rests on terrain (velocity (0, 0) with a blocking cell directly under it) and
   the published `rigidBodies` snapshot is non-empty while the event is live.
8. `testDebrisShowerDespawnAtLifetime` — `lifetimeTicks + 5` ticks after
   spawn: no shower body remains and the body count returns to its pre-event
   level.
9. `testDebrisShowerBudgetCap` — a scripted plan demanding 300 bodies enqueues
   ≤ 256 spawn commands, and a tick never advances more than 256 bodies (the
   cap keeps the lowest IDs, so the newest IDs are dropped first).
10. `testDebrisShowerDeterministicDigest` — two `CaveRun(seed: 42)` runs
    produce identical `snapshot.digest` at ticks 1, 300, 600 (the digest
    includes rigid-body state).
11. `testDebrisShowerNoMaterialRNGPerturbation` — an events-enabled run and an
    empty-plan run have equal material-only digests until the first event
    tick (scheduler uses its own salted RNG stream).
12. `testDebrisShowerScriptedEdgeRegion` — a hand-built `WorldEventPlanEntry`
    with `center` near `Simulation.coordinateBounds.upperBound` and negative
    `x` clamps the ceiling scan, spawns only in-bounds bodies, and does not
    throw. (A scripted entry is required because plan generation keeps targets
    clear of the world edges.)
13. `testDebrisShowerSeedVariance` — seed 42 vs 64 produce different
    `worldEventPlan` content (at least one differing `triggerTick`, `kind`, or
    `center`).
14. `testDebrisShowerHypothesisNoCeiling` — a scripted entry over open sky
    (no ceiling within `debrisShowerCeilingScanLimit`) enqueues zero spawns and
    does not crash or stall.

## Acceptance

All criteria run in the default fast tier (`swift test --parallel -c release`,
≤ 60 s warm wall, no individual test > 3 s):

1. All 14 test cases pass.
2. `swift test --parallel -c release` completes ≤ 60 s warm with 0 tests > 3 s.
3. No flakiness: the debris test class passes three runs in sequence.
4. Tests exercise `WorldEventScheduler.generatePlan`, `advanceWorldEvents`,
   `handleFallingDebrisShower`, `Simulation.enqueueEntityCommand`, and
   `advanceRigidBodies`.

## Non-Goals

- Biome-specific or viewport-proximity variations
- HUD banner rendering
- Performance benchmarks
- Cross-device or cross-version digest comparison
- Body material/visual assertions (rigid bodies have no material)

## Result

(Not yet delivered.)
