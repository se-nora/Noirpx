---
id: test-suite-hosted-shards
title: Run hosted tests in several processes or move them to package tests
status: planning
priority: 6
track: tooling
depends: [test-suite-profile-and-prune, starting-run-cache-hosted, boss-arena-daily-seeds]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 8
---

## Why

The hosted tests are the longest part of the lane group of `checks.sh --full`: 1051 s in the after run of
`test-suite-profile-and-prune` (loaded, indicative only), one test at a time in one host process
(`docs/test-suite-audit.md`).

## Scope

- Measure the hosted step again after `starting-run-cache-hosted`, which was estimated to halve it in one prototype run.
- If it is still the longest part: several host processes, or hosted tests that need no app host moved to package
  targets.
- Known limits: the watchdog stops every process under one host path, each host needs about 2 GB, and a move touches
  `Package.swift` and the Xcode project.

The saving is unmeasured.

## Acceptance

- The same tests run and pass, counts reconciled, and the watchdog self-test covers each host process.
- The saving is measured with load recorded; with no saving the change is reverted.

## Result

Written at delivery.
