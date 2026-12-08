---
id: fall-damage-accumulation
title: Soften fall damage and reset it when the fall is braked
status: inprogress
priority: 1
complexity: 3
track: noita
runner: claude
depends: []
blocked-by: []
areas: [character, sim-rules]
---

## Why

Nora: fall damage to the player is far too high. It should be a tenth of what
it was, a fall from a very high place should still kill, damage should build up
over the fall, and braking to a safe landing speed should reset it to zero.

## Scope

- Fall damage accumulates with the distance fallen faster than the safe landing
  speed and is applied on landing.
- Reaching the safe landing speed (4 quarter-cells/tick downward or slower, for
  example by levitating) resets the accumulated fall to zero.
- Curve: one tenth of the previous 2 HP per cell beyond 24 cells, steepening
  for very high falls so that a fall inside a 512-cell level can kill.

Out of scope: creature fall damage, HUD indicator, levitation tuning.

## Acceptance

- Falls up to 200 cells cost one tenth of the previous damage (74 cells: 10 HP).
- A free fall of about 254 cells or more kills a full 100 HP player.
- Braking to the safe speed during a fall and then dropping a short way does no
  damage; a brief brake that does not reach the safe speed does not reset.
- A run saved mid-fall and restored charges the same damage.
- A showcase scenario shows a fall that is braked and lands unharmed next to
  one that is not; its rendered MP4 path is part of the evidence.
- `scripts/checks.sh <worktree> --full` passes.

## Result

Fall damage is a tenth of before: 1 HP per 5 cells beyond 24, plus 1 HP per
cell beyond 200 so that a very high fall (254 accumulated cells) kills from
100 HP. Only distance fallen faster than `safeLandingSpeed` (4 quarter-cells
per tick) accumulates; braking to that speed resets it. Save format unchanged.
One phased replay digest re-pinned for the new health values.

Showcase: `braked-fall`, rendered to
`/Users/nora/Noirpx-worktrees/fall-damage-accumulation/.goal/showcase/braked-fall.mp4`.

Unchanged and open: a landing during the post-hit damage protection window does
no fall damage, even from a lethal height.

Unverified: how the new numbers feel in live play; iPhone.
