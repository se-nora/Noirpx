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

## Result

The `explosion-brush`, `streamed-run` and `streamed-gallery` routes type seed 7
on the title's seed keypad. The route test asserts that seed and full health for
all three, names the seed (or says no run is loaded) when a route fails, and
fails if a streamed route draws its own seed. `docs/game-states.md` describes
the routes. Players' Streamed Run button still picks a random seed.

Showcase: none (test tooling only).

Seed 7 was the first and only seed tried for these routes. No idle player died
at the routes' own starts: at least 1800 ticks each at health 100, and a
420-second footprint run of `streamed-run` never sampled health below 100. With
the override `--streamed-run corridor:2048`, seed 7 dies of the fall (tick 222,
depth 2696). That start is not a route's own and not spawn; the docs name it.
The seed of the original failure was not recorded, so its cause is unknown.

Side effects: no route presses the Streamed Run button any more (the title route
checks it is clickable, and hosted tests dispatch its action), and
`footprint-run.py streamed-run` now always measures seed 7.

Unverified: the visual check is recorded UNVERIFIED (QA opened all six captures
and they match, but its role may not record the verdict); muted windowed launch
(denied by the pass's permission mode); other start overrides and depths; iOS
and physical devices. The new tests were not run red on `main`; deliberate
breakages showed them failing instead.
