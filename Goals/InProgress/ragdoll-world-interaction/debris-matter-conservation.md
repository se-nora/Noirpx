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
