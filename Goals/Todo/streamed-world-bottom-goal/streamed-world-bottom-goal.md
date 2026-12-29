---
id: streamed-world-bottom-goal
title: An ending at the bottom of the continuous world
status: todo
priority: 23
complexity: 2
runner: claude
track: noita
depends: [streamed-goal-room, streamed-run-won-ending]
blocked-by: []
areas: [worldgen, sim-rules, app-host, hud]
group: streamed-world-bottom-goal
refinement-costs: 5.54
refinement-costs-architect: 2.22
refinement-costs-manager: 3.32
---

## Why
PLAN.md pillar 4 (descent and run structure). The streamed run has no way to
win: the guide corridor runs into the bottom border and nothing marks the end.
This parent closes when a player can reach a goal room at the bottom of the
deepest band and the run ends as won, with a summary.

## Scope
No code. The pass checks that the merged sub-goals together meet the acceptance
below and records it in `## Result`.

- `streamed-goal-room`: a generated room on the guide corridor at the bottom of
  band 7 (Crystal Lab).
- `streamed-run-won-ending`: standing in it ends the run as won, through save
  deletion, session best and the summary panel.

Settled for all sub-goals: the run ends at once (no "keep playing"); a won run's
saves are deleted like a dead run's; no boss gates the way for now
(`streamed-run-boss` is separate and can add one later); the room does not heal
and has no shop or perks; Cave Run gets no win.

## Acceptance
- Every sub-goal in `depends` is merged.
- Merged tests reach the goal room in the deepest band of a streamed run and end
  the run as won, with a summary; `## Result` names them.

## Result

Written at delivery.
