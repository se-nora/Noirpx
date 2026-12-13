---
id: scenario-capture-ffmpeg-early-exit-flake
title: Make the ffmpeg early-exit capture test independent of CPU load
status: inprogress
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
(`Tests/SandboxScenariosTests/ScenarioCaptureTests.swift` line 587) crashed once
on 2026-12-08 with the `withWatchdog` stopper's `fatalError("... render still
blocked")` (line 497; the goal's earlier citation of line 350 has moved). That
run had `python3 scripts/run-unit-tests.py -c release` running alongside a
hosted `xcodebuild test-without-building` in the same worktree. The test passed
in both gate runs of that pass. The watchdog is a wall-clock guard: it kills
the stub after 30 s and stops the test process after 40 s, so a render that is
merely slow under load, not blocked, takes the whole test process down and
fails a merge gate without a defect.

## Scope

- Decide from the code and one measurement whether the 40 s was a render that
  blocked on the dead pipe (write to the exited stub: `FFmpegStream` ignores
  SIGPIPE and should fail fast on EPIPE) or a render of the shortest scenario
  that is simply slow under load: time the render of `shortestScenario` with the
  stub under the load that crashed it, and look at where the thread was.
- If the render can really block, fix the pipe handling in
  `Sources/SandboxScenarios` (the `FFmpegStream` write and `finish()` path) and
  add a test that shows the fix without relying on timing.
- Otherwise make the watchdog independent of CPU load: replace the fixed 30 s and
  10 s with a guard that fires only when the render makes no progress (stub
  alive and no frame consumed or thread CPU time not advancing for a stated
  period), or a limit measured in thread CPU time; apply it in `withWatchdog`,
  which every stub test in the file uses.
- Non-goals: what the capture pipeline renders; other test files.

## Acceptance

- The cause is stated with evidence (the measured render time under load, or the
  blocked call) in `## Result`.
- The test, and every other test using `withWatchdog`, passes while
  `python3 scripts/run-unit-tests.py -c release` and a hosted
  `xcodebuild test-without-building` run in the same worktree at the same time
  (run recorded in `## Result`), and under `taskpolicy -b`.
- A stub that really blocks (a new `FFmpegStub` mode that neither reads nor
  exits, beside `exitBeforeReading` and `drainThenExit`) still fails through the
  watchdog's `XCTFail` message instead of hanging, with the guard's limit
  lowered for that one test.

## Result

Written at delivery.
