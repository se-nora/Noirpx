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

Written at delivery.
