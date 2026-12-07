---
id: sandbox-border-sanctuary-wall
title: Restore the indestructible sandbox border and pin rendering of every material
status: inprogress
priority: 30
track: infra
runner: claude
complexity: 2
depends: [sandbox-showcase-mode, render-material-color-exhaustive]
blocked-by: []
areas: [tooling]
---

## Why

The sandbox border ring is `.solid` only because the headless rasterizer
trapped on material 16. A `.solid` ring can be destroyed by paint, digging or
explosions. And scenario validation accepts any `Material`, so a scenario
using one the renderer cannot draw would crash the headless render, leaving a
hidden partial file and an orphaned ffmpeg process.

## Scope

- Set `SandboxRunner.borderMaterial` to `.sanctuaryWall`; remove the
  rasterizer-limitation sentence from its doc comment and from PLAN.md
  "Sandbox scenarios" > Runner.
- Add a default-tier test that renders an authored scenario containing every
  `Material.allCases` value through the `--scenario` render path, so a
  renderer gap fails a test, not a production render.

Non-goals: new materials, changes to scenario validation, changes to the
catalog scenarios' layouts or durations.

## Acceptance

- `SandboxRunner.borderMaterial == .sanctuaryWall`, and a runner test
  asserts every edge cell of a fresh world is `.sanctuaryWall`.
- A default-tier test renders a scenario that contains every
  `Material.allCases` value, finishes without trapping, and reports
  ceil(durationTicks/2) frames.
- Every SandboxShowcaseTests event tick and position is unchanged.
- `--scenario` renders of the three catalog scenarios still exit 0 with 300,
  120 and 53 frames.
- grep finds no text, outside history, saying the rasterizer cannot draw
  material 16.
- `scripts/checks.sh <worktree> --quick` passes.

## Result

The sandbox edge ring is the indestructible `.sanctuaryWall`. A runner test
checks every edge cell and that paint cannot open the ring, and a default-tier
test renders every `Material.allCases` value through `ScenarioRender.render`.
Per-tick interior materials, creatures and player state of all four catalog
scenarios are identical before and after.

The frame counts in Acceptance are out of date: the catalog has four scenarios,
rendering at 185 (lava-meets-water), 120 (firebolt-oil-pool), 53
(creatures-lava-trench) and 69 (lava-through-fire) frames.

No showcase scenario: only the sandbox harness changes, there is no new game
interaction to show, and catalog changes are a non-goal.

QA ran (the diff touches a comment under `Sources/GamePresentation/`). The
visual check is a launch check: the Release macOS app reached the main menu.

Unverified dimensions:

- The rendered MP4s and the ring's pixel colours were not inspected.
- Digging and explosions against the ring rest on the existing sanctuary
  tests; the new runner test covers paint only.
- No physical-device or performance measurement.
