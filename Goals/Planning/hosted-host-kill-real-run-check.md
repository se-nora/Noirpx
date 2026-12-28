---
id: hosted-host-kill-real-run-check
runner: claude
title: The kill post-mortem is checked against a real hosted run
status: planning
priority: 60
complexity: 3
track: tooling
depends: [hosted-host-kill-post-mortem]
blocked-by: []
areas: [tests-infra]
---

## Why

The `hosted post-mortem:` block of `scripts/hosted-test-watchdog.py` was only
exercised with a fake host. If xcodebuild prints a `failed` line for a test
whose host was killed, the block is hidden in the case it was written for, and
a missing block would wrongly read as "no kill".

## Scope

- Kill the host with `kill -9` during a real hosted `xcodebuild` run under the
  watchdog with `--memory-report`. Record whether a `failed` line appears and
  whether the block prints.
- If the block is hidden, change the trigger and add the real output shape to
  the self-test.

## Acceptance

1. `## Result` quotes the xcodebuild lines around the kill and the watchdog's
   stderr.
2. The block prints for that run, and `sh scripts/test-hosted-test-watchdog.sh`
   passes.
