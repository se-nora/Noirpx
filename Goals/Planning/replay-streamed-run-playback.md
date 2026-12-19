---
id: replay-streamed-run-playback
title: Play a replay file into a streamed run
status: planning
priority: 65
complexity: 6
track: feature
depends: [replay-host-playback]
blocked-by: []
areas: [replay, simulation-worker]
runner: claude
group: input-controls-core
---

## Why

Streamed runs are recorded with a fixed 16384x32768 header whose biome is the spawn biome, and a streamed-run start is not carried by the snapshot, so host playback for cave runs does not cover them.

## Scope

- Start a StreamedRun from a header and drive it from the file; record whatever the header lacks to start the same run.
- Out of scope: cave-run playback, the command route choice.

## Acceptance

- A test records a streamed run and plays it back with identical per-tick state.
- Zero new warnings.
