---
id: player-body-splash
title: Falling into water or onto sand throws material
status: inprogress
priority: 9
complexity: 8
track: noita
depends: [debris-matter-conservation]
blocked-by: []
areas: [character, sim-rules, persistence-core]
runner: claude
group: ragdoll-world-interaction
---

## Why

PLAN.md pillar 1 (living material world) and pillar 5 (the player and their tools): a body hitting water or sand
should displace it visibly. No command moves cells today (erase plus paint does not conserve matter and eats the
148-command cap).

## Scope

Files: `Session/Simulation.swift`, `Session/StreamedWorld.swift`, `Session/CaveRun.swift`,
`Session/StreamedRun.swift`, both save codecs, `SandboxScenarios`, the interface docs.

- One primitive that throws material (a cell rectangle, a Q8 impulse, a cell limit): in a serial step before the
  material pass it empties each eligible cell and starts a debris particle carrying it, in a fixed y-then-x order.
  Direction variation comes from `blastRoll` with a new salt; the material RNG stream is untouched. It has its own
  capped queue and uses none of the 148 commands. Cells in non-resident chunks are not eligible. Only cold cells
  are thrown; hot ones stay.
- Two triggers, both read from the authoritative 5x9 box (not ragdoll joints): entering water or oil above a speed
  threshold throws surface cells up and outward; a hard landing on sand throws cells beside the feet, never the
  cells supporting the box. Strength scales with impact speed up to a cap. Lava and acid do not splash.
- A dead character starts no splash, in either run type. `StreamedRun` stops advancing the character once dead and
  keeps its landing flags, so the trigger must not read them again.
- Throws have their own live-particle limit: a splash in flight never stops explosion debris from spawning.
- Cave Run applies a throw queued after `character.advance` on the next tick, so the queue is saved; a streamed step
  that throws an error leaves no queued throw behind.
- Bump `rulesVersion` and the save and streamed format versions from whatever `main` holds then (and
  `digestVersion` if the queue is digested).

Non-goals: buoyancy (`character-liquid-buoyancy`), wading wakes, footstep scattering, creatures and rigid bodies
(`entity-entry-splash`), kick impulses, ragdoll joints, splash sound.

## Acceptance

- A plain jump or a short drop into a pool raises thrown cells at least 4 cells above the surface; so does a long
  fall. The spec fixes the minimum cell count and tick bound and tests assert them.
- A hard landing on sand raises thrown cells at least 4 cells above the surface.
- Walking, standing, slow entry and a plain jump on flat sand throw nothing.
- For water and sand, grid cells plus in-flight particles is unchanged from throw to rest.
- Explosion debris still spawns while a splash is in flight.
- 148 spell commands in the same tick all still apply.
- A dead character starts no splash in Cave Run or a streamed run.
- Replay is identical across worker counts, across a save between queuing and applying a throw, and at negative
  coordinates. A throw at a non-resident edge moves only resident cells.
- A new showcase scenario shows a fall into water and a landing on sand; a test confirms both splashes within the
  time box, and the MP4 path is part of the QA evidence.
