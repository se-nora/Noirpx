---
id: headless-host-surface-wait-hang-limit
title: Headless host start-up surface wait holds on a busy machine
status: todo
priority: 30
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`headless-route-wait-hang-limit` and `headless-smoke-wait-hang-limit` moved the
headless `until` and `dig-to-exit` waits to the shared 600 s hang limit
(`HeadlessCommand.defaultUntilTimeoutMilliseconds`). One short clock remains on
the delivery path: `HeadlessHost.init` (AppleHost/Headless/HeadlessHost.swift,
near line 96) waits a fixed 5 s (`Date(timeIntervalSinceNow: 5)`) for SwiftUI
to build the hidden window's Metal view, then throws
`HeadlessError.surfaceNotReady`. Every headless start goes through it:
`HeadlessRun` (which `scripts/headless-smoke.sh` runs during `checks.sh`),
`HeadlessHostTests` and `HeadlessStateRouteTests`. Delivery gates run at
background priority under load, where hosted tests run 20 to over 100 times
slower, so a 5 s start-up clock can fail a whole checks run with no real hang.

## Scope

- Replace the fixed 5 s deadline in `HeadlessHost` with a limit derived from
  the shared hang limit (or a named constant next to it in
  `HeadlessCommand.swift` with a comment saying why it differs), keeping the
  `surfaceNotReady` error, its message and its exit status 1.
- Keep the outer clocks that cover start-up in order, so a stuck surface fails
  with its own message rather than an outer watchdog: `START_TIMEOUT_SECONDS`
  in `scripts/noirpx-headless`, the start-up allowance in
  `scripts/footprint-run.py` (`GOTO_TIMEOUT_SECONDS` and its comment), and the
  app watchdog `limit` in `scripts/headless-smoke.sh`. Each must exceed the
  start-up limit plus whatever it also covers after start-up; state each
  budget in a comment.
- Update docs that state start-up timing (`docs/interfaces/host-and-input.md`,
  `docs/game-states.md`, `README.md`) if any do.
- Out of scope: the `until`/`dig-to-exit` limits, hosted-test case allowances
  (`headless-route-test-case-allowance`), any non-headless code path.

## Acceptance

- `grep -n "timeIntervalSinceNow: 5" AppleHost/Headless/HeadlessHost.swift`
  prints nothing, and a test in `AppleHostTests` pins the start-up surface
  limit to its source constant.
- Each outer clock named in Scope is larger than the start-up limit plus what it
  covers after start-up; `## Result` lists each value and its budget.
- With the start-up limit lowered locally (not committed) and the surface kept
  from appearing (local change, not committed), a headless start fails with
  `the hidden window never built its Metal view` and exit status 1, not an
  outer watchdog message; the text and status are quoted in `## Result`.
- `scripts/headless-smoke.sh` passes, and `HeadlessHostTests`,
  `HeadlessStateRouteTests` and `HeadlessCommandTests` pass.
- `python3 scripts/footprint-run.py`'s self-test (`scripts/test-footprint-run.sh`)
  passes.

## Result
