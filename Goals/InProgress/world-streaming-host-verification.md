---
id: world-streaming-host-verification
title: Verify the streamed run in the running app
status: inprogress
priority: 12
complexity: 3
track: noita
depends: [world-streaming-host-integration]
blocked-by: []
areas: [host, simulation-worker, streaming]
runner: claude
---

## Why
PLAN.md (current state, "Streamed world") says the app-side behaviour of the
streamed run is not verified by execution. The title screen's Streamed Run
button and the spawn pad are checked in a Release app
(`world-streaming-title-entry`), and the host test bundle runs, but three things
have no recorded evidence: the deep starts (`corridor:<depth>`,
`gallery:<band>`) on screen, the renderer's unloaded fill for a visible
non-resident chunk, and the tick, publish and frame cost of the streamed path in
the app. The merge gate runs only `MetalRendererTests` from the host bundle
(`scripts/checks.sh`, full tier), so `StreamedRunHostTests` and the streamed
`ChunkAtlasTests` cases have no recurring run either. Every later streamed-run
goal builds on this path. Serves PLAN.md pillar "Scale and performance".

## Scope
Run the existing tests and do the visual check; add no feature. Fix only
defects those runs expose, each in the smallest change, with a test.

- Systems: `AppleHostTests/StreamedRunHostTests.swift`,
  `AppleHostTests/ChunkAtlasTests.swift`, `AppleHostTests/SettingsStoreTests.swift`,
  the streamed path of `AppleHost/SimulationWorker.swift`, `AppleHost/GameModel.swift`,
  `AppleHost/MetalRenderer.swift` and `AppleHost/ChunkAtlas.swift`.
- Docs: remove the "not yet verified by execution" wording from PLAN.md and
  `docs/interfaces/world-streaming.md` ("Streamed run in the app") for every
  item this goal verifies, and state what stays unverified.
- Non-goals: residency policy changes
  (`world-streaming-host-priority-residency`), adding the host suites to the
  merge gate (`merge-checks-run-all`), the host test runner hang itself
  (`full-gate-test-host-hang`), iPhone runs.

Assumption: the launch argument `-noirpx.settings.debug.streamedRun` is the way
to reach the deep starts; the default launch shows the title screen.

## Acceptance
- `xcodebuild test -only-testing:AppleHostTests/StreamedRunHostTests
  -only-testing:AppleHostTests/ChunkAtlasTests
  -only-testing:AppleHostTests/SettingsStoreTests` executes and passes; the
  "Executed N tests, 0 failures" line is quoted in `## Result`.
- macOS Release screenshots recorded with `goalq.py visual`:
  `corridor:2048` shows the character more than 1,536 cells down the guide
  corridor; `gallery:0`, two captures 3 s apart while walking, shows the camera
  following. Neither shows a dark-magenta unloaded chunk.
- The unloaded fill is shown once on screen for a visible non-resident chunk,
  made with a local change that is not committed; if it cannot be produced, the
  Result names the test that covers the fill and says the on-screen check is
  open.
- Debug-panel tick, publish and `frameWorkUs` values of a streamed run are
  quoted, labelled local Mac only, next to the same values of a Cave Run from
  the same session.
- If the test runner cannot connect or the Release window cannot be captured,
  the pass ends blocked with the exact error text, not with a retry loop.
- Every app instance the pass started is stopped and confirmed gone.
- Showcase scenario: exempt (verification pass, no behaviour change).
