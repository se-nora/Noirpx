---
id: streamed-run-won-ending
title: Win the streamed run in the goal room, with a summary
status: todo
priority: 23
complexity: 6
runner: claude
track: noita
depends: [streamed-goal-room]
blocked-by: []
areas: [sim-rules, persistence-core, app-host, simulation-worker, hud, ui]
group: streamed-world-bottom-goal
---

## Why
PLAN.md pillar 4 (descent and run structure). A streamed run can only end in
death. This goal makes reaching the goal room (`streamed-goal-room`) win it. Core
and app ship together: a core-only win would leave the app on an ended run with
no panel and no buttons.

## Scope
Decided in refinement from reading the code, not from running it.

- Outcome: `PlayerVitals.Outcome` gains `won` (`Session/PlayerVitals.swift`);
  Cave Run never produces it. `StreamedRun.advance` sets it when the character
  stands (grounded, not merely passing through the air) inside the goal room,
  checked at the end of the playing step, so death on the same tick wins. No
  random numbers and no new saved flag. The state digest gets a new code for
  `won`; digests of playing and dead runs do not change.
- After the win the run behaves as ended: input, paint and spells are refused and
  creatures, queued writes and pending blasts stop, as after death. The ragdoll
  collapse stays death-only.
- Save: both codecs refuse `won` explicitly, on encode and decode
  (`SaveCodec.swift` finds outcomes through `allCases`, so a new case would
  otherwise become decodable). NRSW layout and version are unchanged.
- Permadeath: a win deletes that run's save slots by the same ledger path as
  death, so a won run cannot be resumed or replayed. Whatever a death does to the
  session best and the daily-run record happens on a win too.
- App: the run-ended screen state (`AppScreen.died`) covers both endings; the
  delivery pass may rename it, keeping the headless scripts working. The death
  stinger does not play on a win; the existing summary music does.
- Panel: the death summary with a won title ("RUN COMPLETE") and, in place of the
  cause line, a line saying the bottom was reached. No added lines: the panel is
  already full at 480x270. New Run and Return to Title work as on death.
- `UICatalog.swift` entry, a `scripts/headless-states/streamed-won.script` route
  with its line in `docs/game-states.md` (start in a corridor near the bottom,
  adding a launch start depth if the existing one cannot reach the room), a
  time-boxed showcase scenario, `docs/interfaces/`, and a PLAN.md decision
  (the run ends at once, a win deletes saves, no boss gate yet).
- Non-goals: playing on after the win, a new game mode, score or persistent win
  records, new music or art, boss gating, a Cave Run win, level counting
  (`streamed-band-progression`; the panel shows whatever level line it has).

## Acceptance
- A test starts a streamed run in band 7, moves into the goal room with the real
  character movement, and the run ends as `won` once it stands there; falling
  through the room's air does not end it, and a lethal hit on the same tick ends
  it as `died`.
- After the win, movement, paint and spells change nothing and creatures stay
  still.
- The digest at the win is equal on one and on several workers, and after a save
  and load made before the win.
- Neither codec encodes or decodes a won run; existing digest goldens hold.
- Host test: a win deletes that run's slots once, leaves other runs' slots,
  updates the session best and refuses saving.
- The won panel shows no "DIED" and no damage cause, fits 480x270 and the phone
  layouts, and New Run and Return to Title work from it. Death panel catalog
  pictures are unchanged.
- The `streamed-won` headless route reaches the won panel; its PNG is opened and
  described.
- A showcase scenario reaches the goal room and ends the run as won within its
  time box, a test asserts it, and its fingerprint is recorded.

## Result

Written at delivery.
