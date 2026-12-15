---
id: watchdog-host-probe-pipe-hold
title: The hosted-test watchdog's host probes return within their timeout when a child holds the pipe
status: inprogress
priority: 5
complexity: 3
track: infra
depends: []
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

The host probes in `scripts/hosted-test-watchdog.py` (`host_table`, used by
`host_processes`, and the other probe around line 362) call
`subprocess.run(..., stdout=PIPE, timeout=...)` with timeouts of
`PROBE_TIMEOUT_SECONDS` (2 s) and `KILL_PS_TIMEOUT_SECONDS`. On a timeout
`subprocess.run` kills only the direct child and then waits for the pipe to
close, so a child of the probe that keeps the output pipe open makes the probe
block past its timeout, possibly forever. A probe is meant to read
`unavailable (...)` and never stall the watchdog. `kill_trees` in the same file
already avoids this: each read runs in its own session and its process group is
killed on the deadline (merged by `kill-trees-slow-process-table`).

## Scope

- The host probes in `scripts/hosted-test-watchdog.py` (`host_table`,
  `host_processes`, and every other `subprocess.run(..., timeout=)` probe in
  that file), and cases in `scripts/test-hosted-test-watchdog.sh`.
- Use the same pattern as `kill_trees`: own session, `killpg` on the timeout,
  prefer one small shared helper over a second copy.
- Non-goals: the probes' timeout values, their output format and fallback text,
  `kill_trees`, `scripts/build-limit.py`.

## Acceptance

1. With a PATH shim whose child holds the output pipe (the shim exits or sleeps,
   its background child keeps stdout open), each probe returns within its
   timeout plus a slack stated in `## Result` (measured), without raising, with
   the same `unavailable (...)` reading as a plain timeout.
2. Each case is red on main's `scripts/hosted-test-watchdog.py` and green on the
   branch; no process of the shim is left alive.
3. Existing probe timeouts, output and the watchdog self-test are unchanged and
   pass.

## Result

Written at delivery.
