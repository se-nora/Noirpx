---
id: streamed-killed-record-save
title: Keep streamed kills across save and restore
status: planning
priority: 38
complexity: 5
track: noita
depends: [streamed-creature-simulation, streamed-run-save-slots]
blocked-by: []
areas: [persistence, streaming, entities]
group: world-streaming-creatures
runner: claude
---

## Why
The killed-spawn record lives only in the running session, so a restored
streamed run brings back every creature the player killed. Serves PLAN.md
pillar 3 (Hostile caves).

## Scope
- The streamed save format carries the killed record within its cap.
- Non-goals: saving creature position or health.

## Acceptance
- A test kills a planned spawn, saves, restores, re-enters the chunk, and the
  spawn does not return.
- An older save decodes with an empty killed record, or is refused with a
  documented error.
- The existing streamed resume tests pass, and
  `docs/interfaces/save-format.md` documents the format change.
