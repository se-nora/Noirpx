---
id: swiftpm-run-file-cache
title: Make SwiftPM tests faster by better scheduling and by sharing generated worlds
status: inprogress
priority: 5
track: tooling
depends: [starting-run-cache]
blocked-by: []
areas: [sim-engine, tests-infra]
runner: claude
complexity: 7
---

## Why

The project owner wants faster tests, and wants the gap explored that the
non-hosted (SwiftPM) tests cannot share generated worlds between their
processes. The owner did not ask for files; the id is historical.
`starting-run-cache` builds the in-memory cache and only opts hosted tests in.

Known from a review of the runner and the logs of five Release runs. Every
saving below is simulated; nothing was built or run for it:
- `scripts/run-unit-tests.py` records a skipped test at about 0.001 s. After a
  quick run, the next slow-tier run in that worktree treats the slow tests as
  free, packs them into large batches and starts them last. Simulated step:
  1178-2273 s as now, 800-1108 s with skipped tests run first and alone.
- Tests of 3 s or more run alone, so each long `BossArenaGenerationTests` test
  rebuilds the 12 worlds of its class fixture.
- After the generator hoist of `starting-run-cache`: grouping tests by world
  saves about 44-57 s; free sharing between all processes, the ceiling, about
  77-103 s.
- XCTest runs the tests of one process one by one, so one process is much
  slower, and moving the suite to Swift Testing is not wanted here.

## Scope

In this order, one commit each:

1. **Runner estimates.** A skipped test's duration is never used as its
   estimate; such tests run alone and first. Add a self-test for a quick run
   followed by a slow-tier run.
2. **Shared fixtures.** Tests that share a costly static fixture form one
   batch, starting with `BossArenaGenerationTests`. The per-test CPU and wall
   limits still hold.
3. **Group by world.** Opt SwiftPM tests into `StartingRunCache` one by one,
   with the skip rule and verdicts of `starting-run-cache` (Scope 4). The cache
   logs the keys each test used beside the timings file; the runner batches by
   key, capped at about 120 s. Tests without a key are packed as now.
4. **Explore sharing between processes.** Time, without adopting it, a format
   that carries the generated terrain, held in shared memory (`shm_open` or a
   mapped file), against generating. A live Swift world cannot be shared, so
   readers rebuild their objects from bytes. The existing save format
   regenerates the terrain on restore (549 of 1654 ms CPU after the hoist) and
   does not count; decoding alone measured 95 ms.

Build sharing between processes only if step 3 leaves at least 30 s of wall
time in repeated generation and the step 4 format loads in under a quarter of
the time of generating. If both hold, propose it as a follow-up goal.

Any such sharing, then or later, must never serve a world built by other code,
must tolerate concurrent writers and must fail loudly on a damaged entry.

## Acceptance

- [ ] The SwiftPM step is timed on one build before and after each of steps
      1-3, at least 3 runs each, with machine load stated. A step that saves
      nothing measurable is dropped and said so.
- [ ] Self-tests cover steps 1 and 2; no test is lost or run twice.
- [ ] Step 4 figures (size, write, load, generate; CPU and wall) and the
      decision on sharing are in `## Result`.
- [ ] All checks pass; no new warning; iOS and macOS builds succeed.

No showcase scenario: nothing visible or behavioural changes.

## Result

Written at delivery.
