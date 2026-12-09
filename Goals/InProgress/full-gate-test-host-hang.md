---
id: full-gate-test-host-hang
title: Full checks fail fast when the Release test host never connects
status: inprogress
priority: 5
track: infra
depends: []
blocked-by: []
areas: [tooling]
runner: claude
complexity: 6
---

## Why

The hosted tests (`AppleHostTests`, test host `Noirpx.app`) run through
`xcodebuild test` in `scripts/checks.sh --full`. In some sessions the step
ends after about 340 to 350 s with "The test runner hung before establishing
connection" and no test executed. It happened in three deliveries
(`run-load-transition` twice, `save-slots-ui-title`, `ambient-single-source`)
and not on other days with the same code. In one of those sessions screen
capture failed at the same time, which suggests a session without an unlocked
GUI login (unattended or locked screen), but the cause is not established.

A gate that sometimes spends six minutes and then fails without running a
test cannot be told apart from a real failure, and it blocks delivery. Once
`merge-checks-run-all` makes every merge run the full checks, each occurrence
stops a merge.

## Scope

- Establish the cause. Evidence to collect: the `.xcresult` bundle and
  `xcodebuild` log of a hung run, the system log around the launch of the test
  host, and the session state (console user, screen lock, display asleep,
  launched from a GUI session or not). Reproduce by running the hosted step in
  the suspected conditions.
- Remove the cause where the project controls it (how the step is launched,
  scheme or test-host settings in `Noirpx.xcodeproj`, a preflight check in
  `scripts/checks.sh`).
- Independent of the cause, every hosted `xcodebuild test` step in
  `scripts/checks.sh` runs under a watchdog: when no test has started within a
  bounded time, the step is ended and fails with one message that names the
  condition ("test host never connected"), the elapsed time and the known
  causes. The bound is derived from measured healthy start times and stated
  next to the constant.
- A preflight reports a session that cannot host the tests (when the cause
  turns out to be session state) before the build, as an explicit failure, not
  a skip.
- A script self-test in the style of `scripts/test-run-unit-tests.sh` drives
  the watchdog with a fake `xcodebuild`: one that never starts a test (step
  fails within the bound, non-zero, with the message), one that starts tests
  late but within the bound, and one that passes. The self-test runs as part
  of `scripts/checks.sh`.
- README build and test section states the cause, the preflight and the
  message.
- Files: `scripts/checks.sh`, a new watchdog helper and its self-test under
  `scripts/`, `Noirpx.xcodeproj` only if the cause is there, README.md.

Non-goals: which tests the full checks run (`merge-checks-run-all`); retries
that hide the hang; any change to the hosted tests or the renderer.

If the cause is a session state the project cannot change (for example the
hosted tests need an unlocked GUI session), the watchdog, preflight and docs
still land, and the delivery report states that as a constraint on where
merges can run.

Showcase: exempt (tooling only).

## Acceptance

- `sh scripts/checks.sh --full` in a healthy session passes with unchanged
  test counts for the hosted step.
- The self-test passes and shows: with a fake `xcodebuild` that never starts a
  test, the hosted step exits non-zero within the bound plus a small margin
  and prints the "test host never connected" message; no `xcodebuild` or test
  host process is left running afterwards.
- `## Result` states the cause with the evidence, or the conditions tried
  without reproducing it and the evidence the watchdog message now captures
  for the next occurrence.
- A hung hosted step costs at most the stated bound, not 340 s.
- README names the failure message and what to do about it.

## Result

The hosted step in `scripts/checks.sh --full` now runs as two steps. First
`build-for-testing`, then `test-without-building` under the new
`scripts/hosted-test-watchdog.py`, so the build never counts against the
bound.

What the watchdog does:
- If no `Test Suite/Case ... started` line appears within
  `FIRST_TEST_BOUND_SECONDS = 120`, it gathers evidence, sends xcodebuild
  SIGINT, waits a 15 s grace, then kills xcodebuild's process tree and this
  worktree's test host. The host is matched by its exact executable path.
- It then prints `error: test host never connected: ...` followed by these
  lines: `last output`, `host:`, `session:`, `result bundle`, `survivors`,
  likely cause and what to do. It exits 124.
- Before, this hang ran about 350 s and exited 65. Now it costs about 146 s
  when `ps` answers promptly. README lists the per-step limits for when it
  does not.

