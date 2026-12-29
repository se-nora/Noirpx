---
id: music-state-overlays
title: Low-health and world-event music
status: todo
priority: 31
complexity: 2
track: noita
depends: [music-state-low-health, music-state-world-event]
blocked-by: []
areas: [audio, host]
group: music-state-overlays
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why

PLAN.md pillar 6. `state/low_health` and `state/world_event` in
`Assets/audio/music/` are not bundled (`scripts/bundle-music-assets.sh` has no row
for them) and `MusicDirector` has no cue for them. This parent tracks the two
overlays; each child lands alone.

## Scope

Decisions, shared by both children:

- An overlay replaces the biome track through the existing crossfade
  (`AudioEngine.setMusicCue`, key `state/low_health` or `state/world_event`),
  not a layer over it: the overlay is one more cue, so the cap of four open
  music files (`openMusicFileCap`) is kept by `makeRoomForMusicFiles` as for any
  cue. Leaving the overlay returns to the biome cue, which restarts its loop.
  Layering would need a new mixing path and is a later change.
- Overlays apply only to a playing biome run, never in the sanctuary, loading,
  sandbox, title or summary screens, and never on streamed runs (silent).
- Priority: low health over world event over the biome track.

Children: `music-state-low-health`, `music-state-world-event`.

## Acceptance

- Both children are merged and `docs/interfaces/host-and-input.md` (Music) lists
  the overlay rules.
- The "Overlay states" row of `docs/music-bgm-plan.md` ("Over or ducking the
  biome music") states the replace-by-crossfade rule.
