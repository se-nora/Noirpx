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

## Result

Blasts and liquid currents change the velocity of her free joints: the hat tip, hair tip and hem while she lives,
every joint while she collapses. The response reads the simulation and writes nothing to it. Final constants, in
`WitchBody`: `blastReachPerRadius` 2, `blastPush` 512 Q8 per tick, `currentDragDivisor` 4, `maximumCollapseSteps` 180.

Showcase `witch-loose-parts` (86 ticks): water drains past her from tick 11 to 47, her hem is held a cell behind from
17 and hangs still from 59. A blast that misses her goes off at 61, moves her hem a cell at 63, and her loose parts
last move at 78. The tank is narrower than the world so that it drains within the time box, and the camera shows
40 cells so that a move of one cell can be seen. After the blast the hem comes to rest up to about a cell from where
it would hang without one, and stays there while she stands.

Open: her hair hardly reacts. The soft rod from the chest (stiffness 8) holds the hair tip. In the showcase it moves
at most 18 Q8 in the current and 82 Q8 (a third of a cell) in the blast, and the hat tip 60 Q8, so the showcase claims
only the hem. A steady current of 256 Q8 per tick moves the hair tip 1 Q8 to the right or 32 Q8 to the left. Softer
rods do not fix this: at stiffness 4, 3, 2 and 1 the hair tip still moves at most 2 Q8 in the current to the right (75,
96, 121 and 217 Q8 to the left). Without the rod it moves about two cells both ways, but hangs 1.6 cells from today's
rest pose. The follow-up goal `ragdoll-hair-in-currents` asks the project owner how her hair and hat tip should look
in a current.

The blasts need no copy, against the scope above. `StreamedRun.advance` steps her body before the creature step
clears `explosionDamageEvents`, and `Simulation.advance` clears the list at the start of each tick. On a dead
streamed tick the creature step returns first, so the list stays filled until the next `Simulation.advance` and a
bare `advanceCollapse()` passes no blasts. Known limit: a turn on the tick after a blast places the body anew and
drops that push.

Not verified: iPhone behaviour and performance, touch play, play in the live window, any Release launch, and how
natural the motion feels in play. Also not verified: the muted macOS app launch and close (denied by the permission
system in this pass; the macOS Debug build succeeded).
