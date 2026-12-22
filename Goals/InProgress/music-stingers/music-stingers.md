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
