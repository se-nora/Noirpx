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

## Result

The smoke script's `until` waits and `dig-to-exit` now use the shared 600 s hang
limit, and the hosted tests no longer repeat it as a literal. The smoke script's
own app watchdog is 900 s (was 300 s), so it does not cut off a single 600 s
wait. No showcase scenario: tooling only.

With the limit lowered to 5 s (local Release build, then restored), both
never-firing waits exited with status 4:

- title screen, `until screen=paused`:
  `{"error":"timed out after 5000 ms (screen title)","ok":false}`
- in a run, `until sanctuary`:
  `{"error":"timed out after 5000 ms (screen playing)","ok":false}`

The first full delivery run failed
`HeadlessHostTests.testPointerCellRecomputedAsCameraMoves`, also a wall-clock
dependency: the host draws no frame while a `key d hold=1500` sleeps, so the
character never walked and the test passed only while the camera was still
settling. It now holds `d` and steps frames until the camera moves sideways; the
three hosted headless suites pass with it (37 tests).

On the restored code: `HeadlessCommandTests` (8), `HeadlessHostTests` (26) and
`HeadlessStateRouteTests` (3) pass, `scripts/headless-smoke.sh` prints `PASS`
with 6 captures, and `checks.sh --quick` exits 0 (the app-build warning gate is
left to delivery).

Unverified: the `dig-to-exit` timeout message under a lowered limit (the throw
is unchanged), the 900 s watchdog firing, behaviour under real delivery load,
and iOS. The 900 s watchdog is still a fixed clock: several slow waits together
can reach it before any one wait fails.
