---
id: debris-matter-conservation
title: Debris never loses the cell it carries
status: inprogress
priority: 9
complexity: 8
track: noita
depends: []
blocked-by: []
areas: [sim-rules, persistence-core]
runner: claude
group: ragdoll-world-interaction
---

## Why

PLAN.md pillar 1 (living material world): what a blast throws into the air must come down again. Today a debris
particle collides only with `blocksCharacter` cells, so it flies through water; it is dropped when its impact cell
and all 8 neighbours are full; its fallback tries the three cells with lower y first, so it can end up beyond a
one-cell floor; and every save discards the particles in flight. `player-body-splash` moves cells through these
particles, so they must conserve matter first.

## Scope

Files: `Session/Simulation.swift` (`advanceDebris`), `Entities/DebrisParticle.swift`,
`Session/SimulationSnapshot.swift`, `Persistence/SaveCodec.swift`, `Persistence/StreamedRunCodec.swift`,
`Persistence/StreamedRunSaveLimits.swift`, `docs/interfaces/debris-particles.md`, `docs/interfaces/save-format.md`.

- A particle comes to rest in the last empty cell on its path before liquid, powder or solid. Gas does not stop it.
  Lifetime expiry follows the same rule.
- With no room it stays alive and retries. A submerged particle must still find its way back into the grid; the spec
  names the rule (for example, the first empty cell up its column).
- It stops at the edge of the active or resident region instead of being written into a chunk that drops it.
- A blocking material is never deposited inside `ownerBodyCells`.
- Particles waiting for room do not count against the 32-particle explosion spawn limit. The total stays bounded by
  the 512 cap, and reaching it refuses new spawns (never truncates live particles).
- Particles in flight enter `sessionDigest` and both save formats. Bump `rulesVersion`, `digestVersion`, the save
  format versions and the streamed format version from whatever `main` holds then; old saves are rejected, per the
  existing no-migration policy. `StreamedRunCodec` does not check `rulesVersion`, so its format bump is what rejects
  old streamed saves.
- Fix the interface doc where it disagrees with the code (it describes an `activeChunks` gate that `advanceDebris`
  does not have).
- Re-record replay goldens and scenario fingerprints that move, and state why in `## Result`.
- Update one existing explosion showcase scenario so debris lands in water.

Non-goals: new debris spawners, debris looks, the 40% debris chance, saving projectiles or rigid bodies, throwing
material from a body (`player-body-splash`).

## Acceptance

- For a non-reacting material, grid cells plus in-flight particles stays constant from spawn to rest: over water,
  over a one-cell floor, in a full pocket, at the world edge and at a frozen or non-resident chunk edge.
- Debris never lands on the far side of a one-cell floor.
- A blast fully under water returns every spawned particle to the grid within a tick bound the spec states, while
  the pool has an empty cell above.
- With 32 particles waiting for room, a later explosion still spawns debris.
- At the 512 cap a new spawn is refused and no live particle is removed.
- Save and restore with particles in flight gives the same digest as the uninterrupted run, in both run types.
- Digests are identical at 1, 2 and 4 workers.
- The updated showcase scenario shows debris landing on water and staying in the world; a test confirms it within
  the time box, and the MP4 path is part of the QA evidence.

## Result

Cells a blast throws up as debris are no longer lost (cells a blast destroys without throwing them, for example
when the particle cap refuses the spawn, are still destroyed). A thrown particle comes to rest in the last empty cell before
water, sand or rock (gas does not stop it). With no room it stays alive and retries, and it stops at the edge of the
active or resident region. Particles in flight are part of the run digests and both save formats, so saving and
resuming keeps them.

Versions: rulesVersion 33, snapshot digestVersion 23, run save format 9, streamed format 6. Older saves are rejected
(no migration).

Behaviour you may notice:
- Waiting matter may come up through water or lava into a pool connected to the one it was thrown into, far from the
  blast after a long flooded tunnel.
- Waiting matter can pass a wall of loose sand or other powder, however thick (not solid rock).
- Sealed matter stays as visible particles. It counts toward the 512 live-particle cap, which can fill; new blasts
  then throw no debris until some particles return.
- Rock thrown into liquid comes to rest on the surface and does not sink.
- Submerged matter appears at the surface in one tick, with no visible rise.
- A particle caught in the middle column of a boss door as it seals stays there and keeps one of the 512 slots.

Search cost with 512 waiting particles (local Mac release, loaded machine, median ms per tick, not a gate): open pool
0.42, sealed 9 x 9 chunks 0.55 (38 before the row-mask search), corner opening 0.87. 4 ms is not guaranteed for two cases: a flooded maze of one-cell
shafts (open 2.02, sealed 3.13) and a fully flooded sealed 1024 x 1024 world (1.34 measured). Worst single ticks measured: 36.2 ms corner opening, 26.6 ms the 1024 x 1024 world, 12.7 ms maze.

Changed old tests: debris that had no free neighbour now waits instead of being dropped
(`testBombDebrisWithEveryNeighbourFullWaitsInsteadOfVanishing`); the particle-motion tests in `DebrisParticleTests`
became state tests, with landing behaviour covered by `DebrisConservationTests`;
`testDebrisPerTickCapTruncation` became `testExplosionThrowsDebrisUpToTheFlyingLimit`; saves now keep debris in
flight; bomb blast tests expect no lost cells.

Moved goldens and fingerprints: run digests now always fold the debris state and the new version word, which moves
every golden and scenario fingerprint. With the debris words removed, 40 of 47 fingerprints match `main`; the other
7 are blast scenarios whose end state differs because thrown matter now lands: `bomb-crater` (also gained a water
pool), `explosion-blast-shape`, `explosion-brush-craters`, `explosion-propagation`, `nested-payload-chain`,
`painted-blast-creature-reach`, `timer-payload-bomb`. That control did not cover the slow cross-seed and creature
relations save hashes. `payload-speed-up`, added to `main` while this goal was open, was recorded again too; it
throws bombs and was not part of that control, so whether its move is only the digest words is not checked.

`explosion-blast-shape` also behaves differently: a thrown grain of gunpowder lands on fire and flashes at tick 36,
so the scenario runs 99 ticks instead of 96.

Showcase: `bomb-crater` now throws sand into a water pool. The landing is a single small grain and easy to miss.

Not verified: iPhone behaviour and performance; in-app rejection of an old save (code and unit tests only); material
counts come from tests, not from captures; with real blasts, worker counts were compared for flying debris only
(waiting debris is compared with hand-placed particles).
