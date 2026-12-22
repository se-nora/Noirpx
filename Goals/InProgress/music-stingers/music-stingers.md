---
id: music-stingers
title: Play the music stingers
status: inprogress
priority: 30
complexity: 2
track: noita
depends: [music-stinger-playback, music-stinger-hooks]
blocked-by: []
areas: [audio, host]
group: music-stingers
runner: claude
---

## Why

PLAN.md pillar 6. Seven generated stingers in `Assets/audio/music/sting/`
(`run_start`, `level_complete`, `perk_taken`, `new_best`, `death`, plus
`boss_appears` and `boss_defeated`) are not bundled and never play. This parent
tracks the engine playback and the host moments; each child lands alone.

## Scope

- A stinger is a one-shot that plays over the current music while that music is
  ducked, using one extra open file counted against `openMusicFileCap`.
- Moments wired: `run_start`, `level_complete`, `perk_taken`, `new_best`, `death`.
- `boss_appears` and `boss_defeated` stay unwired: no boss exists
  (`creature-boss-encounters` is in Todo). Wiring them belongs to that goal.
- `Sources/SimulationCore` stays free of audio; moments are derived in the host
  from bundle values.

Children: `music-stinger-playback`, `music-stinger-hooks`.

## Acceptance

- Both children are merged and `docs/interfaces/host-and-input.md` (Music) lists
  each moment and its stinger.

## Result

Both children are delivered: stinger playback over ducked music (0.407.0,
`music-stinger-playback`) and the five run moments (0.416.0,
`music-stinger-hooks`). The "Stinger moments" table in
`docs/interfaces/host-and-input.md` lists death or new best, run start, level
complete and perk taken with their stingers. This delivery changes goal files
only, so architecture, implementation, code review and new tests do not apply.

Left open:

- `sting/new_best` does not play in the app until `session-best-death-latch`
  lands.
- `boss_appears` and `boss_defeated` are neither bundled nor wired.
  `boss-encounter-stingers` takes that wiring over from
  `creature-boss-encounters`, which Scope above names.
- Host-level flow tests are tracked in `music-stinger-host-flow-tests`;
  `level_complete` and `perk_taken` are proven at detector level only. A stray
  `run_start` can play after a failed restart or new-run build at level 1.
- The real end-of-playback callback is tested only through a test hook.

Showcase: exempt (no code change).

Unverified: nobody has heard a stinger (loudness, ducking, fit), and there is no
iPhone evidence. The shipped app has not been run through a stinger followed by
sound effects: the Release build succeeded and a headless cave run rendered, but
headless mode ignores stingers and the muted real-window launch was refused by
the pass's permission mode. To check by ear, launch with `--sound`, start a run,
cast a spell, then die.
