---
id: hosted-test-watchdog-unwatched-under-load
title: Fix the watchdog self-test case "unwatched" failing under load
status: planning
priority: 35
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
complexity: 4
---

## Why

`scripts/checks.sh --quick` failed once, at load 30-54, only in case
`unwatched` of `scripts/test-hosted-test-watchdog.sh`: it expected
`peak_footprint_bytes=none` and got 999664. The case passed standalone and in
later runs. It can fail an unrelated delivery on a busy host.

## Scope

The case `unwatched` and the footprint reporting it exercises. Out of scope:
other watchdog cases and limits.

## Acceptance

- The cause is reproduced deterministically, then fixed in the code or in the
  expectation.
- `scripts/test-hosted-test-watchdog.sh` passes.
