---
id: checks-hosted-host-low-swap-kill
title: The delivery gate survives memory pressure on a busy machine
status: inprogress
priority: 6
complexity: 2
track: tooling
depends: [hosted-host-memory-profile, hosted-memory-headroom-gate, hosted-host-kill-post-mortem]
blocked-by: []
areas: [tests-infra]
group: checks-hosted-host-low-swap-kill
---

## Why

Delivery runs of `checks.sh --full` for `audio-doppler-mix3d` (2026-12-13)
lost the hosted test host to `signal kill` while load averages were between
about 30 and 65. For the kill near 03:12, the system wrote
`JetsamEvent-2026-12-13-031209.ips` (reason `low-swap`, largest process
`Noirpx`) on a 16 GB machine. A later kill near 03:57, during
`HeadlessStateRouteTests.testEveryRouteReachesItsScreen`, has no such report,
so its sender is unknown. A killed host fails the whole gate.

Refinement found that the memory ceiling in `scripts/hosted-test-watchdog.py`
(6144 MB footprint, exit 125) landed on `main` on 2026-12-14, after both kills,
and that no Noirpx jetsam has been recorded since. The remaining gaps are that
a gate run records no memory at all and that nothing looks at free memory before
the hosted step starts. The 03:57 kill most likely came from xcodebuild's
per-test time allowance (`-default-test-execution-time-allowance 1800`), which
`headless-route-test-case-allowance` covers; it is out of scope here.

## Scope

This parent is delivered after its sub-goals merge, and only closes the idea:

- `hosted-host-memory-profile`: record the host's footprint per test and keep a
  summary of the run, plus a post-mortem when the host dies from outside.
- `hosted-memory-headroom-gate`: refuse (after a bounded wait) to start the
  hosted step when the machine is short of memory.

When the profile's `## Result` shows the footprint growing across the suite
(earlier tests' `GameModel` or `HeadlessHost` objects staying alive), add a
`Goals/Planning/` goal that names the tests it ranks highest and asks for
deallocation checks and cycle fixes there (lead: `SimulationWorker` thread
closure holds `self` strongly, `AppleHost/SimulationWorker.swift` near line 250).
When it shows no growth, say so. Either way set the watchdog ceiling's comment to
the measured healthy peak with a stated margin, in place of "once reached 64 GB".
Related: `sanctuary-route-load-flake` (dropped, covered by
`headless-dig-to-exit-timing-independent`).

## Acceptance

1. Both sub-goals are merged and their `## Result` sections quote the measured
   peak, the tests that raise it most, and the gate's probe values.
2. `scripts/hosted-test-watchdog.py`'s memory-ceiling comment cites the
   measured healthy peak and the margin chosen; `scripts/checks.sh
   <worktree> --quick` passes.
3. This goal's `## Result` states whether the footprint grows through the suite
   and, if it does, names the Planning goal that follows up.
