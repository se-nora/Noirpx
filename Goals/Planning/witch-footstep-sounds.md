---
id: witch-footstep-sounds
title: Footsteps sound according to the ground the witch walks on
status: planning
priority: 38
track: noita
depends: []
blocked-by: []
areas: [audio, sim-engine, sim-rules, host]
runner: claude
---

## Why

Walking on rock, sand, ice or through liquid is silent. Four sets of six takes
(`player/footstep_rock`, `_sand`, `_liquid`, `_ice`) are recorded and marked
"needs a hook" (`docs/sfx-plan.md:86-89`). Footsteps let the player hear which
material is underfoot (PLAN.md pillar on readable materials and sound).

## Scope

In: step cues spaced by distance actually walked, chosen by what is under the
feet; liquid when she wades. Every material maps to one of the four sets. Cave
Run; also the Streamed Run if `streamed-run-sound-effects` has merged when this
starts.

Out: jump and landing (`witch-jump-and-landing-sounds`), swimming, wall slide
(`character-wall-climb`), creature footsteps, new takes.

## Acceptance

First cut:

- Walking a fixed distance on each of the four surfaces gives cues of that set
  only, at a steady count.
- Standing still, pushing against a wall, being airborne and levitating give no
  step cue.
- A test loops over every material and finds its set.
- Each cue resolves to a bundled key at the witch's position, with a gain.
- Digests, save bytes and `Tests/ScenarioFingerprints` are the same with and
  without an audio sink. Running the bundle script again changes nothing.
- Showcase exempt (audio only). Audible quality is not claimed.
