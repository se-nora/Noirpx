---
id: checks-hosted-host-low-swap-kill
title: The delivery gate survives memory pressure on a busy machine
status: planning
priority: 25
track: tooling
depends: []
blocked-by: []
areas: [app-host]
---

## Why

Delivery runs of `checks.sh --full` for `audio-doppler-mix3d` (2026-12-13)
lost the hosted test host to `signal kill` while load averages were between
about 30 and 65. For the kill near 03:12, the system wrote
`JetsamEvent-2026-12-13-031209.ips` (reason `low-swap`, largest process
`Noirpx`) on a 16 GB machine. A later kill near 03:57, during
`HeadlessStateRouteTests.testEveryRouteReachesItsScreen`, has no such report,
so its sender is unknown. A killed host fails the whole gate.

## Scope

Measure the test host's memory across the hosted suite, then reduce its peak or
keep the gate from starting while the machine is short of memory. Unproven lead:
hosts created by earlier tests stay alive, so the footprint grows through the
suite. Related: `sanctuary-route-load-flake`.

## Acceptance

1. The host's peak memory over the hosted suite is recorded, with the tests that
   raise it most.
2. A documented measure lowers that peak or refuses to start the step when
   memory is too low, with a test or command that shows it.
