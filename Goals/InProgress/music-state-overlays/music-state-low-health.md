---
id: music-state-low-health
title: Play the low-health music when the player is nearly dead
status: inprogress
priority: 31
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [audio, host]
group: music-state-overlays
runner: claude
---

## Why

PLAN.md pillar 6. Near death the music should say so. `state/low_health` exists
in `Assets/audio/music/` (60 s loop, 60 bpm heartbeat drone) but nothing plays it.

## Scope

Files: `AppleHost/MusicDirector.swift` (`MusicBundleInput` gains `health` and
`maxHealth`, filled from `SnapshotBundle.health` / `maxHealth`; the cue rule),
`scripts/bundle-music-assets.sh` (table row `state/low_health|music-state-low-health`),
`AppleHost/Resources/Audio/` (bundled copy and `AudioManifest.json` loop region,
written by the script), `AppleHostTests`, `docs/interfaces/host-and-input.md`
(Music).

1. Enter when `health * 10 <= maxHealth * 3` (30%), leave when
   `health * 100 >= maxHealth * 45` (45%). The state is part of `MusicDirector`'s
   mutable state so the hysteresis holds between calls; health is whole hit points.
2. Only on a playing biome run per the parent's rules; entering the sanctuary or
   dying clears it.
3. Both cue transitions use the existing crossfade.

Non-goals: layering, new assets, a heartbeat effect, world-event music.

## Acceptance

- A director test sequence: health 100/100 gives the biome cue; 30/100 gives
  `state/low_health`; 40/100 stays `state/low_health`; 45/100 returns to the
  biome cue; 31/100 stays on the biome cue.
- No overlay in sanctuary, loading, summary, sandbox, title or on a streamed run.
- `scripts/bundle-music-assets.sh` run twice changes nothing the second time;
  `AudioManifest.json` has the new asset and loop region.
- Existing `MusicDirector` and `AudioEngine` music tests pass unmodified.
- Audible quality is not claimed.

## Result

A biome level now plays `state/low_health` instead of the biome track from 30%
health or less until 45% or more. A new, restarted or loaded run starts without
it; pause, settings and a failed load keep it. The ambience bed is unchanged.

- Hardcore (1 of 100 HP) plays low-health music from the first frame until a
  sanctuary heals the player, and Hardcore with No Sanctuary plays it the whole
  run. This is the deliberate result of the ratio rule.
- A Cave Run has no healing inside a level (only sanctuary entry and the
  max-health perk's one-time bonus), so the 45% exit is tested but rarely or
  never reached in current gameplay.
- Loading a run saved at 30% or less plays the low-health music directly. No
  test of its own covers this; it follows from the completed-load test plus the
  first-frame rule.
- No showcase scenario: the change is audio-only and host-side, and the sandbox
  always plays the workshop cue.
- Not verified: audible quality, mix level, how the thresholds feel in play.
  The low-health cue was never heard or observed in the running app (the visual
  check is recorded UNVERIFIED: headless reports no music cue and cannot drop
  health to 30%), and no iOS build or device run was done in this pass.
