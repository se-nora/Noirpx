---
id: hosted-route-daily-seeds
title: Run the headless state routes on the day's seed
status: todo
priority: 11
epic: testing
depends: [test-suite-fable-verdicts]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 7
---

## Why

Ten headless state routes are tested on one fixed seed each, against the daily-seed rule of `AGENTS.md`, because their
script or their assertions depend on what that seed generates. A generation change that breaks the route's state in
every other world goes unnoticed.

## Scope

- The routes in `fixedSeedRoutes` of `AppleHostTests/HeadlessStateRouteTests.swift`: `sanctuary-shop-bought`,
  `streamed-hurt`, `streamed-corridor`, `streamed-died`, `streamed-map`, `streamed-map-local`, `streamed-sanctuary`,
  `streamed-run`, `streamed-gallery` and `explosion-brush`.
- Move each to the day's seed by reaching and asserting its state in a way that holds in any generated world, through
  the route script, the test or a headless command (`AppleHost/Headless/`). The seed-42 offer list that
  `SanctuaryShopTests` pins for the bought route goes with that route's change.
- A route may keep a fixed seed only as a stored-output case: it compares its run with output recorded from that seed.
- No route is pinned to a daily seed that happens to pass. A daily seed that fails shows a bug in the game or in what
  the route assumes, and is fixed.
- Update `docs/game-states.md` where it names a route's seed or what a route shows.
- Out of scope: world generation and game rules, and weakening what a route asserts about its state.

## Acceptance

- During the goal, every moved route passes with each of the five `DailyWorld.seeds`; the committed test types the
  day's seed.
- `fixedSeedRoutes` is empty, or each remaining entry names the stored output it compares.
- Each route still ends in the state its `# shows:` line describes, shown by looking at one capture of it.
- The hosted route tests pass and `scripts/checks.sh --full` passes with no new warning.

## Result

Written at delivery.
