---
id: explosion-blast-edge-tests
title: Cover the blast rule's edge cases with tests
status: inprogress
priority: 40
complexity: 3
track: infra
depends: [explosion-blast-shape]
blocked-by: []
areas: [sim-rules]
group: explosion-propagation
runner: claude
---

## Why

The round, shadowed blast rule has paths that no test pins, so a later change could alter them unnoticed.

## Scope

Tests only, next to `Tests/SimulationCoreTests/ExplosionBlastShapeTests.swift`. No rule change. A defect found here is recorded as its own goal.

## Acceptance

- Tests cover: a frozen cell shadowing what is behind it; a blast at the world edge; truncation by `maxBlastCellsPerTick` in y-then-x order; a destructible-wall hit keeping the impact cell as origin; a diagonal shot into an indestructible wall blasting from the last free cell.
- The crumble invariant (no reached cell that meets the crumble condition stays `solid`) is asserted for every reached cell up to radius r, not only within distance 2.
- A diagonal staircase-wall case either pins the current leak with a test named for that intent, or shows it as a defect with a follow-up goal.

## Result
