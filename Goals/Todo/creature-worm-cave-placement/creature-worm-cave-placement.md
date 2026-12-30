---
id: creature-worm-cave-placement
title: Place the segmented worms in generated worlds
status: todo
priority: 47
complexity: 6
epic: creatures
depends: [creature-roster-breadth, cave-run-creature-habitat-gaps, creature-worm-movement, boss-arena-daily-seeds]
blocked-by: []
areas: [entities, worldgen, streaming]
group: creature-worm-cave-placement
runner: claude
refinement-costs: 1.69
refinement-costs-architect: 0.57
refinement-costs-manager: 0.97
refinement-costs-po: 0.15
---

## Why
smallworm and largeworm exist in the catalog but no generated world places them, so players never meet a tunnelling creature. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- Roster rows, budget 1, `validFloor`: small worm on level 5, large worm on level 8. The streamed world reads the same roster.
- Start distance per kind: the larger of today's distance and the detection radius (128 and 160) plus 1, since detection ignores walls. In Cave Run apply it only to kinds whose radius exceeds 50, so other placements do not move. Sanctuary clearance stays 50.
- Streamed saves hold no creatures: a reload keeps dug tunnels and the worm returns at its planned site. Streamed digging has no lasting limit (the global cap is `.max`; eviction forgets a worm's total), so measure it.
- Files: `CaveBiomeRoster.swift`, `CreatureSpawn.swift`, `StreamedCreatureSpawn.swift`, tests, `docs/interfaces/creatures.md`, `docs/interfaces/world-streaming.md`, one showcase scenario. Pins that a roster edit moves are listed in `cave-run-creature-habitat-gaps`.
- Non-goals: new species, worm art, saving streamed creatures, raising the global safe distance.

## Acceptance
- On the five daily seeds (`DailyWorld.seeds`) each worm places on its level in Cave Run and in its band in the streamed world on at least one seed; if not, raise its budget.
- No planned worm can detect the player at a run start: `testSafeDistanceCoversEveryRosteredDetectionRadius` becomes per kind, with a matching Cave Run test.
- A Cave Run save with a living worm round-trips. A streamed save with a dug tunnel reloads with the tunnel intact and the worm at its planned site.
- A 10-minute scripted streamed run, with the player inside the territory of a worm that is a territory member for part of it, reports excavated cells, modified chunks and creature step time; if growth is unbounded, a per-run cap is added.
- If `creature-density-tuning` has landed, levels 5 and 8 stay within its limits.
- Moved pins are listed, same-seed replays match, and a showcase shows a worm tunnelling in generated terrain.
