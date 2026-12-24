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

## Result

The hosted test step now records the host's memory per test
(`hosted-host-memory-profile`), prints a post-mortem when the host dies during a
test (`hosted-host-kill-post-mortem`), and waits for, then insists on, 3072 MB
of free memory before it starts (`hosted-memory-headroom-gate`). This goal made
the comment of the unchanged 6144 MB ceiling cite the measured peak.
`scripts/checks.sh <worktree> --quick`: passed (4589 XCTest passed, 52 skipped;
65 Swift Testing tests passed). Code review: APPROVE.

MB values are rounded down, as the watchdog prints them (1 MB = 1048576 bytes).

**Peak.** `HeadlessStateRouteTests testEveryRouteReachesItsScreen` had the
highest peak in all four measured runs and passed in each: 1934, 1934, 1953 and
1967 MB (2063305224 bytes). The ceiling leaves 4177 MB above the highest, about
3.1 times that peak.

**Does the footprint grow through the suite?** It ends higher than it starts,
but it does not climb steadily, and only one run can show it (2026-12-24: 1049
tests, 0 failures, one host process). The median end footprint was 151 MB over
the first 100 tests and 363 MB over the last 100. It was already 351 MB after
test 600, fell to 171 MB after test 794, then rose to 363 MB over the last 255
tests with no drop above 1 MB. What holds that memory (live `GameModel` or
`HeadlessHost` objects, caches, the allocator) is unknown. It is far below the
ceiling, and it says nothing either way about the 2026-12-13 kills: that older
code was never measured. Follow-up: `hosted-suite-footprint-growth` (Planning).

The route test's own memory is mostly released: 259 MB at its start, 799 MB at
its end, 250 MB twelve tests later.

**The other runs cannot answer the question.** Two runs on 2026-12-23 (1042
tests each) failed with exit 65: the host crashed on the uncaught audio
exception `player did not see an IO cycle.` and was relaunched 147 and 72 times.
Each relaunch is a fresh process, so their final footprint says nothing about
growth. The relaunches also explain their 279 and 210 rows with `-`: a test that
crashed has no end reading, and a new host is not read until the watchdog next
lists processes, at most about every 2 s. The clean run has one such row, its
first test. The fourth run's per-test table (from `hosted-host-memory-profile`,
1030 tests, 0 failures) was not kept. Follow-up for the exception:
`hosted-audio-restart-crash` (Planning).

Not verified:

- Growth rests on one run, and the four runs came from different branches.
- Spikes between two readings are not seen.
- That the gate prevents a low-swap kill, and a real wait or refusal on a loaded
  machine.
- What sent the 2026-12-13 kill near 03:57.

No showcase scenario: tooling only.

QA skipped: tooling only (`areas: [tests-infra]`, no app, presentation or
shader path changed), and the code review and test run cover all three
acceptance criteria.
