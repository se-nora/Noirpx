---
id: sanctuary-entry-sound
title: Reaching the sanctuary is heard
status: todo
priority: 42
track: noita
depends: [interface-sounds]
blocked-by: []
areas: [audio, app-host, host, docs-interfaces]
runner: claude
complexity: 2
refinement-costs: 3.48
refinement-costs-architect: 1.46
refinement-costs-manager: 1.70
refinement-costs-po: 0.32
---

## Why

Finishing a level has no sound cue at the moment it happens, so arriving in the
safe zone passes unmarked (PLAN.md pillars 4 and 6). `CaveRun.enterSanctuary`
only stops the ambient bed, and the `level_complete` stinger plays later, at
sanctuary exit (`docs/interfaces/host-and-input.md`, stinger table).
`world/sanctuary_enter` is recorded and marked "needs a hook" in
`docs/sfx-plan.md`.

## Scope

In: the take plays once when a Cave Run enters the sanctuary, on the effects
volume.

Out: moving the level-complete stinger, `world/level_exit` (the same moment, so
one cue is enough), sanctuary music, flow tests of the existing stingers
(`music-stinger-host-flow-tests`), runs with no sanctuary and the Streamed Run
(both stay silent), anything in `Sources/SimulationCore`.

## Design notes

From refinement on 2026-12-30; verify against the code before relying on them.

- The published frame already carries `inSanctuary`, and
  `MusicMomentDetector.observe` compares successive frames. Entry is a previous
  frame outside and a current one inside; a baseline frame after a load or reset
  gives nothing. Report it apart from `MusicMoment`, whose raw values are
  stinger keys, so it neither suppresses nor is suppressed by a stinger.
- Play it through the one-shot entry `interface-sounds` adds to `AudioEngine`,
  which is why this depends on it. Small enough to take along with that goal.

## Acceptance

- A detector test: outside to inside gives one entry; staying inside, leaving,
  the first frame and a baseline frame give none; streamed and sandbox frames
  give none.
- A `GameModel` test: reaching the sanctuary records `world/sanctuary_enter`
  once. Buying, rerolling, taking a perk and leaving record no further one.
  Entering again after the next level records it once more.
- Loading a save made inside the sanctuary records no `world/sanctuary_enter`,
  both from the title screen and while a level is running.
- A run with no sanctuary and a Streamed Run record none.
- With mute on or effects volume at zero the recorded volume is 0.
- Existing stinger tests pass unmodified, and no stinger starts on the entry
  frame.
- The key is in the audio manifest with a gain and in one level group.
  `SoundCatalogTests` and `scripts/measure-sfx-levels.py` pass, and a second run
  of `scripts/bundle-sfx-assets.sh` leaves `git status` clean.
- `git diff --stat main -- Sources/SimulationCore` is empty.
- `docs/sfx-plan.md` and `docs/interfaces/host-and-input.md` describe the wired
  take.
- `## Result` states why no showcase scenario fits (a scenario runs no sanctuary
  visit with host audio). Audible quality is not claimed.

## Result

Not started.
