---
id: world-dynamic-events-debris
title: Falling debris shower — event kind, spawn, and physics
status: todo
priority: 51
complexity: 6
track: noita
depends: [world-dynamic-events-scheduler, boss-arena-daily-seeds, draw-rigid-bodies, rigid-body-blast-impulse-scale]
blocked-by: []
areas: [sim-rules, sim-engine]
runner: claude
group: world-dynamic-events
---

## Why

Adds the `fallingDebrisShower` world event: at a scheduled tick, rigid bodies
spawn just under the ceiling of a target region, fall under gravity, collide
with terrain, and despawn after a lifetime. Unlike the material-write events
(`caveIn`, `floodPulse`), this uses the existing rigid-body entity pipeline
(`RigidBodyCommand.spawn` + `advanceRigidBodies`) so the shower is genuine
physics, not painted cells. The player sees rock-like bodies drop and bounce
through nearby caves, which reinforces the "world feels alive" direction
without adding new physics, materials, or rendering work. Drawing the bodies is
`draw-rigid-bodies`, which merges first: today nothing draws a rigid body.

This is the smallest delivery that produces falling debris. It merges the
rules work (event kind + plan generation) with the engine work (ceiling scan +
spawn command enqueueing) into one goal so there is no intermediate no-op
state. Deterministic companion tests live in
`world-dynamic-events-debris-tests`.

## Scope

### Files to edit

- `Sources/SimulationCore/Session/WorldEventScheduler.swift` (created by
  `world-dynamic-events-scheduler`) — add the `fallingDebrisShower` case to
  `WorldEventKind` and generate plan entries for it.
- `Sources/SimulationCore/Session/WorldEventAdvance.swift` (created by
  `world-dynamic-events-scheduler`) — implement `handleFallingDebrisShower`.
- `Sources/SimulationCore/Session/Simulation.swift` — add
  `internal mutating func allocateNextRigidBodyId() -> UInt64` that increments
  the existing private `nextRigidBodyId` (line ~174) and returns the new ID.
  `nextRigidBodyId` is private, so the event handler cannot read/assign it
  directly; this is the minimal accessor.

### 1. Event kind

```swift
public enum WorldEventKind: UInt8, Sendable, CaseIterable {
    case caveIn = 0
    case floodPulse = 1
    case fallingDebrisShower = 2  // NEW
}
```

### 2. Plan generation

Extend `WorldEventScheduler.generatePlan` so some entries emit
`kind == .fallingDebrisShower`:

- All decisions draw from the scheduler's salted `SplitMix64` stream only.
  Do **not** call `Simulation.nextRandom()`; event scheduling must not perturb
  the material RNG stream.
- Entry carries `triggerTick`, `kind`, `center` (in-bounds cell), `radius`
  (region half-width, 4...8), and `intensity` (1...3).
- Clearance: `center` is Chebyshev distance ≥ 6 from the spawn pad and the
  shaft goal (reuse the existing clearance check). Entries are in-bounds.
- Plan is generated at `CaveRun.init` for the level and is deterministic for a
  given seed.

### 3. Handler: `handleFallingDebrisShower`

Runs inside `advanceWorldEvents` (scheduler slice), which sits **at the top of
`CaveRun.advance`, before `simulation.advance`**. Enqueue spawn commands for
`simulation.currentTick + 1` so bodies enter the world on the
`simulation.advance` that immediately follows.

Parameter computation from `event.intensity`:

- `bodyCount = 8 * intensity` (8, 16, 24)
- Size mix (deterministic via the salted RNG): intensity 1 → all `1×1`;
  intensity 2 → 50% `1×1`, 50% `2×2`; intensity 3 → 33% each `1×1`, `2×2`,
  `3×3`.
- `velocity = FixedPoint(x: 0, y: -debrisShowerVelocityBase * (1 + intensity))`
  (downward; `+y` is up and gravity is `-y`).
- `mass = 256` (1.0 Q8), `restitution = 64` (low bounce),
  `lifetimeTicks = 120`, `angle = 0`, `angularVelocity = 0`.
- Rigid bodies carry **no material identity** — `RigidBodyCommand.spawn` and
  `RigidBodyEntity` have no material field. Do not add one this slice.

### 4. Ceiling scan and spawn geometry

- Candidate columns: every integer `x` in
  `[event.center.x - radius, event.center.x + radius]`.
- Shuffle column order with the salted RNG (deterministic; no material RNG
  consumption), then take the first `bodyCount` columns that yield a ceiling.
