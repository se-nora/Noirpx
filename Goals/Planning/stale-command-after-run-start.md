---
id: stale-command-after-run-start
title: Drop commands aimed at the run that was replaced
status: planning
priority: 45
complexity: 5
epic: engine
depends: []
blocked-by: []
areas: [simulation-worker, app-host]
runner: claude
---

## Why

PLAN.md pillar 5 (responsive input). A world command sent while a new run is still being built is
aimed at the old run's tick count. Installing the new run returns the count to zero and keeps the
command queued (`AppleHost/SimulationWorker.swift`, `AppleHost/InputSlot.swift`), so it acts much
later in the new run, when its tick count reaches the old target.

## Scope

- Decide what happens to such a command: dropped at the install, or applied at the new run's
  first tick. Run-start commands keep their order either way.
- Cover every install: new run, restart, next level, sanctuary exit, load, Streamed Run.
- Replays of recorded runs keep their digests.

## Acceptance

- [ ] A test sends a command while a run is being built and shows it does not act later in the new
      run, for Cave Run and the streamed run.
- [ ] A command sent after the new run is installed applies as today.

## Result

Written at delivery.
