---
id: headless-smoke-wait-hang-limit
title: Headless smoke and dig-to-exit waits hold on a busy machine
status: inprogress
priority: 8
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`headless-route-wait-hang-limit` moved the route scripts to one 600 s hang
limit. Two short clocks remain on the delivery path. `scripts/headless-smoke.sh`,
which `checks.sh` runs on a full delivery, still passes `timeout=10000` to three
screen waits and `timeout=120000` to `until loaded`. `dig-to-exit`, which the
`sanctuary` route uses, fails after
`HeadlessCommand.digToExitTimeoutMilliseconds` (60 s). Delivery gates run at
background priority under high load, where hosted tests run 20 to over 100
times slower, so either clock can cost a whole checks run.

## Scope

- Drop the `timeout=` suffixes in `scripts/headless-smoke.sh` so the waits use
  `HeadlessCommand.defaultUntilTimeoutMilliseconds`.
- Give the `dig-to-exit` hang guard the same shared limit, keeping its own
  failure message and exit status.
- Replace the `timeout=\(Int(hostTestHangLimit * 1_000))` literals in
  `AppleHostTests/HeadlessHostTests.swift`, which repeat the default.
- Update the docs that state the 60 s limit.

## Acceptance

- `grep -n "timeout=" scripts/headless-smoke.sh` prints nothing and the smoke
  run passes.
- With the shared limit lowered to a few seconds (local, not committed), a wait
  whose event never fires fails with its own message; the text is quoted in
  `## Result`.
- `HeadlessStateRouteTests` and `HeadlessCommandTests` pass.
