# Debris Particles Interface

## Overview

A debris particle is one cell of matter thrown by an explosion. When a blast
destroys a cell to `.empty`, the particle carries the cell's material through
the air and puts it back into the grid.

**Conservation.** A particle lives until its material rests in an empty cell.
It is never dropped, never duplicated and never replaces other matter. Debris
flight and landing therefore never change, for any material, the total of grid
cells plus live particles.

A particle is in one of three situations:

| Situation | Condition | What it does |
|-----------|-----------|--------------|
| Flying | `lifetimeTicks > 0` | Moves ballistically and spends lifetime |
| Waiting | `lifetimeTicks == 0` | Rests at its cell's origin with zero velocity and looks for an empty cell every tick |
| Held | Its own cell is not open (frozen or evicted chunk) | Nothing; no lifetime is spent |

`y` grows upward, so gravity subtracts from `velocity.y`.

---

## Spawn Rule

**Trigger:** `Simulation.applyExplosion` destroys a cell to `.empty`. A cell
that turns into fire or steam changes in place and throws nothing, and rock that
crumbles to sand stays where it is.

A destroyed cell throws a particle when all three hold:

1. `blastRoll(at: pos, tick: tick, salt: debrisSpawnSalt) % 100 < debrisSpawnChance`
   (40%). The roll is a hash with its own salt, so it draws nothing from the
   seeded `nextRandom()` stream.
2. Fewer than `maxDebrisPerExplosion` (32) particles are flying. Waiting and
   held particles do not count.
3. Fewer than `maxLiveDebris` (512) particles are alive, waiting and held ones
   included.

A cell that throws nothing is destroyed all the same, and the next debris id
does not advance.

**Velocity (Q8):** outward from the blast origin to the cell, with
`distance = max(|dx|, |dy|)`:

- speed = `clamp(128...512, power * 128 / max(1, distance))`, 0.5 to 2 cells per
  tick
- `vx = (dx * speed + distance / 2) / distance`, `vy` likewise from `dy`
- the origin cell itself is thrown at (0, 0)

**Gravity:** `debrisGravityFactor` = 128 (0.5 cells per tick²).
**Flight time:** `debrisLifetimeTicks` = 120. **Position:**
`FixedPoint.fromCells` of the destroyed cell. Ids ascend in the blast's
y-then-x cell order.

A particle also takes its first turn in the tick that throws it.

---

## The Debris Pass

`advanceDebris` runs once per tick on one thread, after the projectile pass and
before the rigid-body pass. Particles take their turns in ascending id order and
read live cells, so a later particle sees what an earlier one put down. A
deposit goes through `set` (it wakes the chunk and marks it externally written)
and is added to the tick's moved set.

### Cells

- **Open:** inside `coordinateBounds`, in an active chunk when the tick has an
  active region, otherwise in a resident chunk.
- **Flyable:** open and holding nothing, gas or fire.
- **Restable:** open and exactly `.empty`. A material that blocks the character
  also never rests in a cell of the player's body.

### Held

A particle whose own cell is not open keeps its position, velocity and lifetime.
It resumes when its chunk is open again.

### Flight

1. `lifetimeTicks` falls by one and `age` rises by one. The target is the
   position plus the old velocity; gravity then changes the velocity.
2. If the particle's own cell is no longer flyable (liquid, powder or solid
   moved in), it starts to wait there.
3. Otherwise it walks the Bresenham line to the target cell and stops before the
   first cell that is not flyable. A diagonal step also needs one of the two
   cells beside it to be flyable, so matter never slips between two solids that
   touch at a corner.
4. When it stops, or when its lifetime ends, its material comes to rest in the
   last restable cell of the walk, the start cell included. If the walk had
   none, the particle waits in the last cell it flew into and searches in the
   same turn.

The remembered restable cell lasts for one tick's walk: a particle never goes
back to a cell it passed in an earlier tick. Flight passes gas, fire and the
player's body, but matter never comes to rest in gas or fire.

### Waiting

If its own cell is restable, the material rests there. Otherwise the particle
searches from its cell:

- The **region** is every open cell connected to it through cell edges that
  holds liquid, powder, gas or fire. For a material that blocks the character,
  the empty cells of the player's body belong to the region too. The particle's
  own cell belongs to it whatever it holds.
- The result is the restable cell beside the region with the smallest
  `|dx| + |dy|` from the particle; of equally near cells the highest, then the
  leftmost. It does not depend on the order in which the region is visited.
- With a result, the material rests there in this tick. Without one the particle
  is **sealed** and keeps waiting.

What follows from these rules:

- Waiting matter surfaces in one tick, through any amount of liquid and powder,
  and never through a solid. The rise is not seen.
- A particle whose own cell turned solid around it may leave on either side of
  that solid.
