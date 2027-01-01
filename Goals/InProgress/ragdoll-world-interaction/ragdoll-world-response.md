---
id: ragdoll-world-response
title: Blasts and currents move her loose parts
status: inprogress
priority: 9
complexity: 5
epic: player
depends: [ragdoll-witch-cutover, ragdoll-death-collapse]
blocked-by: []
areas: [ragdoll, character]
runner: claude
group: ragdoll-world-interaction
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): her hair, hem and, after death, limbs react to the blasts
and water around her.

## Scope

- Add an impulse on already-free joints of `RagdollBody` (`ragdoll-core` only offers one at `release`), and apply it
  from the run-owned rig that `ragdoll-publish` owns.
- Inputs: the tick's blasts and `liquidVelocity(at:)`. Both are read only. A streamed run copies the blasts before
  they are cleared (`Session/StreamedCreatures.swift`), since its rig steps after the world commits.
- After death, a streamed run keeps stepping its world, so currents and blasts keep acting on the collapsing body.
  Cave Run's world is frozen at death. In both, the collapse still finishes within its 180 steps.
- Cosmetic: no writes to cells or commands, no randomness, no version bump.
- Showcase scenario: a blast and a current moving the loose parts.

Non-goals: moving the character box (`player-knockback`), pushing material (`player-body-splash`), detaching hat or
wand (`ragdoll-attachments`), floating or buoyancy.

## Acceptance

- A blast in reach pushes free joints away from its centre; out of reach nothing changes.
- A liquid current drags free joints downstream while driven joints stay exactly on their targets.
- `sessionDigest`, encoded saves and existing scenario fingerprints are identical with the response on and off.
- Joint speed stays within the core cap and no joint ends inside terrain.
- A collapse under a constant current still finishes within 180 steps.
- The showcase scenario shows the response; a test confirms it within the time box, and the MP4 path is part of the
  QA evidence.
