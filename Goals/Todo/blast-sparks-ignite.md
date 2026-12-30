---
id: blast-sparks-ignite
title: Blast sparks are simulated and can ignite
status: todo
priority: 37
complexity: 8
epic: materials
depends: [particle-purpose-cleanup]
blocked-by: []
areas: [sim-rules, persistence-core, rendering]
runner: claude
refinement-costs: 2.49
refinement-costs-general-purpose: 2.35
refinement-costs-manager: 0.14
---

## Why

Owner rule (2026-12-29): particles are welcome, but each one must have a purpose and an effect in the world.
Blast-flash sparks exist only on screen. A blast itself heats only the 8 neighbours of the cells it
destroys (`Simulation.applyExplosion`), so it never lights anything beyond radius + 1. Simulated
sparks carry fire further, and the player sees which one did it. Serves PLAN.md pillars 1 and 6.

## Scope

**State.** New `Sources/SimulationCore/Entities/SparkParticle.swift` and `SparkState.swift`: live
sparks in ascending id order (id, Q8 position, Q8 velocity, remaining lifetime) and the next id.
Sparks are not debris: debris is conserved matter that lives until it rests; a spark is heat, holds
no material and vanishes. Record that in PLAN.md. They share one flight walk: extract the
Bresenham walk and its diagonal rule from `Simulation.debrisFlight` and use it for both, with debris
behaviour unchanged. The walk also reports the cell that blocked it: the next cell if it is not
flyable, else, for a refused diagonal step, the cell beside it in x. The world edge or a chunk that is
not active is no hit. All numbers below are named constants beside the type.

| Rule | Value | Reason |
| --- | --- | --- |
| Sparks per blast | `min(24, 4 + 2 * radius)` | 10 for a gunpowder chain (radius 3), 12 for a bomb (radius 4) |
| Live cap | 128; a blast at the cap throws fewer, live sparks are never evicted | 8 chained gunpowder blasts in one tick throw 80 |
| Start | the blast origin, only if debris could fly in that cell after the blast | walls that survive the blast shield what is behind them |
| Direction | one of 16 fixed Q8 unit vectors, by salted hash | integer only |
| Speed | 256 to 512 Q8 (1 to 2 cells per tick), by salted hash | debris' own top speed |
| Gravity | 32 Q8 per tick | a quarter of debris: embers arc |
| Lifetime | `16 + radius` ticks | crosses its own crater, then flies on |
| Ignition chance | 25 % per flammable cell hit | several of a bomb's sparks can miss without the blast being harmless |

**Flight.** Every blast throws sparks (painted, bomb, gunpowder, creature, projectile). A spark flies
through empty, gas and fire cells and ends at the first other cell, or when its lifetime ends. It
never places, removes or moves matter. In a frozen or evicted chunk it is held like debris: position,
velocity and lifetime stand still.

**What a hit does.** The roll is a salted hash over the hit cell, the tick and the spark id, like
`blastRoll`; `nextRandom()` does not move.
- A cell with a `combustion` row (pitch, oil, blood, corpse, coal, wood): on success it is heated by its
  own `ignitionThreshold` through `MaterialBehavior.heated`, which sets it burning. The existing
  rules then decide everything, including water beside it putting it out.
- Gunpowder has no `combustion` row. On success the spark queues the explosion that
  `GunpowderBehavior` queues for a burning neighbour (radius 3, power 100).
- Any other cell: the spark just ends.

**Tick order.** A new `TickPass.sparks` runs after `flowAndContacts` and before `explosions`, so a
gunpowder explosion it queues is drained in the same tick. The queue must not outlive the tick:
`StreamedRunCodec` refuses to save a run with a queued explosion. New sparks first move one
tick after their blast.

**Digest and saves.** Sparks stay outside `SimulationSnapshot.digest`, like debris, and are folded into
`CaveRun.sessionDigest` and `StreamedRun.stateDigest`. Both codecs (`SaveCodec`, `StreamedRunCodec`)
write a spark block: next id u64, count u32, then 26 bytes per spark (id u64, position and velocity
as four i32, lifetime u16), at most 3,340 bytes. Decoding rejects a count above the cap, ids out of
order, impossible speeds or lifetimes, and cells outside the world. Bump `rulesVersion`,
`runFormatVersion` and `StreamedRunCodec.formatVersion` by one; `digestVersion` stays, because the
snapshot digest covers nothing new. No migration code.
Re-record moved goldens and scenario fingerprints and list them.

**Drawing.** The snapshot publishes sparks beside `debris`; `ParticlePass` and `FixturePixels` draw one
pixel in the spark's real cell in the blast-flash colour. Sparks add no light sources. Remove the
draw-only blast-flash emitter from `RenderFrameBuilder.computeParticleEmitters`. The flash overlay
stays, and `computeLightSources` derives the blast's light from `blastFlash` with the same id
(`UInt64.max`), position, colour, radius and intensity. If impact emitters still exist, their ids keep
starting at 1 so that no two lights share an id. The goal
that removes the last emitter producer (this one,
creature-death-droplets or projectile-impact-light-publication) also
removes `RenderParticleEmitter` and the emitter half of `ParticlePass`.

**Measure first.** The `--tick-pass` scenes exercise no explosion. Add a scene that holds the live
cap of 128 sparks and record the `sparks` pass before tuning anything.

**Docs.** PLAN.md, `docs/interfaces/debris-particles.md` (shared walk), `save-format.md`,
`snapshots-digest.md`, `materials-reactions.md`.

**Out of scope:** sparks hurting or igniting the player or creatures (they fly past bodies), electric
sparks and arcs (material-electricity), spell-impact lights (projectile-impact-light-publication).

## Acceptance

- Over 1,000 spark hits on wood from fixed seeds, 25 % ignite, within 4 percentage points. A test per
  flammable material and one for gunpowder show that a successful roll lights or sets it off.
- A flammable cell behind a solid wall that survives the blast is never ignited by a spark.
- A flammable cell more than radius + 1 cells from the blast origin (Chebyshev) ignites, and stays
  unlit in the same seed when the test clears the sparks right after the blast tick.
- Sparks change no cell's material themselves: a blast in a room of rock leaves the same cells with
  its sparks as with them cleared.
- Same-seed replay is identical, and a cave run and a streamed run saved and restored with sparks in
  flight end in the same state as the uninterrupted runs. Malformed spark blocks are rejected.
- A spark held in a frozen chunk keeps its position and lifetime and flies on when it thaws.
- Ten chained explosions never exceed the per-blast count or 128 live sparks.
- `nextRandom()` is not drawn by sparks; the debris tests pass unmodified.
- With 128 live sparks the `sparks` pass takes at most 0.25 ms P95 and the tick stays within PLAN.md's
  8 ms P95, as local figures; with none, the pass is a single empty check.
- A frame with an active flash has no `.explosion` emitter from it and the same light sources, ids
  included, as before.
- Showcase: a bomb beside, but not touching, wood or oil; a spark lights it beyond radius + 1 within
  the time box (tested). Its MP4 path is part of the QA evidence.

## Result
