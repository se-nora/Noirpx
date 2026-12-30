---
id: scenario-capture-stub-death-evidence
title: A capture watchdog stub that dies early says how, when and what else ran
status: todo
priority: 6
complexity: 4
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra, capture-tools]
runner: claude
group: scenario-capture-watchdog-outside-sigkill
---

## Why

When the ffmpeg stub of
`ScenarioCaptureTests/testWatchdogFailsARenderWhoseFFmpegNeitherReadsNorExits`
is killed from outside, the delivery log says only "Expected failure ... none
recorded", or "the stub ended before the watchdog could kill it" when the end
comes under 5 s. Neither says whether the stub was signalled or exited, when, or
what else was running, so the sender stays unknown after every occurrence. The
hypothesis for the one diagnosed failure is an outside SIGKILL.

## Scope

- `Tests/SandboxScenariosTests/ScenarioCaptureTests.swift`: when the stub ends
  and the watchdog has not fired, the failure text reports signal or exit and
  its number, the time of death, the stub's pid, parent, process group and start
  time, a process snapshot (pid, ppid, pgid, start, command) and the JetsamEvent
  reports written since the test started. The condition is "the watchdog has not
  fired", not elapsed time: a kill after 5 s that beats a late watchdog tick is
  reported too.
- `Sources/CaptureComparison/ScenarioRender.swift`: `FFmpegFailure` carries the
  termination reason, so signal 9 and exit code 9 differ. No behavior change.
- The stub's sleeper runs under a path in the test's own directory (a symlink,
  as the build gate self-test's fake sleeper does), so it is attributable and
  does not look like a leftover.
- `assertProcessGone` signals a surviving pid only if it is still the stub.
- Check whether a unified log query (`/usr/bin/log show`) over the moment of
  death works from the test without root, and in what time. Include it in the
  report if it does; otherwise record why not in `## Result`.
- Non-goals: finding or preventing the sender; any retry, skip or longer limit;
  other test files and scripts.

## Acceptance

- [ ] A test SIGKILLs the live stub from outside before the stall limit. The
      failure text built by the path the real watchdog test uses shows signal 9
      (not an exit status), time of death, the stub's pid, parent and group, a
      process snapshot and the jetsam listing. It fails without the change.
- [ ] A kill more than 5 s after the test started, with the watchdog not yet
      fired, produces the same report.
- [ ] An item that is empty or cannot be read says so ("none", or
      "unreadable: <reason>") and is not left out. The jetsam listing is tested
      against a directory the test supplies.
- [ ] A stub that exits by itself is reported as an exit with its status, not as
      a signal.
- [ ] The running sleeper's command line contains the test's own directory.
- [ ] Given the pid of a live bystander (a child of the test),
      `assertProcessGone` leaves it alive; a real surviving stub is still killed
      and fails the test.
- [ ] An outside kill still fails the watchdog test. Its 5 s stall limit and
      strict expected-failure matcher are unchanged.
- [ ] `## Result` says the original sender is unknown and that this change makes
      a recurrence diagnosable without preventing it. The snapshot is taken
      after the death and can miss a short-lived sender.

## Result
