---
id: run-records-across-launches
title: Keep the best depth, best level and death count across launches
status: todo
priority: 46
track: noita
depends: [session-best-per-run-kind]
blocked-by: []
areas: [app-host, host, hud]
runner: claude
complexity: 4
refinement-costs: 7.05
refinement-costs-architect: 2.07
refinement-costs-manager: 4.32
refinement-costs-po: 0.66
---

## Why
PLAN.md pillar 4 (permadeath with a run summary). Quitting the app forgets how far
the player ever got: the session bests in `AppleHost/GameModel.swift` live only in
memory, and only the daily best, one entry per day, is stored (`recordDailyBest`).
With a lasting record the title screen shows, per kind of run and after any number
of launches, how far the player has got and how many runs ended in death.

## Scope
What is recorded
- Two kinds, split as in `session-best-per-run-kind`: Cave Run (Daily Run
  included) and Streamed Run.
- Cave Run: highest level, deepest depth, number of deaths. Streamed Run: deepest
  depth, number of deaths.
- Level and depth only rise, and are two separate bests: they may come from
  different runs, and Cave Run depth counts within a level. The record is the
  deepest point reached, so it can exceed the session best, which is the depth at
  death.
- A death counts once per run generation seen dead. Save & Quit adds none. A
  loaded run counts for its kind (a loaded Daily Run as Cave Run; the daily best
  is unchanged and still ignores it). A character that dies twice because its save
  slot could not be deleted counts twice; accepted.
- Only a death adds to the count. A win, if `streamed-run-won-ending` has landed,
  raises level and depth and adds no death.
- A run that was only started may set a record (a fresh Streamed Run already reads
  a depth of about 71). That matches the HUD and is not a defect.

When it is stored
- As soon as a live frame beats a record, and at death for the count. No quit,
  scene-phase or leave-to-title hook: a quit, a crash or an iOS kill keeps what was
  stored. A frame that beats nothing writes nothing.

What never writes a record
- Sandbox sessions, showcase scenarios, and Streamed Runs whose start is a debug
  start (`corridor:N`, `gallery:N`), including their deaths and loaded saves of
  them. A loaded save already carries its start; add nothing to the save format.
- Typed seeds, modifiers and craft-anywhere runs count, as for session bests.
- Headless mode and hosted tests use in-memory storage and never touch the
  player's records. `AppleHostTests/PlayerStatusFlagsProductionTests.swift` builds
  its models on the real `UserDefaults`; pass in-memory storage there.

Storage
- One encoded value under one key in the settings storage that holds the daily
  best (`SettingsStorage`). Nothing enters the simulation, run saves or digests.
- Each write re-reads the stored value, keeps the larger level and depth and adds
  the death, so two app windows writing in turn do not lower each other.
- A stored value that does not decode, or holds a negative number: log one error,
  copy the raw bytes to a second key, show no record, and let later writes start
  fresh. A value of another type reads as missing (the protocol cannot tell).

Title screen
- No new row and no moved button. The record is the right-aligned text inside the
  button that starts that kind (New Run: Cave Run; Streamed Run: Streamed Run),
  as "Daily best: N" is inside Daily Run.
- The first form that fits its button. Cave Run: `Best: Lv 3 / 212, 4 deaths`,
  `Best: Lv 3 / 212`, `Best: Lv 3`. Streamed Run: `Best: 3200, 12 deaths`,
  `Best: 3200`. A bare number is depth, as in "Daily best: N". `1 death` is
  singular; the deaths part is left out at zero.
- On a portrait phone the death count usually does not fit and is dropped; it is
  still stored.

Neighbours
- Works whichever type carries depth, level and kind: use `RunReadout` if
  `run-readout` has landed, without depending on it. If the title buttons have
  been renamed, the record stays on the button that starts that kind.
- Update `docs/interfaces/host-and-input.md` and `docs/interfaces/hud.md`.

Non-goals: the death screen's session best lines (`session-best-per-run-kind`),
the run stats type (`run-readout`), a win record (`streamed-run-won-ending`), a
history list, leaderboards, sharing, a creature or spell compendium, unlocks or
any reward that carries between runs, a reset button, a headless option to preset
records.

## Acceptance
- [ ] With fresh storage the title screen draws what it drew before this goal.
- [ ] A test ends a run of each kind by death, builds a new model on the same
  storage and reads back the same level, depth and death count.
- [ ] While a run is still alive, a second model on the same storage already reads
  its new depth, with no death added.
- [ ] Frames that beat no record write nothing (write-counting storage).
- [ ] A shallower later run lowers nothing; neither kind changes the other; a
  Daily Run counts as Cave Run and the daily best behaves as before.
- [ ] Climbing back up before dying keeps the deepest depth.
- [ ] One death adds one, however many frames report it. Save & Quit, Continue,
  then die adds one in total.
- [ ] A sandbox session, and a `corridor:` start including its death and a loaded
  save of it, leave the storage unchanged.
- [ ] Two models on one storage writing in turn do not lower each other's level or
  depth, and both deaths count.
- [ ] Undecodable stored data logs one error, keeps the raw bytes under the second
  key and shows no record; a run still starts and its record is stored.
- [ ] No hosted test builds a `GameModel` on the real `UserDefaults`.
- [ ] Layout tests: at 480 wide both buttons show their longest form (Cave Run up
  to level 99, depth 9999, 99 deaths); on a 180 px button they show the form
  without deaths. Text stays inside its button; button rects and hit regions are
  unchanged.
- [ ] `UICatalog.swift` entries show records for both kinds on a wide canvas and a
  portrait phone canvas. Both pictures, and a headless title capture made by
  playing both kinds in one session through normal starts, are opened and
  described.
- [ ] No showcase scenario (title screen and host bookkeeping only), stated in
  Result.

## Result
Not started.
