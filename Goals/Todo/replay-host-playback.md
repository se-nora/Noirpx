---
id: replay-host-playback
title: Play a replay file into a hosted run
status: todo
priority: 50
complexity: 7
track: feature
depends: [replay-format-start-and-digest]
blocked-by: []
areas: [replay, app-host, simulation-worker, tooling]
runner: claude
group: input-controls-core
refinement-costs: 1.79
refinement-costs-architect: 0.90
refinement-costs-manager: 0.89
---

## Why

Nothing in the app plays a replay file, so a recorded bug cannot be replayed
where it happened and reproducibility cannot be checked in the real host
(docs/manual-verification-report.md rows R4 to R6). Serves seeded
reproducibility (PLAN.md decisions "Replay playback" and "Replay claim is
narrow") and pillar 3, hostile caves, whose bugs depend on exact state.

## Scope

- A launch argument that names a file to play, plus a `scripts/noirpx-headless`
  option and a route in `scripts/headless-states/`. No title-screen entry.
- The worker builds the run from the header and takes each tick's snapshot and
  active chunk rectangle from `ReplayPlayer`.
- Accepted start: plain level-1 cave run. Every other start kind is refused
  with its own error.
- Recorded and applied from the file: movement and casts, fluid, paint, stroke,
  wand slot, crafting.
- Refused during playback: live movement, jump, cast and brush input, wand
  edit, purchase, perk, reroll, assemble, save (playback never writes a run
  save), exit shaft, headless grants.
- Stops playback, then acts: restart, New Run, Daily, streamed start, load,
  boss arena, sandbox, quit to title.
- Next level or sanctuary exit reached by the run: playback stops and the
  automatic `nextLevel()` request is suppressed.
- Allowed: pause, clock reset (playback keys on the recorded tick, not the step
  count), map, debug panel, settings. Daily progress and session bests are
  never written.
- At the end of the file playback pauses on the last state, marked ended.
- Each recorded state line is compared and published as a playback status:
  tick, recorded and live digest, first mismatching tick, and
  playing/ended/failed. After a mismatch playback continues.
- Non-goals: an on-screen overlay (replay-digest-overlay), streamed runs
  (replay-streamed-run-playback), later levels, seeking.

## Acceptance

- Hosted test: a recorded 1024x512 cave run with movement, casting, paint,
  fluid and a wand-slot change plays back with every recorded digest, position
  and health equal, with one worker and with two, and the same final outcome.
- It still matches at a different window size.
- Changing one recorded input reports a first mismatching tick.
- A bad or out-of-order line stops playback with a visible error.
- Every action in the refused, stopping and allowed lists has a test.
- Playback writes no run save and no daily progress.
- A headless capture of the ended state is opened and described in `## Result`,
  and the report rows R4 to R6 are updated.
- `## Result` says why there is no showcase scenario (a sandbox scenario cannot
  host playback).
- Zero new warnings; replay-gate digests unchanged.
