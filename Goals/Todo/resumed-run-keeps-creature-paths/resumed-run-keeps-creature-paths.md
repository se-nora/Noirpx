---
id: resumed-run-keeps-creature-paths
title: A fight resumed from a save goes on as it would have
status: todo
priority: 60
complexity: 8
epic: saves
depends: [resumed-run-keeps-jump-press, creature-pathing-generated-caves]
blocked-by: []
areas: [creature-ai, entities, persistence-core]
group: resumed-run-keeps-creature-paths
runner: claude
refinement-costs: 7.80
refinement-costs-architect: 3.46
refinement-costs-manager: 4.34
---

## Why

PLAN.md: fixed ticks and seeded reproducibility. A save holds no creature path state, so a restored creature searches
again and can take another way than in the run played on. `docs/interfaces/save-format.md` ("resetCreaturePathing")
describes this as the current rule. Since the caves got more room (0.487.0) it shows more often: ordinary fights went
differently in 12 of 20 test worlds, 0 of 20 before (measured during `cave-room-for-larger-witch`, on an earlier version
of it).

Decided: the Cave Run save keeps the path state. The waiting jump press and the levitation energy, which also make a
resumed run differ, are the sub-goal `resumed-run-keeps-jump-press`.

## Scope

- Cave Run saves only (NRSV). A streamed save drops the whole creature population and streamed creatures keep no path
  state, so a resumed streamed fight cannot be equal here.
- Save the path state whole, everything `resetCreaturePathing()` clears today and nothing else. Saving only the current
  path still diverges: a finished search result is read again for several ticks and rebuilds a used-up path, all
  creatures share the per-tick node budget, and an unfinished search cannot be run again on load because its tiles were
  read on different ticks through a cache that expires.
- The inventory as read from the code on 2026-12-31: each creature's current path (`Creature.currentPath`) and held goal
  (`Creature.pathGoal`); the pathfinder's state per requester, including its place in the shared queue, a finished
  result and an unfinished search; the terrain classification cache of `NavigationGrid` with each entry's age (it cannot
  be rebuilt, since it is stale after digging). `creature-pathing-generated-caves` replaces the tile search first, so
  take the inventory again from the code as delivered. If that goal is dropped, remove it from `depends` and save
  today's search.
- Size estimates for today's tile search, read from the code and not measured: about 0.5 KB per creature, about 10 KB
  per unfinished search, and a terrain cache of 2 bytes per tile (16 KB at 1024 x 512, 128 KB in the largest world). A
  cell-level search can hold far more.
- Format: the next free NRSV version. The path state is an optional block behind a header flag, absent when nothing is
  live. One validator serves encode, decode and restore (indexes in range, parent links without cycles, no tick after
  the save tick, followers that are living creatures). Older saves are refused as incompatible, without marking the slot
  damaged.
- `rulesVersion` and `digestVersion` do not change, and paths stay outside `sessionDigest`. Pinned save bytes and sizes
  move and are recorded again. `maximumPayloadBytes` stays 16 MiB; check the worst case in the largest allowed world.
- Sanctuaries keep resetting paths on entry. Do not reset the live run's paths when it saves: saving must not change the
  simulation.
- Boss fights were not measured; measure them too. Boss adds hop and follow no path, so only ordinary ground walkers
  near the arena should differ today.
- Remove the workarounds: `resetCreaturePathing()` on the run played on or the control in `CreatureRelationsSaveTests`,
  `CreaturePathfindingTests` and `CreatureSummonTests`.
- No showcase scenario: a scenario cannot show a save and reload.
- Out of scope: shots and rigid bodies in flight (`resumed-run-keeps-shots-in-flight`, the largest remaining cause), live
  wand state (`cave-run-save-live-wand`), casting creatures (`creature-wand-state-persistence`), the kick timer and the
  liquid remainder.

## Acceptance

Equality below holds when, at the save tick, no shot or rigid body is in flight and no cast, kick cooldown or liquid
remainder is live. The tests assert these preconditions.

- [ ] Over the day's worlds (`DailyWorld.seeds`), a run saved while a living chaser holds a path short of its last
      waypoint, then resumed, equals the run played on for at least 120 ticks: `sessionDigest`, character state and
      creature path state.
- [ ] A negative control (a copy with `resetCreaturePathing()`) diverges on a hand-built layout, so the test above
      cannot pass with no path in play.
- [ ] The same equality holds for a save made while a search is still running, while several creatures wait for the node
      budget, while a finished result is still being read, while a goal is stalled or paused, and after terrain was dug
      under already classified tiles. Map each case to the search as delivered.
- [ ] A save taken mid-chase with a walking player resumes to the same per-tick `sessionDigest`.
- [ ] Boss fights: the resumed run equals the run played on by `sessionDigest` too, not only by boss state, including a
      case with a ground walker mid-path during the fight.
- [ ] A truncated or corrupt path block and an older save version are each refused with a named error.
- [ ] The three workarounds are gone and `testColdPathfinderResumeIsDeterministic` tests a warm resume.
- [ ] `## Result` states the measured growth of a save in bytes: nothing to path, a typical fight and the worst case.
- [ ] `save-format.md` and `cave-world-and-cave-run.md` describe the new rule, and `save-format.md` says what a player
      can notice for the state still unsaved (shots and rigid bodies, kick timer, liquid remainder).

## Result

Written at delivery.
