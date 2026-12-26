---
id: hosted-test-watchdog-relaunched-post-mortem-under-load
title: Fix the watchdog self-test case "post-mortem-relaunched" failing under load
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

The delivery checks of input-controls failed once (2026-12-26, load average 25
to 30) only in case `post-mortem-relaunched` of
`scripts/test-hosted-test-watchdog.sh`. The same case had passed twice earlier
in that delivery on the same scripts. The watchdog reported exit code 137 and
the memory summary but printed no `hosted post-mortem:` block, so
`write_post_mortem` took one of its early returns; which one is not known. It
can fail an unrelated delivery on a busy host.

## Scope

The case `post-mortem-relaunched` and the post-mortem conditions it exercises.
Out of scope: other watchdog cases and limits.

## Acceptance

- The cause is reproduced deterministically, then fixed in the code or in the
  expectation.
- `scripts/test-hosted-test-watchdog.sh` passes.
