---
id: resumed-run-keeps-creature-paths
title: A fight resumed from a save goes on as it would have
status: planning
priority: 60
epic: saves
depends: [larger-witch-body]
blocked-by: []
areas: [sim, persistence]
runner: claude
---

## Why

PLAN.md: fixed ticks and seeded reproducibility. A save holds no creature path, so a restored creature searches again
and can take another way than in the run played on. `docs/interfaces/save-format.md` ("resetCreaturePathing") describes
this as the current rule. Since the caves got more room (0.487.0) it shows more often: ordinary fights went differently
in 12 of 20 test worlds, 0 of 20 before (measured during `cave-room-for-larger-witch`, on an earlier version of it).

A jump press that still waits for the ground is not saved either. A resumed walk differed in 2 of 40 worlds of
1024 x 512 (0 of 40 before) and in 1 of 60 of 512 x 256 (1 of 60 before).

## Scope

- Decide per state, creature paths and the waiting jump press, whether the save keeps it or the documented rule stays.
- What is kept: Cave Run and streamed saves, the format version, and the refusal of older saves.
- Then remove the test workarounds that hide the difference: `resetCreaturePathing()` on the run played on in
  `CreatureRelationsSaveTests`, `CreaturePathfindingTests` and `CreatureSummonTests`, and `clearJumpBuffer()` on the
  control in `SaveResumeTests`.
- Boss fights were not measured; measure them too.
- Out of scope: the other state that `save-format.md` lists as not saved.

## Acceptance

- For each state that is now kept, a run saved and resumed in a fight has the same digest as the run played on, in the
  day's worlds, and the matching test workaround is gone.
- For a state that stays unsaved, the Result gives the reason and `save-format.md` says what a player can notice.
- The Result states the growth of a save in bytes.

## Result

Written at delivery.
