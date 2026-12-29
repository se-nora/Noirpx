---
id: hosted-host-kill-real-run-check
runner: claude
title: The kill post-mortem is checked against a real hosted run
status: todo
priority: 60
complexity: 4
track: tooling
depends: [hosted-host-kill-post-mortem, hosted-test-watchdog-unwatched-under-load]
blocked-by: []
areas: [tests-infra]
refinement-costs: 1.92
refinement-costs-architect: 0.55
refinement-costs-manager: 1.37
---

## Why

The `hosted post-mortem:` block of `scripts/hosted-test-watchdog.py` was only
exercised with a fake host. If xcodebuild prints a `failed` line for a test
whose host was killed, the block is hidden in the case it was written for, and
a missing block would wrongly read as "no kill". README marks this unverified.

## Scope

- Build and run as `scripts/checks.sh` does (its `build_hosted_release` step,
  then the watchdog with `--memory-report` around
  `xcodebuild test-without-building`), in the background with output in a file,
  holding a heavy slot, with no app window taking focus.
- Two runs: one `-only-testing` a single test long enough to kill, and one where
  other tests follow it, to see a relaunch.
- After the test's `started.` line, find the host pid with
  `ps -axww -o pid=,args=`, confirm its path is this worktree's
  `DerivedData/mac-release-testable` app, and `kill -9` that pid only.
- If a `failed` line hides the block: change the trigger in `MemoryProfile` or
  `write_post_mortem` and add the observed output shape to
  `scripts/test-hosted-test-watchdog.sh`.
- Correct the README and docstring to the observed behaviour.
- Non-goals: naming a cause of death; memory limits; `checks.sh`. A fake host is
  not a substitute for the real run.

If a needed command is refused or the host never connects, do not work around
it: end blocked, quoting the command and the error.

## Acceptance

- [ ] `## Result` quotes, for both runs, the xcodebuild lines around the kill,
      the watchdog's stderr and the exit code, and says whether a `failed` or
      restart line appeared.
- [ ] The single-test run prints `hosted post-mortem:` naming the killed test.
- [ ] For the relaunch run, `## Result` says whether the block printed and why.
- [ ] The "(unverified)" note about a `failed` line is replaced by the observed
      behaviour.
- [ ] `sh scripts/test-hosted-test-watchdog.sh` passes. A changed trigger has a
      self-test case that fails on `main`.

## Result
