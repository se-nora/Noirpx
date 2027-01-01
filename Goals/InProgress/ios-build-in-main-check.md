---
id: ios-build-in-main-check
title: Build the iOS app in the full check of main, not in every merge
status: inprogress
priority: 5
epic: tooling
depends: [merge-gate-without-tsan-replay]
blocked-by: []
areas: [tests-infra]
runner: claude
complexity: 3
---

## Why

Every merge check, and every `--rerun` after `main` moved, builds the iOS Simulator app: a median of 91 s over 29 builds,
up to 520 s on a loaded machine. Few changes can break only that build. The project owner decided on 2026-12-30 that
it leaves the frequent checks and runs in the periodic full check of `main`, so code that does not compile for iOS can
be on `main` until that check.

## Scope

- `checks.sh`: `--merge` names the iOS Simulator build as skipped, `--rerun` and `--quick` with
  `NOIRPX_WARNING_GATE=1` do not run it. `--full` and `--ios` stay as they are; `main-check.py` of the loop keeps using
  `--full`.
- The checks build gate self-test follows.
- `AGENTS.md`, `README.md` and `PLAN.md` say which check builds for iOS. Open goals ask for the build only when the iOS
  app is their subject, and then name `checks.sh --ios`.

The change is ready on `agent/ios-build-in-main-check`, on top of `agent/merge-gate-without-tsan-replay`.

## Acceptance

- The checks build gate self-test shows that `--merge` runs the steps of `--full` in the same order, with exactly the iOS
  build and the two ThreadSanitizer steps skipped, that `--full` runs all of them, and that neither `--rerun` nor
  `--quick` with the warning gate calls `xcodebuild` for iOS.
- The `--ios` case of `checks.sh` is unchanged, and the self-test's `--ios` cases pass.
- No doc or open goal says that a merge check builds the iOS app.

## Out of scope

- The iOS build itself, `iOSDeviceTests`, and how often `main` gets its full check.
