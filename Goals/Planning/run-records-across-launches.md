---
id: run-records-across-launches
title: Keep the best depth, best level and death count across launches
status: planning
priority: 46
track: noita
depends: [session-best-per-run-kind]
blocked-by: []
areas: [app-host, host, hud]
runner: claude
complexity: 4
---

## Why
PLAN.md pillar 4 (permadeath with a run summary). Quitting the app forgets how far
the player ever got: `sessionBestLevel` and `sessionBestDepth` in
`AppleHost/GameModel.swift` live only in memory. Only the daily best, one entry per
day, is stored (`recordDailyBest`). A lasting record gives the next run a target.

## Scope
- Cave Run (Daily Run included) and Streamed Run, kept separately, using the same
  split as `session-best-per-run-kind`.
- Per kind: deepest depth, highest level for Cave Run, and number of deaths.
- Depth and level only ever rise. They are stored when a run dies and when it is
  left for the title screen or replaced by a new run. A death counts once.
- Refinement settles whether quitting the app during a run also stores its depth.
- Stored by the host in the same settings storage as the daily best. Nothing
  enters the simulation, run saves or digests.
- Missing data reads as no record. Unreadable data is reported, not replaced with
  zero silently, and does not block starting a run.
- The title screen shows the records next to the existing daily best line. A kind
  with no record shows nothing.
- Sandbox, showcase scenarios and headless captures do not write the player's
  records.
- Neighbours and non-goals: the session best lines on the death screen
  (`session-best-per-run-kind`), the run stats type (`run-readout`), a win record
  (`streamed-run-won-ending`), a history list, leaderboards, sharing, a creature
  or spell compendium, unlocks or any reward that carries between runs, a reset
  button.

## Acceptance
- [ ] With a fresh storage the title screen shows no record lines.
- [ ] A test ends a run of each kind, builds a new model on the same storage and
  reads the same values back.
- [ ] A shallower later run does not lower a record. A Streamed Run does not
  change the Cave Run record, and the other way round.
- [ ] One death adds one to the count, however many frames report it.
- [ ] Leaving a live run for the title screen stores its depth and adds no death.
- [ ] A scenario or sandbox session leaves the storage unchanged.
- [ ] An unreadable stored value produces a logged error and the app still starts
  a run.
- [ ] A headless capture of the title screen with records for both kinds, opened
  and described. The state has a `UICatalog.swift` entry.
- [ ] No showcase scenario (title screen and host bookkeeping only), stated in
  Result.

## Result
Not started.
