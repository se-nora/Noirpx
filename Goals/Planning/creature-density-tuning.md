---
id: creature-density-tuning
title: Set how many creatures attack on each Cave Run level
status: planning
priority: 46
complexity: 5
track: noita
depends: [creature-roster-breadth]
blocked-by: []
areas: [entities]
runner: claude
---

## Why
The wider rosters raised creature counts on every level (level 3 nearly doubles its attackers, level 7 reaches 15), no test limits attackers above level 1, and nobody has play-tested it. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
Measure attackers per level over fixed seeds, propose a limit per level, adjust roster budgets and pin the limits with a test, starting with level 3. The difficulty target is the project owner's decision. No new species or mechanics.

## Acceptance
- A fixed-seed test fails when a level's attackers exceed its stated limit.
- The owner has chosen the limits; without that choice the goal ends blocked.
- Changed pinned values are listed and same-seed replays match.
