---
id: cave-exit-reachability
title: Guarantee a body-sized route from spawn to the cave exit band
status: planning
priority: 40
complexity: 6
track: noita
depends: [level-transition-core]
blocked-by: []
areas: [worldgen]
runner: claude
---

## Why

PLAN.md pillar 4 (descent and run structure). `level-transition-core` ends a
level when the body's bottom row reaches the exit band (`extents.minY +
height / 16`). Its measurement (8 seeds per biome level at 1024×512, an open
5×9-body route from spawn to the band) found the route missing on 1 to 2 of 8
seeds per level: 6 to 7 of 8 are reachable, and seed 6 has no route on 7 of the
8 levels (all but level 3). The numbers are an upper bound: a body-sized
4-neighbour flood fill that treats liquids as passable, applies no jump or fall
rules, and runs on the base worldgen seed rather than `CaveRun`'s per-level
seed. A level whose exit band cannot be reached without digging can only be
finished by erasing or blasting rock.

## Scope

Decide, with a measurement, whether worldgen must guarantee a route, and if so
guarantee it:

- Re-measure with the real movement rules (jump height, fall, liquids) and with
  the seed `CaveRun` actually generates each level with, at 1024×512 and
  256×128, levels 1-8, at least 8 seeds per level.
- If routes are still missing, make worldgen carve or choose a body-sized route
  from the spawn to the exit band for every seed, without changing the biome
  character, and keep generation deterministic per seed and level.
- World-generation digests change only for seeds where a route had to be added;
  record that in PLAN.md.

Non-goals: a visible exit structure or portal, completion rule changes, host
and HUD work.

## Acceptance

- A test reports, per biome level and seed, whether a route exists under the
  real movement rules; all measured seeds have one after the change.
- Generation stays deterministic: same seed and level give the same world.
- `scripts/checks.sh <worktree> --quick` passes.

## Result

Written at delivery: a short merge summary and the unverified dimensions.
