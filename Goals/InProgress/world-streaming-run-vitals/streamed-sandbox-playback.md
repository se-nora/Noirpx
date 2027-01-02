---
id: streamed-sandbox-playback
title: Play streamed showcase scenarios in the app sandbox
status: inprogress
priority: 60
complexity: 6
epic: testing
depends: [streamed-showcase-capture]
blocked-by: []
areas: [host, simulation-worker, app-host, streaming]
group: world-streaming-run-vitals
runner: claude
---

## Why
`SandboxCatalog.appPlayable` lists only Cave Run scenarios, because the
sandbox worker and `GameModel` drive a `CaveRun`. A streamed scenario (first one:
`guide-corridor-descent`) can be rendered to MP4 by `CaptureComparison` but
cannot be watched in the app. Playing it there closes the gap between the
capture path and the app.

## Scope
- `AppleHost/SimulationWorker.swift`: the sandbox playback path steps a
  `StreamedSandboxRunner` for a streamed scenario and publishes its snapshots
  the way the streamed run path does.
- `AppleHost/GameModel.swift` and `SandboxCatalog.appPlayable`: the sandbox
  list includes streamed scenarios once the worker plays them.
- Non-goals: new streamed gameplay, new scenarios, side-by-side comparison.

## Acceptance
- A host test shows that worker playback of each streamed scenario in
  `SandboxCatalog.all` ends in the same digest as the headless
  `StreamedSandboxRunner`.
- The app's sandbox list shows every streamed scenario, and the existing Cave
  Run ids keep their order.
- Existing Cave Run playback tests pass unmodified.

## Result
Written at delivery.
