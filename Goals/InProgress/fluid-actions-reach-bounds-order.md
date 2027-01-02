---
id: fluid-actions-reach-bounds-order
title: Check bounds before reach in collectFluid and pourFluid
status: inprogress
priority: 60
complexity: 1
epic: player
depends: [character-dig]
blocked-by: []
areas: [character]
runner: claude
refinement-costs: 1.79
refinement-costs-architect: 0.59
refinement-costs-manager: 1.20
---

## Why

`CaveRun.collectFluid(at:)` and `CaveRun.pourFluid(at:)` run the reach
arithmetic (`withinFlaskReach`, `abs(position.x - center.x)`) before checking
`Simulation.coordinateBounds`, so an extreme `Int` target can trap the process.
`CaveRun.dig(at:)` checks bounds first. No shipping input is known to send such a
target; this is hardening of the player's flask tool (PLAN.md pillar 5, player
survival kit).

## Scope

- Reorder the guards in `collectFluid` and `pourFluid`
  (`Sources/SimulationCore/Session/CaveRun.swift`) to bounds before reach, as
  `dig(at:)` does. A status guard already present stays first. No behaviour
  change for in-range targets.
- Tests per method with `Int.min` and `Int.max` on both axes. The `pourFluid`
  test fills the flask first: with an empty flask the call returns before the
  reach arithmetic and the test passes without testing anything. New tests go in
  their own file, not in `MaterialPaletteTests.swift`.
- Showcase: none (no visible change); write that in `## Result`.
- Out of scope: `paintFromPalette`, which has the same order but is removed by
  `flask-only-liquid-inventory`; the frozen gate
  (`player-fluid-actions-gated`).
- If `flask-only-liquid-inventory` is merged first, the flask placing call it
  adds also checks bounds before reach.

## Acceptance

- `collectFluid` and `pourFluid` (with a non-empty flask) return `false` for
  `Int.min` and `Int.max` coordinates on both axes without trapping.
- All existing flask and fluid tests pass unmodified.
