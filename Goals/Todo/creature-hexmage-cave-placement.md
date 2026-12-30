---
id: creature-hexmage-cave-placement
title: Place the hexmage in generated caves
status: todo
priority: 36
complexity: 5
epic: creatures
depends: [creature-wand-state-persistence, cave-run-creature-habitat-gaps, boss-arena-daily-seeds]
blocked-by: []
areas: [entities, worldgen, streaming]
runner: claude
refinement-costs: 1.69
refinement-costs-architect: 0.57
refinement-costs-manager: 0.97
refinement-costs-po: 0.15
---

## Why
The hexmage exists only in tests and the sandbox, so players never meet a caster. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- Add one roster row each on levels 6 and 8: budget 1, `validFloor` (1 x 0.6 and 1 x 0.75 both round to 1). Level 6 is the first level; level 7 is skipped as the most crowded.
- Keep `shotHitPoints` 7 and the current cadence (15 shots to kill from 100 health); later tuning belongs to `creature-shot-damage-tuning`.
- The streamed run reads the same roster, so check both worlds.
- Replace `testNoRosterOrSpawnPlanNamesHexmage` with placement tests, and correct the docs that say the hexmage is in no roster.
- Files: `CaveBiomeRoster.swift`, `CasterTests`, both spawn test suites, `docs/interfaces/creatures.md`, `docs/interfaces/world-streaming.md`, one showcase scenario. Pins that a roster edit moves are listed in `cave-run-creature-habitat-gaps`.
- Non-goals: new spells or wand drops, summoner placement, saving streamed creatures.

## Acceptance
- The roster names the hexmage only on levels 6 and 8. On the five daily seeds (`DailyWorld.seeds`) it places on each of the two levels on at least one seed, and never on another level.
- The streamed sweep places it in bands 5 and 7.
- A rostered hexmage's shot hurts the player in generated terrain on a daily seed that placed one; if none did, the test puts one on a valid floor of a generated level.
- A Cave Run save with that living hexmage round-trips to an equal digest.
- If `creature-density-tuning` has landed, levels 6 and 8 stay within its limits.
- Moved pins are listed with reasons, same-seed replays match, and a showcase shows it casting in generated terrain.
