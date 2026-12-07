---
id: release-launch-no-window
title: Make the launched Release app open a window for visual checks again
status: planning
priority: 9
track: infra
depends: [full-gate-test-host-hang]
blocked-by: []
areas: [tooling]
runner: claude
---

## Why

During `ambient-single-source` (2026-12-07) the macOS Release app, launched
from the goal worktree for the visual check, stayed alive but opened no window
in two attempts (`screenctl`: "has no window yet"). Without a window, every
visible goal is delivered with its screenshot unverified.
`full-gate-test-host-hang` records a hosted test runner that hangs on the same
day; a shared cause is suspected, not confirmed.

## Scope

- After `full-gate-test-host-hang`, launch a clean `main` Release build and see
  whether it opens a window; if not, find where it waits.
- Restore the Release launch and screenshot, or document what the machine or
  session needs.

## Acceptance

- A draft for the refinement pass: the Release app launched from a worktree
  shows a window `screenctl` can capture, or the cause and the needed owner
  action are written in README's build/test section. Close without code if the
  earlier goal already fixed it.

## Result

Written at delivery.
