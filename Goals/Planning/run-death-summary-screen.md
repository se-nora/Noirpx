---
id: run-death-summary-screen
title: Run summary / death screen with stats, gold, perks, cause of death
status: planning
priority: 26
track: noita
depends: [run-save-resume, gold-pickups, perk-expansion, player-status-effect-slots]
blocked-by: []
areas: [app-host, ui, persistence-core]
---

## Why

PLAN.md pillar 4 (descent and run structure) lists "death summary (`run-summary`)" as missing. The `run-summary` goal was merged at 0.54.0 but only defined the data model (`RunSummary` struct with fields for depth, gold, perks, time, cause of death, materials discovered, creatures killed). No goal implemented the actual death screen UI that displays this summary when the player dies, or the run-end flow that persists it and offers restart/new run.

## Scope

**Data (SimulationCore/Persistence):**
- `RunSummary` struct already exists (from 0.54.0 merge) — verify fields: `seed`, `depth`, `gold`, `perks: [Perk]`, `timeTicks`, `causeOfDeath: DeathCause`, `materialsDiscovered: Set<Material>`, `creaturesKilled: [CreatureKind: Int]`, `wandLoadout: [Wand]`
- `RunSummary.encode()` / `decode()` for persistence (if not already present)

**Host/UI (AppleHost/GamePresentation):**
- `DeathSummaryScreen` — full-screen overlay shown on death
  - Large "Run Ended" title with cause of death (e.g., "Consumed by Lava", "Fell into the Abyss", "Slain by Emberwing")
  - Stats panel: Depth, Gold, Time, Perks (icons + names), Materials Discovered (icons), Creatures Killed (counts), Final Wand
  - Buttons: "Restart Run" (same seed), "New Run" (new seed), "Title" (save summary, return to title)
- Integration with `RunRequestGate`: death triggers summary screen, not immediate restart
- `RunSummary` persisted to save slot (via `run-save-resume` v4 codec) on "Title" or auto-save

**Integration:**
- `CaveRun` and `StreamedRun` produce `RunSummary` on death via `RunOutcome.died(cause:)`
- `GameModel` presents `DeathSummaryScreen`; handles button actions
- `save-slots-ui-title` (merging) shows recent run summaries in title picker

**Sandbox scenario:**
- `DeathSummary` — scripted death by lava at tick 200, verifies summary screen appears with correct stats

## Acceptance

- Death in Cave Run or Streamed Run shows `DeathSummaryScreen` with all stats populated
- Cause of death matches actual `DeathCause` (contact, explosion, fire, lava, acid, fall, void)
- "Restart Run" restarts same seed, same depth; "New Run" generates new seed; "Title" saves and exits
- Run summary persisted to save slot (requires `run-save-resume`); appears in title picker
- Sandbox scenario renders death summary screen to MP4
- `swift test --parallel -c release` passes

## Result

Written at delivery.