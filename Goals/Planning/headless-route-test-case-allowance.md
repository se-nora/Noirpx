---
id: headless-route-test-case-allowance
title: The all-routes hosted test fits its allowance on a busy machine
status: planning
priority: 40
complexity: 4
track: tooling
depends: []
blocked-by: []
areas: [tests-infra]
---

## Why

`HeadlessStateRouteTests` runs every headless route inside one test case, and
`scripts/checks.sh` gives a hosted test case 1800 s. The case takes about 128 s
on a lightly prioritised run. At the 20x to 100x slowdown seen for hosted tests
under delivery load it would take 2,600 to 12,800 s, so the case allowance, not
the 600 s per-wait limit, would fail first. The slowdown of this case has not
been measured.

## Scope

- Measure `HeadlessStateRouteTests` at background priority (`taskpolicy -b`) and
  record the load average. The same run shows whether the route waits hold
  under delivery conditions, which `headless-route-wait-hang-limit` left
  unverified.
- If it does not fit the allowance with margin, split the routes into separate
  test cases or give this case its own allowance.

## Acceptance

- `## Result` states the measured background-priority wall time and load, and
  the margin to the allowance that applies.
