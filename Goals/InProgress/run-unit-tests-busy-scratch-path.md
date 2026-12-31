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
