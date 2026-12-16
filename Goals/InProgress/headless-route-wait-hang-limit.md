---
id: headless-route-wait-hang-limit
title: Headless route waits hold on a busy machine
status: inprogress
priority: 6
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`hosted-test-wall-clock-guards` gave every hang-guard wait in `AppleHostTests/`
one generous shared limit, because delivery gates run at background priority
and load averages near 70, where hosted tests run 20 to over 100 times slower.
The headless route scripts still carry their own short limits:
`scripts/headless-states/*.script` has 21 `until ... timeout=` lines in 19
scripts (`until loaded timeout=120000`, `until hurt timeout=30000`,
`until screen=died timeout=60000`). `HeadlessStateRouteTests` runs them as
hosted tests, so under the same load they fail on the clock and cost a whole
checks run, as the 30 s waits did.

## Scope

- One shared generous limit for the route waits: a script-level default or a
  route-runner cap derived from one constant, chosen where it is smallest to
  change (`AppleHost/Headless/HeadlessCommand.swift` accepts `timeout=` values
  in `HeadlessCommand.millisecondsRange`, `0...3_600_000`; the limit stays inside
  that range). The scripts then stop repeating per-script numbers for waits that
  only guard against a hang.
- A route whose event never fires still fails with its own message, and a
  passing route is no slower: a wait returns as soon as its condition holds.
- `docs/game-states.md` describes the script wait syntax; update it if the
  syntax or default changes.
- Non-goals: `AppleHostTests/` waits other than `HeadlessStateRouteTests`
  (`hosted-test-wall-clock-guards`), the dig-to-exit route
  (`headless-dig-to-exit-timing-independent`), `scripts/hosted-test-watchdog.py`
  limits.

## Acceptance

- `grep -rn "timeout=" scripts/headless-states` shows no wait whose number is
  below the shared limit, or no `timeout=` at all when the default applies; the
  Result lists each former hit and its disposition.
- With the shared limit lowered to a few seconds (local, not committed), a route
  whose event never fires fails with its own message in about that time; the
  failure text is quoted in `## Result`.
- `HeadlessStateRouteTests` passes at default priority and the wall time of each
  route is within 10% of before; the figures are in `## Result`.

## Result

Written at delivery.
