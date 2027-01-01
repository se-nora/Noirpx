---
id: cave-exit-route-guarantee
title: Make the cave exit route hold for every seed
status: todo
priority: 39
complexity: 6
epic: world
depends: [cave-exit-reachability]
blocked-by: []
areas: [worldgen]
runner: claude
---

## Why

A 256x128 world (level 7, base seed 2, generation seed 242678309088164556) has no
route from the spawn to the exit band: the terrain is sealed even for a flood
fill. A passing sweep cannot show that no 1024x512 seed is. The goal
`cave-exit-reachability` delivered the real-movement probe and the 1024x512
daily-world test; it did not change world generation and claims no guarantee.

Live replay of probe routes does not always complete cleanly (moving ice and oil:
at 256x128, 53 of 63 clean, 5 with damage, 5 incomplete). This goal does not
guarantee live completion.

## Scope

- Only in worlds without a real-rules route, add one fallback pass to the carver
  behind `openShaftExit` that opens one, re-checked on the finished grid. No
  second carver.
- The fallback may turn blocking cells into rock, including hazard, liquid, vault
  and structure cells, so that nothing can stop it; never the border or the boss
  arena. Assumption the owner can reverse: in the rare world with no way down,
  the generator may fill the blocking hazard, water or structure cells with rock.
- It must not delete or release liquid elsewhere (`removeUnsupported` deletes
  liquid above removed loose fill, also diagonally), and the start it chooses
  must be part of the carved route (`connector` drops the start today).
- Model gold collection in the probe first (`CaveRun.collectGold()` removes gold
  within one cell of the body each tick; the probe treats gold as permanent).
  Without it a probe answer is wrong both ways: gold can falsely block, and a
  found route can stand on gold that live play removes. The fallback must not
  accept a route that stands on gold as proof.
- Then add the 256x128 default-tier test.
- Small leftovers from the probe tests: add a fixture for a climb beyond jump plus
  full levitation (today the climb fixtures only turn jump or levitation off), and
  correct the `ExitRouteProbeTests` header: only the ledge and step fixtures are
  replayed in a live run.

## Acceptance

- The Result explains, case by case, why the fallback cannot fail; the re-check
  alone is not enough. If the arena or the border can still block it, that is
  reported and not claimed as guaranteed.
- Worlds that already had a route are cell-identical. PLAN.md lists the changed
  digests.
- Liquid outside the carved cells is unchanged after each carve, including water
  resting on sand, also diagonally.
- A save made before the generator changes (say how it was produced) still loads.
- The five daily 256x128 worlds all have a route in the default tier, and that
  test takes at most 3 s in Release.
- A test shows that gold the body would collect does not block the probe, and
  that a route standing on collected gold is not accepted.
- A fixture with a climb beyond jump plus full levitation reports no route, and
  the `ExitRouteProbeTests` header names only the fixtures replayed live.
- `docs/interfaces/cave-world-and-cave-run.md` is updated (it says that without
  a way nothing is carved, and claims no exit reachability).
- A showcase scenario is added (or the Result says why none fits), and
  `scripts/checks.sh <worktree> --quick` passes.

## Notes

- The real-rules probe is test code, while the fallback decides inside the
  generator: settle first where the check lives and what it adds to generation
  time.
- Loading a save regenerates the world and rejects it if the spawn or extents
  differ, so the fallback must not move the spawn.

## Result

Written at delivery: a short merge summary and the unverified dimensions.
