---
id: replay-streamed-run-playback
title: Play a replay file into a streamed run
status: todo
priority: 65
complexity: 6
track: feature
depends: [replay-host-playback, streamed-run-seed-and-modifiers]
blocked-by: []
areas: [replay, simulation-worker]
runner: claude
group: input-controls-core
refinement-costs: 1.79
refinement-costs-architect: 0.90
refinement-costs-manager: 0.89
---

## Why

A streamed run's recording holds a fixed 16384x32768 header with the spawn
biome but not where the run started (spawn pad, corridor depth or gallery
band), so it cannot be played back. Serves seeded reproducibility (PLAN.md
decisions "Replay recording" and "Replay playback") and pillars 4 (descent and
run structure) and 7 (scale and performance).

## Scope

- The header carries the streamed start, in the string form
  `SettingsStore.parseStreamedRunStart` reads, and the run's modifiers, as a
  new start kind.
- The worker builds the `StreamedRun` from the header with a fresh
  `StreamedRunCamera` and drives it from the file through
  `advanceStreamedRun`. A dead run's ticks are recorded but not stepped, and
  playback does the same.
- Recorded state is compared using `StreamedRun.stateDigest`.
- If GameModel needs changes, add `app-host` to `areas` before claiming them.
- Non-goals: loaded streamed runs, cave-run playback, replay across builds.

## Acceptance

- Tests record runs from the spawn pad, a corridor and a gallery and replay
  each with every recorded digest and position equal, at two worker counts and
  two window sizes.
- One of them evicts and reloads chunks; one dies and stays matched.
- A file with a missing or malformed start is refused.
- Zero new warnings; replay-gate digests unchanged.
- `## Result` says why there is no showcase scenario.
