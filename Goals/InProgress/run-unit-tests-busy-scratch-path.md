---
id: run-unit-tests-busy-scratch-path
title: The unit test runner finds the test bundles while another SwiftPM process holds the scratch path
status: inprogress
priority: 5
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
complexity: 2
---

## Why

`scripts/run-unit-tests.py` stops with `error: test bundle not found: Another instance of SwiftPM (PID: ...) is already
running using '.../.build', waiting until that process has finished execution.../Users/...` when another SwiftPM process
holds the same scratch path. Seen on 2026-12-31, when a Release run overlapped `checks.sh --ios` in one worktree: the
build was thrown away after 523 s and no test ran.

SwiftPM prints that message to stderr without a newline. `run_limited` merges stderr into stdout by default, and
`bin_path` takes the last line of the merged text, so the message becomes part of the path.

## Scope

- `scripts/run-unit-tests.py`: what a command prints on stderr never becomes part of a value the runner reads from its
  stdout: the products path, the test ids, the `xctest` path. When a command fails, the runner still prints both.
- `scripts/test-run-unit-tests.sh`: a regression case.
- Non-goals: `scripts/showcase-videos.sh` (it reads stdout only and is not affected); limits, stall rules, batching.

## Acceptance

- The runner passes when SwiftPM prints its waiting message for each `swift` call. The new self-test case fails with the
  runner of `main`.
- A failing build still shows its compiler errors in the runner's output.
- `sh scripts/test-run-unit-tests.sh` passes with no case removed.

## Result

**Cause.** With a `swift test` holding the scratch path, `swift build --show-bin-path` exits 0 with only the path on
stdout, and the waiting message, without a newline, on stderr. The runner merged the two streams and read the last line.
`swift test list` prints the same message the same way, so a test id could be lost too.

**Fix.** `run_limited` always keeps stderr apart. The products path, the test ids and the `xctest` path are read from
stdout only. A failed command prints both streams, a failed `xcrun --find xctest` included. The Swift Testing pass is
read as a log, not as a value, and still uses both streams.

**Verified.**

- Real SwiftPM processes in a loop on one scratch path: the runner of `main` stops with "test bundle not found: Another
  instance of SwiftPM ...", the fixed runner passes.
- `sh scripts/test-run-unit-tests.sh`: all 44 cases pass with the loop's `scripts/shims` first on `PATH`; no case was
  removed. With the runner of `main` the same file fails at `busy-scratch-path`, with that same error.
- `busy-scratch-path` covers all three `swift` calls (list, products path, Swift Testing pass). `build-error` checks that
  a compiler error reaches the runner's output.

**Not verified.** No real overlap was run on the Noirpx package itself, only on a small one.

Short chain: complexity 2, one runner script and its self-test, own change with one reviewer (APPROVE in round 3).
