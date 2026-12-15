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
   timeout plus a slack stated in `## Result

The host probes in `scripts/hosted-test-watchdog.py` now run through one shared
helper, `run_bounded` (own session via `start_new_session`, `communicate(timeout)`,
`killpg(SIGKILL)` on the deadline, a bounded reap of `KILL_PS_REAP_SECONDS`,
streams closed), the same pattern as `kill_trees`. `host_table` and
`probe_output` use it, so `host_processes` and `gather_evidence` inherit it. No
`subprocess.run` call remains in the file. Timeout values, output format,
fallback text, `kill_trees` and `scripts/build-limit.py` are unchanged.

Real defect: on this Python (3.9) `subprocess.run(timeout=)` kills the direct
child and returns without waiting for pipe EOF, so main did not hang; it
leaked the pipe-holding descendant. The new cases are therefore red on main by
survivor, not by time. The timing window in the cases guards a hang coming back
on another Python.

Four self-test cases in `scripts/test-hosted-test-watchdog.sh`
(`probe-pipe-hold-host-table`, `-host-processes`, `-output`, `-evidence`), with
PATH shims for ps, stat and id whose child holds the pipe. Each asserts the shim
ran, the exact plain-timeout `unavailable (...)` reading, the timing, and that
every holder pid is dead afterwards.

Slack: asserted bound is 3 s per probe call; measured overshoot is at most
0.01 s (host_table 2.00 s, host_processes 7.01 s for 2+5 s, stat 2.00 s and id
2.01 s, gather_evidence 6.01 s for 2+2+2 s).

RED ON MAIN (main's watchdog byte-identical, scratch runner):
- probe-pipe-hold-host-table: pipe holder 36876 of the ps shim survived the probe
- probe-pipe-hold-host-processes: pipe holder 38412 of the ps shim survived the probe
- probe-pipe-hold-output: pipe holder 39099 of the stat shim survived the probe
- probe-pipe-hold-evidence: pipe holder 39512 of the ps shim survived the probe

Evidence: `sh scripts/test-hosted-test-watchdog.sh` exit 0; `scripts/checks.sh
--quick` exit 0; `python3 scripts/build-limit.py` prints usage (imports fine).
Code review APPROVE (opus), PO ACCEPT (opus).

QA skipped: tooling-only goal (areas tooling, tests-infra), no app, AppleHost,
Xcode project, GamePresentation or Metal paths touched; reviewer APPROVE and
tester PASS give command evidence for every criterion. No showcase scenario:
tooling goal, exempt. No visual check: no visual areas.

Unverified: probe timing under a loaded heavy slot (self-test ran alone; bound
is generous). `--full` and app builds are run by `merge-goal.sh`.