- Pools that join under a wall are one region, so matter may surface in the
  other pool when that surface is nearer.
- Waiting matter passes a wall of loose powder, however thick.
- Solid matter such as rock comes to rest on a liquid's surface. It is a static
  cell there and does not sink.
- A sealed particle stays in `SimulationSnapshot.debris` and is drawn at its
  cell.
- A particle caught in the middle column of a boss door when it seals has wall
  on all sides, so it stays waiting and holds one of the 512 slots.

A particle waits for one of two reasons only:

1. **No reachable restable cell:** a sealed pocket, a liquid surface with no
   empty cell beside it, a gap that is only diagonal, an exit that lies beyond a
   frozen or non-resident chunk, or, for a material that blocks the character,
   only body cells empty.
2. **The tick's search budget is spent** (below).

Every waiting particle is tried again each tick from the particle list, so an
opened pocket needs no wake-up.

### Search cost and budget

`DebrisSurfaceSearch` fills the region on 64-bit row masks. Its unit of work is
a **row piece**: the cells of one chunk row entered in one step.

- The pieces of successful searches add up over the pass. Once the sum reaches
  `debrisSearchRowsPerTick` (16,384), no further search starts in that tick. A
  search that started always finishes.
- A sealed region is remembered for the rest of the pass. Later searches do not
  enter it, and a particle that starts in it is sealed at no cost. Blocking and
  non-blocking materials share the memory, except where a body cell seals the
  region for blocking materials only.
- Sealed searches are not charged, so sealed particles never hold up others.

Masks, sealed regions and the budget sum live within one pass. They are never
saved or digested.

**Work bound.** With E the pieces of all open cells, a pass enters at most
`3E + 16,384 + 512` pieces. The 9 x 9 active chunks of a streamed run hold
E = 5,184 pieces when fully flooded, which makes 32,448. E grows with the
separate pieces per chunk row, up to 32, so a flooded maze of one-cell shafts
costs many times more. Milliseconds are measured, not guaranteed; the figures
are in [PLAN.md](../../PLAN.md#consequential-decisions).

### Tick bound

In every tick in which some waiting particle can reach a restable cell, at least
the one with the lowest id comes to rest. A waiting particle that can reach one
in each tick therefore rests within r ticks, where r is the number of live
particles with an id up to and including its own.

Flight takes at most 120 ticks. A blast with no older debris around has put back
every particle that can reach an empty cell within 120 + 32 = 152 ticks of the
throw. With older debris the bound is 120 + r, with r at most 512. Ticks spent
held do not count.

### Caps

- 32 limits what blasts throw, not what exists: more than 32 particles may fly
  at once when held chunks open again.
- Held and waiting particles use the 512 cap. While sealed or held particles
  fill it, blasts throw no debris. Live particles are never dropped.

---

## Snapshot and Digests

`SimulationSnapshot.debris: [DebrisParticleSnapshot]` publishes every live
particle, flying, waiting and held, with id, material, position, velocity,
gravity factor, `lifetimeTicks` and `age`.

`SimulationSnapshot.digest` covers the world and leaves debris out. The run
digests, `CaveRun.sessionDigest` and `StreamedRun.stateDigest`, always fold it,
also when there is none; only the boss encounter of a `CaveRun` level follows it
([word layout](snapshots-digest.md#debris-words)).

---

## Save Format

Cave Run and streamed run saves carry every particle and the next debris id
([debris block](save-format.md#debris-block)), so a restored run continues each
flight and each wait where it was. Beacon Run saves and the world-only blob of
`Simulation.encodedCaveRun`, which only tests use, carry no debris.

---

## Presentation

`FixturePixels.rasterize` draws debris after the projectiles and before the
blast flash, so the flash is on top:

- Each particle is one pixel at its cell, in
  `FixturePixels.materialColor(particle.material)`.
- `materialColor` is 0xAABBGGRR (memory R, G, B, A), the cell palettes' byte
  order; consumers decode it only through `FixturePixels`
  (`decodeMaterialColor`, `storeRGBA`).
- Pixels outside the viewport are clipped. There is no animation or shimmer.

The same snapshot always gives the same bytes.

---

## Constants

```swift
public let debrisLifetimeTicks: UInt16 = 120
public let debrisGravityFactor: GravityFactor = 128
public let maxDebrisPerExplosion: Int = 32
public let maxLiveDebris: Int = 512
public let debrisSpawnSalt: UInt64 = 0xdeadbeefcafebabe
public let debrisSpawnChance: Int = 40
let debrisSearchRowsPerTick = 16_384   // internal
```

---

## Non-Goals

- Debris from other sources (digging projectiles, creature, character and fall
  impacts).
- Collisions between particles.
- Smoke and spark effects that carry no material.
- A visible rise of matter that surfaces from a liquid.
