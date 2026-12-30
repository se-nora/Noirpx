---
id: terrain-fluid-stains
title: Flying blood, oil and slime stain the terrain they hit
status: todo
priority: 38
complexity: 8
epic: materials
depends: [particle-purpose-cleanup]
blocked-by: []
areas: [sim-rules, persistence-core, rendering]
runner: claude
group: blood-droplets-stain
---

## Why

Owner rule (2026-12-29): blood "can also have additional particles, but they then should stain
whatever they hit". Today a flying fluid cell leaves no mark where it strikes. Serves PLAN.md pillars
1 and 6.

## Scope

**Where stains come from.** A debris particle of blood, oil or slime, of any origin, that is stopped in
flight by a stainable cell. So blasts and body splashes stain already, and creature droplets do once
creature-death-droplets has merged. The droplet itself still comes to rest as a fluid cell.
- `Simulation.debrisFlight` reports the cell that stopped it: the next cell if it is not flyable, else,
  for a refused diagonal step, the cell beside it in x (reuse this if blast-sparks-ignite has added it).
  The world edge or a chunk that is not active stains nothing. Stained are that cell and the two cells
  beside it along the face it hit, each only if it is stainable and open on the side the droplet
  came from: 1 to 3 cells per hit.
- Stainable = the material has the `blocksCharacter` tag, solid or powder. Liquids, gases and fire
  are not.
- A particle that is held, waiting or merely at the end of its life stains nothing.

**Storage: one bounded list per simulation, nothing per chunk.** New
`Sources/SimulationCore/World/TerrainStains.swift`: entries of cell position, fluid and host material
(the cell's material when it was stained), oldest first, with a lookup by position. Cap 2,048, about 230
full kills' worth at 9 cells each; past it the oldest stain is forgotten. Staining a stained cell
replaces its entry and makes it the newest.
Rejected: a per-cell array in `SimulationChunk`. It would add 4,096 bytes to every resident and stored
chunk and have to follow every cell write, the phased workers' included.

**When a stain goes.** A stain belongs to its position. Each tick checks the stains whose
`(x + y) & 15` equals `tick & 15`, so each one at least every 16 ticks, and removes it when:
- the cell no longer holds the host material (dug, blasted, melted, burnt away, slid off);
- water is in one of its 4 neighbours (washed off);
- the cell is burning (burnt off).
A grain replaced by another grain of the same material keeps the mark; accept that. Stains in frozen
or evicted chunks are not checked and stay. No other decay.

**Digest and saves.** Stains stay outside `SimulationSnapshot.digest` and are folded into
`CaveRun.sessionDigest` and `StreamedRun.stateDigest`. Both codecs write count u32, then 10 bytes per
stain in list order (x i32, y i32, fluid u8, host u8), at most 20,484 bytes. Decoding rejects a count
above the cap, repeated or out-of-world cells, other fluids and unstainable hosts. Bump `rulesVersion`,
`runFormatVersion` and `StreamedRunCodec.formatVersion` by one; `digestVersion` stays, because the
snapshot digest covers nothing new. No migration code.
Re-record moved goldens and scenario fingerprints and list them.

**Drawing.** The snapshot publishes the list copy-on-write, so an unchanged list costs nothing.
`ParticlePass` draws each stain under the debris as the fluid's material colour at alpha 160 of 255 over
the cell, and `FixturePixels` matches it. A stain whose host no longer matches the snapshot's cell is not
drawn, so none hangs in the air until its check. Lighting applies to it as to the cell below.

**Measure first.** Record the cost of a tick with 2,048 stains (128 checks) and of a frame with all of
them in view, before changing the check interval or the cap.

**Docs.** PLAN.md (decision, and why not per chunk), `docs/interfaces/debris-particles.md`,
`save-format.md`, `snapshots-digest.md`.

**Out of scope:** stains with rules of their own (an oil stain does not burn or make slippery), resting or
flowing liquid staining what it touches, coating the player and creatures
(material-stains-and-coatings), the unused `MaterialProperties.stainEffect`.

## Acceptance

- A blood particle thrown at a rock wall stains the cell it hits and its exposed neighbours on that
  face, no others. The same holds for floors and ceilings, and for oil and slime; water, sand and rock
  debris stain nothing.
- A stain changes no cell's material, heat or motion.
- Within 16 ticks of water touching it, of its cell being dug, or of its cell burning, the stain is gone,
  and it is not drawn in any frame after its cell changed material.
- The 2,049th stain removes the oldest.
- In a streamed run a stain survives its chunk's eviction and return.
- Same-seed replay is identical, and a cave run and a streamed run saved with stains end in the same state
  as the uninterrupted runs. Malformed stain blocks are rejected.
- A stained cell in the dark is as dark as its neighbours.
- With 2,048 stains the check adds at most 0.1 ms P95 to the tick and the tick stays within PLAN.md's 8 ms
  P95 (local figures).
- Showcase: a blast in a pool of blood or oil stains the walls, then poured water washes part of them
  clean; its MP4 path is part of the QA evidence.

## Result
