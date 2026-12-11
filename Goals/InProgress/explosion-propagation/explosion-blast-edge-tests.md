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

Tests only, no rule change. New `Tests/SimulationCoreTests/ExplosionBlastEdgeTests.swift` covers frozen-cell shadowing, the world edge and corner, truncation at `maxBlastCellsPerTick` in y-then-x order, the impact origin on a destructible wall and on a diagonal shot into an indestructible wall, and the diagonal staircase leak (pinned as the accepted limit, with a 4-connected control). `ExplosionBlastShapeTests` adds the crumble invariant over every disk cell up to the radius.

One defect found: cells past the cap are claimed but left unchanged. `testCapClaimsTruncatedCellsItLeavesUnchangedDefect` pins it and `Goals/Planning/explosion-propagation/explosion-cap-claims.md` tracks it.

Checks: filtered `ExplosionBlast(Edge|Shape)Tests` 22 passed; `checks.sh --quick` passed with zero warnings. Temporary source mutations (frozen cells stop absorbing, bounds guards removed, apply order x-then-y, impact origin condition widened and narrowed) each failed their named test and were reverted.

QA skipped: tests only in `sim-rules`, no host, presentation or Metal files, and review plus test results cover every criterion. Showcase exempt: tests only.

Unverified: macOS and iOS app builds are left to delivery (no app sources changed). The projectile tests depend on the current bomb speed and gravity and fail loudly if those are tuned.
