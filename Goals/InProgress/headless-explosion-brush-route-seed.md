---
id: headless-explosion-brush-route-seed
title: Make the explosion-brush headless route independent of the random run seed
status: inprogress
priority: 40
track: noita
depends: []
blocked-by: []
areas: [app-host]
runner: claude
complexity: 3
---

## Why

`scripts/headless-states/explosion-brush.script` starts a streamed run with a
random seed and waits in it while creatures and gravity act on the player.
`HeadlessStateRouteTests.testEveryRouteReachesItsScreen` failed once in a
delivery because the run ended "died" instead of "playing", on a branch that
does not touch gameplay. A rare failure like that stops any delivery.

Observed on `main` at 0.353.0: 46 runs without a death; 3 of them lost 15 or 16
health during the first wait while the player fell. The failing seed was not
recorded.

## Scope

- Every route that starts a streamed run can pin its seed, or otherwise cannot
  die from what the seed generates.
- The route test reports the run's seed when a route ends on the wrong screen.
- If a specific seed kills an idle player at spawn, report it as a game defect.

## Acceptance

- The route test failure message names the seed.
- The `explosion-brush` route reaches the same state on repeated runs: same
  seed, same health.
- `docs/game-states.md` describes the route as it now behaves.
- Showcase: test tooling only; state that in `## Result`.
