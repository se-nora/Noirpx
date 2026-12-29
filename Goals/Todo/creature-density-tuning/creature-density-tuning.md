---
id: creature-density-tuning
title: Set how many creatures attack on each Cave Run level
status: todo
priority: 46
complexity: 4
track: noita
depends: [creature-roster-breadth, creature-density-spike, streamed-creature-habitat-gaps]
blocked-by: [nora-decision-creature-limits]
areas: [entities, worldgen, streaming]
group: creature-density-tuning
runner: claude
refinement-costs: 1.69
refinement-costs-architect: 0.57
refinement-costs-manager: 0.97
refinement-costs-po: 0.15
---

## Why
Levels should get harder in the steps the project owner chose, and stay there as species are added. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- Apply the limit set the owner picked on the `creature-density-spike` page (`docs/comparisons/creature-density-spike/`) by cutting budgets in `CaveBiomeRoster.swift`, starting with levels 3 and 7. Record the answer in `## Result`.
- Budgets are only cut, never raised to reach a limit. The hexmage and worms must fit inside the limits, whether they land before or after.
- The streamed world reads the same roster; list its density changes.
- Non-goals: damage, health, new species, a hard cap in the planner, streamed-only limits.

## Acceptance
- A fixed-seed test holds an eight-entry limit table and fails when any of seeds 42 and 1-8 exceeds its level's limit.
- Every level still places at least four species, and the Cave Run placement test still passes.
- The streamed density floor from `streamed-creature-habitat-gaps` still passes.
- Moved pins are listed and same-seed replays match.
- A showcase shows level 3 or 7 after tuning.
