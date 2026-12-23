---
id: streamed-run-music-and-beds
title: Decide on music and ambience beds in the Streamed Run
status: planning
priority: 40
complexity: 4
track: noita
depends: []
blocked-by: [nora-decision-streamed-run-music]
areas: [audio, host]
group: audio
runner: claude
---

## Why

The Streamed Run has no music and no ambience bed during play. This is
deliberate in `MusicDirector` (`isStreamed` gives silence), but the run passes
through depth bands whose biomes already have tracks and beds in the Cave Run.

## Scope

Open question for the owner (`nora-decision-streamed-run-music`): should the
Streamed Run reuse the Cave Run's music and beds for each depth band, or stay
silent during play? Refinement does not answer it.

If it reuses them:

- `MusicDirector.runCue` and `chooseBed` use the published biome name
  (`StreamedRun.biomeName`) for streamed runs.
- Refinement decides how to avoid switching back and forth at a wobbling band
  boundary, what a sanctuary room plays, and which track variant a band gets,
  since a streamed run has no level number.
- Out of scope: new recordings, stingers, sound effects
  (`streamed-run-sound-effects`).

If it stays silent, this goal is dropped with that reason.

## Acceptance

If the owner chooses music and beds:

- Every depth band resolves to a music cue and a bed; a test covers all bands.
- Crossing into another band switches both, and moving along a boundary does
  not switch them repeatedly; both are tested.
- The "Streamed run: silence" row and the bed table in
  `docs/interfaces/host-and-input.md`, the limit in
  `docs/interfaces/world-streaming.md` and the `PLAN.md` row are replaced.

## Result
