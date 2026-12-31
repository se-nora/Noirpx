---
id: scenario-capture-watchdog-outside-sigkill
title: An outside kill of the capture watchdog's ffmpeg stub can be diagnosed
status: todo
priority: 30
complexity: 1
epic: tooling
depends: [scenario-capture-stub-death-evidence, selftest-kills-own-processes-only]
blocked-by: []
areas: [tests-infra]
runner: claude
group: scenario-capture-watchdog-outside-sigkill
refinement-costs: 7.67
refinement-costs-architect: 2.19
refinement-costs-manager: 4.82
refinement-costs-po: 0.66
---

## Why

`ScenarioCaptureTests/testWatchdogFailsARenderWhoseFFmpegNeitherReadsNorExits`
failed a delivery run with "Expected failure ... none recorded" after 2.887 s,
less than its 5 s stall limit. SIGKILL sent to its ffmpeg stub by hand gives the
same log, so the hypothesis is that something outside the test killed the stub.

It happened again on 2026-12-31 at 15:35:50 (local time) in a `--quick` run in
the worktree `daily-world-january-3-failures`: the stub ended with status 9 after
4.4 s. The same check passed on the next run. The sender is unknown again.

The sender is unknown and cannot be established from what that run left: a
process is not told who sent SIGKILL, and tracing the sender needs root. Two
things are in reach: a recurrence explains itself, and the repository's check
scripts stop signalling processes that are no longer theirs.

## Scope

No code changes live in this parent. Its sub-goals are independent:

- `scenario-capture-stub-death-evidence`: the failing test reports how and when
  the stub died and what else was running.
- `selftest-kills-own-processes-only`: check scripts signal only processes that
  are still theirs. This is a defect of its own, not the fix for the failure
  above.

What is known about other senders:

- Parallel load alone is not one: 320 of 320 runs passed, 40 at a time.
- `reap_test_processes` in the autoloop kills test runner processes only.
- Another test's watchdog only signals descendants of its own process.
- An agent's manual `kill` of a leftover-looking `/bin/sleep 3600` and a
  memory-pressure kill by the system are both possible; neither has evidence.

A later failure carrying the evidence report is filed as a new planning goal
that names the sender or the cause.

## Acceptance

- [ ] Both sub-goals are merged.
- [ ] `## Result` states that the sender of the observed kill is unnamed and the
      failure can happen again, and names any recurrence seen since the evidence
      report shipped (or says none was found in the delivery logs looked at).

## Result
