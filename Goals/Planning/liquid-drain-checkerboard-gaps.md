---
id: liquid-drain-checkerboard-gaps
title: Drained liquid leaves a checkerboard of gaps that never refills
status: planning
priority: 35
complexity: 5
track: noita
depends: [character-liquid-coupling]
blocked-by: []
areas: [sim-rules]
runner: claude
---

## Why

The `liquid-current-carry` showcase (from `character-liquid-coupling`) drains a water channel at x 61-62. The columns next to the drain empty and a regular checkerboard of empty cells spreads left through the water and never refills, although water above or beside each gap should fall or flow in. PLAN.md pillar 1 (believable materials) expects liquid to settle. The pattern points to an update-order or alternating-cell rule in the liquid step, and it also shapes the flow field the character is pushed by.

## Scope

- Reproduce it in a focused simulation test (a water-filled box, one drained column, N ticks) and describe the cause (update order, parity or direction alternation, flow budget) in the goal result.
- Fix the liquid rule so the gaps fill, or document why the pattern is intended and drop the goal.
- Check whether `liquid-u-tube-leveling` shares the root cause and note it.
- Out of scope: the flow field itself, character coupling, new materials.

## Acceptance

- A test fails on main and passes after the fix: a drained water box leaves no isolated empty cells inside the body of water after a bounded number of ticks.
- Replay goldens and scenario fingerprints that move are re-recorded with the reason; the `liquid-current-carry` fingerprint change is explained in the result.
- A showcase scenario or an updated `liquid-current-carry` shows the drain without a persistent lattice.

## Result
