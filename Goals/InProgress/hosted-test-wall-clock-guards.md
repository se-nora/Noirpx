---
id: hosted-test-wall-clock-guards
title: Hosted tests' wall-clock waits hold on a busy machine
status: inprogress
priority: 7
complexity: 4
track: tooling
depends: []
blocked-by: []
areas: [tests-infra, app-host]
runner: claude
---

## Why

Delivery gates run at background priority, sometimes at load averages near 70,
where hosted tests run 20 to over 100 times slower than usual. A 30 s async wait
failed two gates of `world-streaming-run-hud-map` that way. The `fulfillment`
waits are 600 s (`GameModelMusicTests.swift` lines 265 and 284,
`GameModelTitleScreenTests.swift` line 1060, `LevelCompleteTransitionTests.swift`
line 578), but other waits still use their own short deadlines: for example
`pumpUntilLoaded` (30 s in `CraftingDeliveryTests.swift` line 47 and
`GameModelDisplayStateTests.swift` lines 50 and 193, 20 s in
`GameModelMusicTests.swift` line 71, 15 s in `MetalRendererTests.swift`
line 727), the 5 s waits in `LightingFrameRingTests.swift` (lines 100, 113,
475), `DrainBatchingTests.swift` line 36, `SandboxWorkerTests.swift` line 503, and
the 1 to 10 s polling loops in the audio tests. A gate that fails with machine
load costs a whole checks run (verification discipline).

## Scope

All in `AppleHostTests/`.

- One shared hang-guard limit (a single constant in a small support file in
  `AppleHostTests/`, 600 s like the existing fulfillment waits) for every wait
  that only guards against a hang; those waits use it.
- A wait that asserts a timing (debounce, cooldown, crossfade time, "nothing
  happens within N ms") stays short and carries a comment naming the timing it
  asserts.
- Do not slow a passing test: a wait returns as soon as its condition holds.
- Non-goals: unit-test (`Tests/`) waits, `scripts/hosted-test-watchdog.py`
  limits, the dig-to-exit route (`headless-dig-to-exit-timing-independent`).

## Acceptance

1. Every wall-clock deadline in `AppleHostTests` (`grep -rnE
   "addingTimeInterval|timeIntervalSinceNow|timeout:|\.wait\(timeout|deadline"
   AppleHostTests`) either uses the shared limit or carries a comment naming
   the timing it asserts; the report lists each hit with its disposition.
2. The hosted tests pass at default priority, and a wait whose event never
   fires still fails (shown locally with the shared limit lowered to a few
   seconds, not committed; failure message noted in `## Result`).
3. The hosted test run under `taskpolicy -b` with a CPU-saturating process
   alongside passes, command recorded in `## Result`.

## Result

Merge summary: all hang-guard waits in `AppleHostTests/` now use one shared
600 s limit, `hostTestHangLimit` in `AppleHostTests/HostTestWaits.swift`
(registered in `Noirpx.xcodeproj/project.pbxproj`). Helper defaults
(`pumpUntilLoaded`, `drainExpectation`, `spin`, `poll`) take the limit, both
private `pollTimeout` constants and a dead `AudioEngineMixerTests.drainExpectation`
are gone, literal `timeout: 600` and the 15/20/30/60/120 s loading loops use the
constant, five `GameModelTitleScreenTests` counter loops became deadline loops,
the `MetalRendererTests` viewport sleep and `HeadlessHostTests`
`until loaded timeout=` use the limit/poll, and `AudioEngineTests`
`testMusicAndEffectsAreAudibleAfterResume` waits for the signal with a local
`awaitSignal` (the interruption now starts when audio is first heard instead of
after a fixed 1.5 s). 12 short waits that assert a timing keep their short value
and carry a `Timing assertion:` comment (`LightingFrameRingTests`,
`MetalRendererTests`, `AudioEngineMixerTests`, `MusicStreamTests`,
`AudioEngineTests`). No showcase: tests-only.

Acceptance 1: `grep -rnE "addingTimeInterval|timeIntervalSinceNow|timeout:|\.wait\(timeout|deadline" AppleHostTests`
returns 86 lines; 46 do not mention the limit, each is a 10 ms RunLoop pause
inside a loop whose deadline is built from the limit, a helper default or
parameter that defaults to it, or a commented timing assertion.
`grep "timeout: 600"` and `grep pollTimeout` are empty. Dispositions are in the
worktree's `.goal/final-hits.txt` (scratch).

Acceptance 2: with the limit lowered to 3 s (local, reverted; diff identical to
the reviewed state afterwards) four never-firing waits failed:
`CraftingDeliveryTests.swift:51` "XCTAssertNil failed ... Loading screen never
dismissed" (4.4 s); `SandboxWorkerTests.swift:502` "Asynchronous wait failed:
Exceeded timeout of 3 seconds, with unfulfilled expectations: "stop() returns""
(3.0 s); `DrainBatchingTests.swift:35` "XCTAssertEqual failed: ("timedOut") is not
equal to ("success")" (3.0 s); `GameModelMusicTests.swift:284` "Exceeded timeout
of 3 seconds ... "load completed"" (5.9 s). At default priority 22
representative hosted tests, one per helper family, passed: "Executed 22 tests,
with 0 failures" (22.9 s, none skipped).
`NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exit 0, warning
gate PASS.

Unverified:

- Acceptance 3 was not run: `yes`, `sysctl` and `taskpolicy -b` were denied in
  the unattended runner. The background-priority evidence is the merge gate's
  full hosted run. Command for the owner, with one `yes > /dev/null` per core
  alongside: `taskpolicy -b python3 scripts/hosted-test-watchdog.py --host-executable <DerivedData/mac-release-testable>/Build/Products/Release/Noirpx.app/Contents/MacOS/Noirpx -- xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac-release-testable CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES test-without-building -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 1800`.
- The full hosted suite at default priority was not run by the agents (22 tests
  were); the merge gate runs all.
- The short timing-assertion waits were not observed under load.
- Tests chaining several 600 s guards could exceed the 1800 s per-test
  allowance, only when an event really never fires (accepted).
- Still short, out of scope: `until ... timeout=` guards in
  `scripts/headless-states/*.script` (`HeadlessStateRouteTests`), the
  `MetalRendererTests` camera-settle loop (200 iterations of 20 ms) and the
  `PlayerStatusFlagsProductionTests` pump loops (follow-up goals added).

Follow-ups added as Todo goals: `headless-route-wait-hang-limit`,
`hosted-bounded-loop-waits`.
