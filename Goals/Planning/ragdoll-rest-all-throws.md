---
id: ragdoll-rest-all-throws
title: Thrown ragdolls always come to rest
status: planning
priority: 45
complexity: 5
track: noita
depends: [witch-rig]
blocked-by: []
areas: [ragdoll]
runner: claude
group: ""
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): a body or wand that never rests may keep twitching on
screen and is stepped until its caller's time limit. `ragdoll-core` left a few such throws: of 600 per body, awake
after 2000 ticks on rough ground were 4 of an 11-joint figure and 1 of each wand (ground radius 64 and 300), and
on a flat floor 3 of the figure.

## Scope

- First repeat the measurement as a committed test helper, on the merged code, with the test rigs and the
  `witch-rig` witch. Setup: `RagdollTestRandom` seeds 5 and 77, 300 rounds each; per round draw cellX -25...25,
  impulse x then y -4000...4000, then facing 0...1 (0 is right); pose at cellY 30; `launch`; ground is
  `RagdollRoughThrow.isBlocked` or a flat floor at y < 0.
- Rounds that stayed awake, all seed 77 unless stated: rough figure 25, 102, 167, 258; rough wand 202; rough
  wand with radius 300 263; flat figure 55 and 227 (seed 5) and 288 (seed 77).
- Record how far the joints of an awake body move per tick, and why each body stays awake.
- If the witch rig and the wand always rest, or the movement is under 16 Q8 per tick, keep the measurement, update
  the interface doc and stop. Otherwise fix the cause in the rest or solver rules.

## Non-goals

Loosening the collision guarantees, wiring into a run, drawing, changing callers' time limits.

## Acceptance

- `## Result` lists the awake counts after 600 and 2000 ticks per rig and ground, and the largest joint movement
  per tick of every body still awake.
- Either every measured throw of the hat, both wands and the witch rests within 600 ticks and stays unchanged for
  60, or every body still awake moves each joint by less than 16 Q8 per tick.
- After a fix, the rounds listed above are regression tests.
- All existing `ragdoll-core` tests pass; a changed replay fingerprint is explained in `## Result`.
- `docs/interfaces/ragdoll.md` states the new counts.
- Step allocations stay 0; digests, saves and scenario fingerprints are unchanged.
- No showcase scenario if nothing visible is wired; otherwise `## Result` names the scenario that shows it.
