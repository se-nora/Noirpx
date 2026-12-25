---
id: streamed-run-kill-count
title: Count kills in the streamed run
status: planning
priority: 38
complexity: 4
track: noita
depends: [streamed-run-gold]
blocked-by: []
areas: [persistence, streaming, entities]
group: world-streaming-creatures
runner: claude
---

## Why
A streamed run pays gold for a kill but does not count it, so its death summary
reads `Kills 0`. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- The streamed run counts each creature death once and keeps the count across
  save and restore.
- The bundle and the death summary show the run's count.
- Non-goals: per-species counts, a new HUD line, the session best.

## Acceptance
- A test kills creatures in a streamed run and the count equals the deaths.
- A test saves, restores and finds the same count.
- The death summary of a streamed run with kills reads that count.
- An older save decodes with a count of 0, or is refused with a documented
  error, and `docs/interfaces/save-format.md` documents the format change.
