---
id: creature-density-spike
title: Choose how many creatures may attack on each Cave Run level
status: todo
priority: 46
complexity: 4
epic: creatures
depends: [cave-run-creature-habitat-gaps]
blocked-by: []
areas: [entities]
group: creature-density-tuning
runner: claude
---

## Why
The wider rosters raised creature counts on every level (level 3 nearly doubled its attackers, level 7 reaches about 15), no test limits attackers above level 1, and nobody has play-tested it. The difficulty target is the project owner's choice. Serves PLAN.md pillar 3 (Hostile caves).

## Scope
- Measure attackers per level (those that pass `canDamagePlayer`) over seeds 42 and 1-8 after `cave-run-creature-habitat-gaps`: mean, maximum and counts by kind.
- Count the attackers that have the start or the descent route inside their detection radius.
- Offer three limit sets, each with the exact roster budget edits, the counts those edits measure and their effect on streamed density against the floor. Edits are tried locally and not shipped.
  - A: keep the peaks measured after that goal.
  - B: a steady climb, 3, 4, 5, 6, 7, 8, 10, 12 on levels 1-8 (provisional recommendation; confirm against the measurements).
  - C: a lighter set, its numbers written out.
- Limits are ceilings: budgets are only cut, never raised to reach a limit. Leave room on levels 5-8 for the hexmage and worms.
- Non-goals: any shipped roster change, damage, health, new species, a hard cap in the planner, changing the level scale.

## Acceptance
- `docs/comparisons/creature-density-spike/index.html` shows today's counts and the three sets as tables and charts, with level maps marking attackers per option, plus `overview*.png`.
- `scripts/render-page.sh docs/comparisons/creature-density-spike/index.html <dir>` prints `PAGE OK` and its `page.png` was looked at.
- The repository diff ships no roster or simulation change.
- `## Result` names the page, states what was not verified, and ends with this question as its own last paragraph: "At most how many creatures that can hurt you should each Cave Run level hold?" with choices A, B and C and the recommendation.
