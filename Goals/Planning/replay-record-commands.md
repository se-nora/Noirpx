---
id: replay-record-commands
title: Record drained SimulationCommands in replay files (contingency)
status: planning
priority: 60
complexity: 6
track: feature
depends: [replay-player]
blocked-by: []
areas: [replay, simulation-worker]
runner: claude
group: input-controls-core
refinement-costs: 2.02
refinement-costs-manager: 2.02
---

## Why

A replay file holds only the consumed InputSnapshot, while the worker takes paint, fluid, wand-slot, crafting and run-control one-shots from the SimulationCommand queue, so a file cannot reproduce a hosted run. This goal is needed only if worker-snapshot-one-shots does not land: that goal makes the snapshot authoritative for those actions with no format change.

## Scope

- Refinement gate: while worker-snapshot-one-shots is open, leave this file in Planning unchanged. When it merges, drop this goal (reason: superseded by worker-snapshot-one-shots). When it is dropped, refine this goal and replace worker-snapshot-one-shots with replay-record-commands in the depends of replay-host-playback.
- Record the commands each tick drains next to its input (format version 2, read by ReplayPlayer alongside version 1).
- Out of scope: host playback, actions outside the command queue.

## Acceptance

- A recorded tick that drained commands reads back with the same commands in the same order; version-1 files still play.
- Recorder and player tests cover the new lines; zero new warnings.
