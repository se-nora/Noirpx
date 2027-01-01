# Debris Particles Interface

## Overview

A debris particle is one cell of matter in the air. It carries the material of a
cell that left the grid and puts it back. `DebrisParticle.origin`
(`DebrisOrigin`) says what lifted the cell:

| Origin | Raw value | Source |
|--------|-----------|--------|
| `explosion` | 0 | A blast destroyed the cell to `.empty` ([Spawn Rule](#spawn-rule)) |
| `thrown` | 1 | A [material throw](#material-throws) lifted water, oil or sand |

The origin decides only which cap a particle counts toward. Flight, waiting,
rest, saving and drawing are the same for both.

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
2. Fewer than `maxDebrisPerExplosion` (32) explosion particles are flying.
   Waiting and held particles do not count.
3. Fewer than `maxLiveDebris` (512) explosion particles are alive, waiting and
   held ones included.

Thrown particles count toward neither limit, so a throw never costs a blast its
debris.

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

## Material Throws

A material throw lifts loose surface cells of a rectangle into the air as debris
particles. It moves matter and never makes or destroys any.

```swift
struct MaterialThrow {          // internal, as is everything in this section
    var cells: CellRect         // inclusive
    var impulse: FixedPoint     // Q8 per tick; the sign of x is outward
    var cellLimit: Int
    var matter: ThrownMatter    // liquid = 0 (water, oil), sand = 1
}
mutating func queueMaterialThrow(_ materialThrow: MaterialThrow)   // Simulation, StreamedWorld
```

**Limits** (`isWithinLimits`, a precondition of queueing): `|impulse.x|` at most
384, `impulse.y` 0 to 1,024, `cellLimit` 1 to 64, each side of `cells` at most
64.

**Queue.** `DebrisState.queuedThrows` holds the throws for the next tick, at
most `maxQueuedMaterialThrows` (4). Queueing clips the rectangle to
`Simulation.coordinateBounds`; a throw that is empty after the clip, or that
finds the queue full, is ignored. The queue is saved and is part of the run
digests. `Simulation.discardQueuedWrites()` drops it together with the queued
commands and explosions.

**Application.** `applyMaterialThrows` runs in the next tick, on one thread,
after the material and entity commands and before the material pass, and empties
the queue. Throws apply in queue order; each visits its cells by ascending y,
then ascending x. A cell is thrown when all of these hold:

1. It is open to debris (see [Cells](#cells)) and holds a material of `matter`.
2. It does not burn and is within 20 °C of its material's start temperature there
   (`maximumThrowTemperatureOffset`): hot or burning matter stays, because a
   particle carries no heat. The cell it lands in starts in the material's start
   state.
3. The cell above it is flyable by debris, so only surface cells are thrown.
4. This throw has lifted fewer than `cellLimit` cells.
5. Fewer than `maxLiveThrownDebris` (64) thrown particles are alive, waiting and
   held ones included.

Any other cell stays as it is. A thrown cell becomes `.empty` through `set`, and
its particle starts in the cell above, because a neighbouring liquid can refill
the emptied cell in the material pass of the same tick. The particle has
`debrisGravityFactor`, `debrisLifetimeTicks` and this Q8 velocity, with
`roll = blastRoll(at: cell, tick: tick, salt: materialThrowSalt)`:

- `vx = impulse.x + sign(impulse.x) * (roll % 96)`, so the spread points outward
- `vy = impulse.y + (roll >> 32) % 128`

The roll draws nothing from the seeded `nextRandom()` stream. The particle takes
its first turn in the debris pass of the same tick. With an empty queue the step
does nothing.

For what of her body moves material, see
[What of her moves material](ragdoll.md#what-of-her-moves-material).

**Source.** The only caller is the character's body splash
([when it throws and how much](character.md#body-splash)). Cave Run and streamed
runs have it.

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
  on all sides, so it stays waiting and holds a slot of its origin's cap (512
  explosion or 64 thrown particles).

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
`3E + 16,384 + 576` pieces, 576 being the live particles of both origins. The
9 x 9 active chunks of a streamed run hold E = 5,184 pieces when fully flooded,
which makes 32,512. E grows with the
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
throw. With older debris, and for a throw, the bound is 120 + r, with r at most
576. Ticks spent held do not count.

### Caps

- 32 limits what blasts throw, not what exists: more than 32 explosion particles
  may fly at once when held chunks open again.
- Each origin has its own cap, 512 explosion and 64 thrown particles, 576 in all.
  Held and waiting particles use it too.
- While sealed or held particles fill the explosion cap, blasts throw no debris
  and still destroy their cells. While they fill the thrown cap, a throw leaves
  its cells in the grid. Live particles are never dropped.

---

## Snapshot and Digests

`SimulationSnapshot.debris: [DebrisParticleSnapshot]` publishes every live
particle, flying, waiting and held, with id, material, position, velocity,
gravity factor, `lifetimeTicks` and `age`. It publishes neither the origin nor
the queued throws, which nothing outside the simulation reads.

`SimulationSnapshot.digest` covers the world and leaves debris and queued throws
out. The run digests, `CaveRun.sessionDigest` and `StreamedRun.stateDigest`,
always fold the debris with its origins, also when there is none, and the queued
throws when there are any; only the boss encounter of a `CaveRun` level follows it
([word layout](snapshots-digest.md#debris-words)).

---

## Save Format

Cave Run and streamed run saves carry every particle with its origin, the next
debris id and the queued throws
([debris block](save-format.md#debris-block)), so a restored run continues each
flight and each wait where it was and still makes a splash that was queued. The
world-only blob of `Simulation.encodedCaveRun`, which only tests use, carries no
debris.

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
public let maxLiveThrownDebris: Int = 64
// internal
let maxLiveDebrisOfAllOrigins = 576
let maxQueuedMaterialThrows = 4
let maxThrowRectSide = 64
let maxThrowImpulseX: Int32 = 384
let maxThrowImpulseY: Int32 = 1024
let materialThrowSalt: UInt64 = 0x73706c6173685f31
let debrisSearchRowsPerTick = 16_384
```

---

## Non-Goals

- Debris from other sources (digging projectiles, creatures, rigid bodies).
- Throws of materials other than water, oil and sand.
- Collisions between particles.
- Smoke and spark effects that carry no material.
- A visible rise of matter that surfaces from a liquid.
