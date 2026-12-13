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

The capture tests' watchdog now fires only when nothing progresses (no watched
thread runnable, no process appearing or exiting, no CPU time used) for 60 s of
credited quiet, instead of after 30 s of wall clock. Only
`ScenarioCaptureTests.swift` changed; `FFmpegStream` is unchanged.

**Cause: inferred, not reproduced.** CPU starvation, not a blocked pipe. The
early-exit test took 0.26 s idle and 2.16 s under load from `execute` to
return; the stub ran its first line 0.20 s / 2.08 s after the start, so under
load nearly all of it was process spawn. A separate temporary test with no stub
saw the first frame reach the sink in 0.002 s idle and 0.001 s under load. None
of this accounts for a 40 s stall: the crash load (the whole suite beside a
hosted run) was not recreated and no stack of a stalled thread was taken. For
the early-exit and drain stubs the write path should not block, argued from the
code and Foundation behaviour: the parent closes its read end after spawn,
nothing else forks while the pipe exists, the early-exit stub starts no child,
and the drain stub's `wc` exits at end of input. A live ffmpeg that never reads
does block it. Not excluded: a missed wakeup in `Process.waitUntilExit`
(`ScenarioRender.swift` `finish`/`abort`) and a slow first exec of the freshly
written stub script.

**Evidence.** The new stub mode that neither reads nor exits fails through the
watchdog's `XCTFail` (limit 5 s of credited quiet for that test only; elapsed
time is longer) with the stub killed and nothing left over. A controlled-clock
test covers the fire decision. Longest quiet spell outside that test: 0.0 s
idle, 1.75 s under load (limit 60 s). `checks.sh --quick` on the committed code:
2777 passed, 42 skipped, no new warnings. A run filtered to
`ScenarioCaptureTests` while a hosted `xcodebuild test-without-building` ran:
24 passed, the 23 committed tests plus one temporary measurement test since
removed (cases 18:41:08 to 18:41:32 UTC, inside the hosted window 18:39:27 to
18:49:50; load average 111 at the start, 21 at the end).

**Unverified.** QA rejected the evidence for the second acceptance criterion;
the product owner accepted the goal with these gaps recorded. For the owner:
`hosted-test-wall-clock-guards` and `watchdog-cpu-bound-change` also ask for
`taskpolicy -b` evidence, which a loop pass may be unable to produce.

- `taskpolicy -b`: the command was denied by the pass's permission rules and
  was never run.
- The acceptance's concurrent run is not met as written: the whole
  `run-unit-tests.py -c release` suite was not run beside the hosted tests, and
  the committed test file has not run beside them at all. The hosted run had
  been run three times, the per-pass cap, so it was not repeated.
- The hosted runs used as load each failed one `AppleHostTests` test with a
  timeout or crash (`HostPhasedScheduleTests.testSanctuaryEnterExitUsesPhasedSchedule`
  once, `LevelCompleteTransitionTests.testBuySpellAndWandShowInEditAndCarryToLevelTwo`
  twice). That target does not include the changed file; not diagnosed.
- A new test failing on `main` cannot be shown: the fix and its tests are one
  file, and the defect has no deterministic trigger.

**Residual.** A polling wait inside a watched process (the CLI child waiting on a
hung stub) counts as progress; only the runner's 3600 s wall limit catches it,
and that ends the whole run. `concurrentPerform` workers are not watched.

No showcase scenario: tests only.