The bound comes from three measured healthy runs: 22.207 s for the first
launch after a cold build, 9.692 s warm, and 13.716 s with the unit tests
running alongside. The rule is max(120, 5 x slowest). The `Test Suite`
timestamps agree with the measured start within 0.016 s.

`scripts/test-hosted-test-watchdog.sh` has 11 cases, among them never-starts,
late start, pass-through, closed stdout, failing or slow `ps`, signal, and
wiring with a negative control. It runs in `--quick` and `--full`.

Checks:
- Self-test: 11 ok.
- `checks.sh --full` before the rebase: exit 0, MetalRendererTests "Executed
  7 tests, with 0 failures", the same count as main. Main then grew the hosted
  step to five suites (MetalRendererTests, HeadlessStateRouteTests,
  GameModelDisplayStateTests, CraftingDeliveryTests, SaveFolderIsolationTests). The rebased step runs
  the same `-only-testing` list under the watchdog. Its count comes from the
  delivery `--full` run in merge-goal.sh.
- `checks.sh --quick` before the rebase: rc 0, with 2055 unit tests passing
  and 36 skipped. After the rebase it exited 124. The unit-test step hit
  run-unit-tests.py's 3600 s limit while still compiling the release build
  ([105/116]) at a load average of about 27, so no test ran. The branch
  changes no Swift source. The delivery `--full` run gives the unit-test
  result on the rebased tree.
- Self-test after the rebase: 11 ok, and no process was left running.
- `edit-convention`: PASS.
- Red on main: this self-test run against main's `checks.sh` fails with
  `FAIL wiring: scripts/checks.sh runs a hosted test outside the watchdog`.

Cause: likely, not proven.
- Seven deliveries on 2026-12-07 hung with "The test runner hung before
  establishing connection" after about 351 s. One hung `.xcresult` survives;
  `xcresulttool` reports it Failed after 371 s. 0.229.0 also hung on its
  retry with fresh DerivedData and parallel testing off.
- Every hang came before commit 3f507881 (0.230.0, 16:39 that day). That
  commit moved Mac saves out of `~/Documents`. Until then the app listed
  `~/Documents/noirpx/saves` at every test-host launch, which is consistent
  with a privacy (TCC) prompt blocking the host.
- No hang has been recorded since then. `--full` passed in 0.232.0, 0.241.0,
  0.245.0, and in this goal's run before the rebase.
- The hang was not reproduced, and no reproduction was tried: it would mean
  bringing back `~/Documents` access and putting a privacy prompt in front of
  the owner.
- The `tccd` system-log query was refused by the agent permission policy.
- Session state (locked screen, no GUI login) is neither evidenced nor ruled
  out. So no preflight was added, under the rule that a preflight needs an
  evidenced condition.
- If the hang happens again, the watchdog's `host:` line shows whether the
  host never launched or launched and blocked. The `session:` line gives the
  console user and the watchdog user, and the message names the result bundle
  path and the last xcodebuild output line.

QA skipped: tooling-only goal with no QA area and no path under AppleHost/,
Noirpx.xcodeproj/ or Sources/GamePresentation/. The reviewer's APPROVE and the
tester's results carry command evidence for every criterion but one: the
hosted test count after the rebase. The delivery `--full` run supplies that
count. The five suites hold 26 `func test` methods, so 26 is the expected
count. Showcase exempt (tooling).

Unverified:
- The hosted step's test count on the rebased tree, until the delivery
  `--full` run.
- Session state (locked screen, no GUI login) was neither reproduced nor
  ruled out. Until it is, merges may need an unlocked GUI session.
- A real never-connect with a real test host. The timeout path is proven only
  with fake xcodebuild, fake host and fake `ps`.
- The TCC cause, as above.
- That `NOIRPX_SAVE_DIR` reaches the host (goal `save-store-test-folder`).

Known residuals, not fixed:
- If the process-tree `ps` fails, a child of xcodebuild in another process
  group is neither killed nor reported. Only the host gets a "not checked"
  line.
- The kill path does not reuse the host pids the evidence probe found.
- If the self-test's own `expect_rc` fails in the never-ps-fails case, a fake
  `sleep 3600` can be left behind.
- Once, under load, `ScenarioCaptureTests/testRenderWithFFmpegThatExitsBeforeReadingFailsCleanly`
  crashed with "render still blocked" while unit tests ran alongside the
  hosted measurement. It passed in both gate runs.
