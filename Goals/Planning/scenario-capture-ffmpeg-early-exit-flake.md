---
id: scenario-capture-ffmpeg-early-exit-flake
title: Make the ffmpeg early-exit capture test independent of CPU load
status: planning
priority: 40
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`ScenarioCaptureTests/testRenderWithFFmpegThatExitsBeforeReadingFailsCleanly`
crashed once on 2026-12-08 with its own "render still blocked" fatalError
(ScenarioCaptureTests.swift:350). That run had `python3 scripts/run-unit-tests.py -c release`
running alongside a hosted `xcodebuild test-without-building` in the same
worktree (the full-gate-test-host-hang bound measurement). The test passed in
both gate runs of that pass. A load-sensitive timeout in a unit test can fail
a merge gate on a busy machine without a real defect.

## Scope

- Find whether the crash is a fixed wall-clock wait in the test or a real
  blocking path in the render/ffmpeg pipe handling under load.
- Make the test independent of CPU load (event-driven wait or a bound derived
  from measurement), or fix the render path if it can really block.
- Non-goals: changing what the capture pipeline renders.

## Acceptance

- The cause is stated with evidence.
- The test passes under the load that crashed it (unit tests plus a hosted
  test run at the same time), in a run recorded in `## Result`.

## Result

Written at delivery.