- For each column, scan **upward** (`+y`) from `center.y` (clamped to
  `Simulation.coordinateBounds`) up to `debrisShowerCeilingScanLimit = 64`
  cells for the first cell whose `simulation.materialForGameplay(at:)`
  `.blocksCharacter` is true. Set `ceilingY` to that row.
- Spawn origin is the AABB min corner: `(x, ceilingY - bodyHeight)`, i.e. the
  body hangs directly under the ceiling. A body of height `h` occupies rows
  `[ceilingY - h, ceilingY - 1]`. (Using `ceilingY + 1` would place it inside
  or above the ceiling.)
- If a column has no ceiling within the scan limit, skip it (fewer bodies is
  acceptable; the event still fires).
- Validate the origin/max corner against `Simulation.coordinateBounds` before
  enqueueing; skip a body that would be out of bounds (do not let
  `enqueueEntityCommand` throw and abort the whole event).

### 5. Command enqueueing and budgets

- IDs: `id = simulation.allocateNextRigidBodyId()` per body, in spawn order.
  This keeps IDs globally monotonic and unique across all future spawners.
- Enqueue each body with
  `try simulation.enqueueEntityCommand(.spawn(...), forTick: simulation.currentTick + 1)`.
- `Simulation.maxEntityCommandsPerTick = 256` (public) silently drops excess
  commands; `advanceRigidBodies` caps active bodies at `maxRigidBodiesPerTick`
  (256) keeping the **lowest** IDs. Debris gets the newest (highest) IDs, so if
  older bodies fill the cap, debris truncates first. This ordering is
  acceptable and must be documented in the test that exercises the cap.
- Intensity 3 (24 bodies) is far under both budgets.

### 6. Lifetime / despawn

`advanceRigidBodies` already decrements each body's remaining `lifetimeTicks`
and removes it when the lifetime is exhausted. No new despawn code is needed;
the handler only sets `lifetimeTicks = 120`.

## Acceptance

All criteria run in the default fast tier (`swift test --parallel -c release`,
≤ 60 s warm wall, no individual test > 3 s).

1. **Kind + plan**: `WorldEventKind.allCases` contains three cases including
   `.fallingDebrisShower`; `generatePlan` produces at least one debris-shower
   entry for seeds 42 and 64 at 256×128 over 600 ticks.
2. **Deterministic params**: same seed (42) → identical `triggerTick`,
   `center`, `radius`, `intensity` for debris entries across two independent
   `CaveRun` instances.
3. **Clearance + bounds**: on the five daily seeds (`DailyWorld.seeds`) at
   256×128 and 512×256, every debris entry `center` is in-bounds and outside
   Chebyshev distance 6 of the spawn pad and goal.
4. **Spawn execution**: at a known `triggerTick`, `RigidBodyCommand.spawn`
   commands are enqueued for `currentTick + 1` with the computed size,
   velocity, mass, restitution, lifetime, and sequential IDs; count matches
   `8 * intensity` or fewer when columns lack a ceiling.
5. **Physics**: 60 ticks after spawn, at least one body rests on terrain
   (velocity (0, 0) with a blocking cell directly under it) and the published
   `rigidBodies` snapshot is non-empty.
6. **Despawn**: `lifetimeTicks + 5` ticks after spawn, all shower bodies are
   gone and the body count returns to its pre-event level.
7. **Deterministic digest**: two independent `CaveRun(seed: 42)` runs produce
   identical `SimulationSnapshot.digest` at ticks 1, 300, 600 (digest includes
   rigid body state).
8. **RNG isolation**: with events enabled versus an empty plan, the
   material-only digest stays equal until the first event tick.
9. **Budget**: a synthetic request of 300 bodies enqueues ≤ 256 spawn
   commands, and `advanceRigidBodies` processes ≤ 256 bodies (lowest IDs kept).
10. **Default tier green**: `swift test --parallel -c release` ≤ 60 s warm,
    0 tests > 3 s.

## Non-Goals

- Rigid-body material or visual identity (none exists; not added here)
- Player damage from falling bodies
- Rotation/torque integration, angular motion, body-vs-body collision
- HUD banner (separate `world-dynamic-events-hud`)
- Biome-affinity tuning, cross-band persistence, viewport-proximity targeting
  (separate `world-dynamic-events-biome`)
- Gas ignition interaction (separate `world-dynamic-events-gas`)
- Persisting rigid bodies in saves or digests across reloads
- Cross-version / cross-device replay determinism

## Result

(Not yet delivered.)
