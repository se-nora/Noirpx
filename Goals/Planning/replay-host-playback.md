---
id: replay-host-playback
title: Play a replay file into a hosted run
status: planning
priority: 50
complexity: 7
track: feature
depends: [replay-player, worker-snapshot-one-shots]
blocked-by: []
areas: [replay, app-host, simulation-worker]
runner: claude
group: input-controls-core
---

## Why

ReplayPlayer reads a recording but nothing plays it: the original replay-player goal asked for GameModel playback, a manual path replay and a same-seed outcome check. Depends on worker-snapshot-one-shots, the preferred route; if that goal is dropped, replace it with replay-record-commands.

## Scope

- GameModel or the worker takes snapshots from ReplayPlayer instead of the live adapter, starting a cave run from the header (seed, size, level, modifiers), and falls back to live input at the end of the file.
- Decide and document what happens to actions the snapshot does not carry (wand edit, save and load, clock reset): refuse, stop playback, or record them.
- A launch argument or debug entry to choose a file; a headless route if a screen changes.
- Out of scope: streamed runs (replay-streamed-run-playback).

## Acceptance

- Hosted test: record a cave run, play it back, identical SimulationSnapshot.digest, position, health and outcome per tick.
- Manual: a recorded path replays visibly the same (capture named in Result).
- Zero new warnings; replay-gate digests unchanged.
