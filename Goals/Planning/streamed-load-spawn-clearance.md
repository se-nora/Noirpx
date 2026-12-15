---
id: streamed-load-spawn-clearance
title: Keep creatures clear of the player when a streamed run is loaded
status: planning
priority: 38
complexity: 4
track: noita
depends: [streamed-run-save-slots, streamed-creature-simulation]
blocked-by: []
areas: [streaming, entities]
group: world-streaming-creatures
runner: claude
---

## Why
A loaded streamed run rebuilds its creatures from the spawn plan, so one can
appear touching the player and hit them on the first ticks after Continue, and
saving and loading again can repeat it. Saving creature position and health is
not wanted (the world may become inconsistent); keeping rebuilt spawns out of a
radius around the player is enough. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- A documented no-spawn radius around the player for creatures rebuilt at load.
- `docs/interfaces/world-streaming.md` "Known limits" says what a load does.
- Non-goals: saving creature position or health, and the killed-spawn record
  (`streamed-killed-record-save`).

## Acceptance
- A host test loads a save whose player stands inside a planned spawn's
  footprint: no creature is within the documented radius for a documented number
  of ticks, and the player takes no creature damage in them.
- A fresh run's spawn plan and the scenario fingerprints are unchanged.
- Showcase scenario: exempt unless spawn rules visibly change; the Result says
  so.
