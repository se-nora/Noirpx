---
id: streamed-mac-quit-save
title: Keep a streamed run when the Mac app is quit or its window closed
status: todo
priority: 30
complexity: 4
track: noita
depends: [streamed-resume-record]
blocked-by: []
areas: [app-host, simulation-worker]
group: streamed-run-suspend-save
runner: claude
---

## Why

On macOS, Cmd-Q or closing the window drops a streamed run: there is no
terminate or close hook, and `GameModel` belongs to the view, whose teardown
only stops the worker. Serves PLAN.md pillar 4 (Descent and run structure).

## Scope

- `AppleHost/`: on quit (for example `applicationShouldTerminate` answering
  `.terminateLater`, with a time bound) and on window close, write the resume
  record of `streamed-resume-record` through the same model and worker path,
  then let the app go.
- Headless runs and the XCTest host must not write to the real saves directory.
- Docs: `docs/interfaces/host-and-input.md`, `PLAN.md` "Platform and
  lifecycle".
- Non-goals: saving on minimise or app switch, iOS behaviour, timed autosave,
  Cave Run saving, force-quit and crash coverage.

## Acceptance

- Host test: the quit path and the window-close path each write the record from
  live play and from pause, and a rebuilt model resumes with equal
  `world.store`, character, tick, vitals and following `snapshot.digest`.
- Title, sandbox, dead run and Cave Run write nothing.
- A test with a failing and with a never-finishing write: the app still quits
  within a stated bound, and the previous record stays loadable.
- Minimising the window or switching apps saves nothing; it pauses live play
  (`pause-on-focus-loss`).
- Manual check on a muted instance with isolated saves: dig, close the window,
  relaunch, Resume Run; repeat with Cmd-Q. What could not be driven is recorded
  as unverified.
- Showcase scenario: exempt (persistence).

## Result

Not started.
