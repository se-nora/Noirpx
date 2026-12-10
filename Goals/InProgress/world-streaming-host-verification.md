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

## Result

Status: BLOCKED. The hosted AppleHost test run did not start. Exit 124, from
`.goal/logs/step1-test-run1.log`: "error: test host never connected: no test
started within 120s (elapsed 121s); stopped xcodebuild and its test host /
last output: (none) / host: no host process launched / session: console user
nora, watchdog user nora / likely cause (not proven): a modal macOS privacy
(TCC) prompt blocking the test host at launch". It was not rerun unchanged.
`build-for-testing` succeeded. Open criterion: the three host suites. The
other steps ran.

The merge gate does not run only MetalRendererTests: `scripts/checks.sh:256-266`
runs every AppleHostTests suite (`-only-testing:AppleHostTests`) in Release
under `--full`.

Captures come from the headless Release app (`scripts/noirpx-headless`,
2686 × 1534 px, about 5.28 px per cell). They were not made with
`goalq.py visual`, which this pass was told not to run.
- `corridor:2048`, seed 10906301345944032089: state shows playing/streamed at
  (8424, −2267), tick 112; −2267 is below −1536. The capture shows a vertical
  shaft through dark rock, the character centred, and panel Pos (8424, −2267),
  Chunks 18. No magenta.
- `gallery:0` walking right (seed 13145155181542693392): the character stayed
  at (9252, −4649) from tick 171 to 420, so walking was blocked at x=9252. The
  two captures differ only in the panel tick.
- `gallery:0` walking left (seed 12951036671410821072): state A was
  (9165, −4030) at tick 163 and state B (9086, −4004) at tick 437, so
  Δx = −79. Capture A (tick 172, panel Pos (9158, −4027)) and capture B
  (tick 421, panel Pos (9086, −4004)) both put the character at about
  px (1338, 758), against a view centre of (1343, 767). That is inside the
  central 20% in both captures, and the character moved 0 cells on screen.
  Measured by eye on the downscaled image ×1.05. A cluster of orange specks
  near px (1100, 130) in A sits near px (1480, 250) in B, a shift of about
  +378 px horizontally. The panel Δx of −72 cells predicts +380 px, and the
  vertical shift matches the +23-cell rise. Camera following is shown.
  Neither capture has magenta.
- No instrumentation lines in the clean-build logs: `grep -c -E
  'WORKER_TIMING|MODEL_TELEMETRY|UNLOADED_'` printed 0 for the corridor,
  gallery and gallery-left `host.log` files.

The unloaded fill was checked with a temporary renderer counter in an
uncommitted, instrumented Release build:
- corridor: `UNLOADED_SUMMARY frames=60 framesWithUnloaded=0 maxUnloaded=0`.
- gallery walk: `UNLOADED_SUMMARY frames=420 framesWithUnloaded=0
  maxUnloaded=0`.
- 13 s streamed timing walk: frames=1080, framesWithUnloaded=0.
- The distance-5 hole was not observed.
- Forced fill (renderer path only; uncommitted), with one chunk removed from
  the resident set: `UNLOADED_SUMMARY frames=120 framesWithUnloaded=120
  maxUnloaded=1`. The capture shows a dim purple square about 64 × 64 cells
  wide, starting at the chunk boundary x=9216 at the character, with lighting
  across it and normal terrain around it.

Timing, local Mac only, headless, not device, at background priority, from the
instrumented Release build. Values are in µs and come from 600-sample windows
while walking right for 13 s.

| Run | Seed, start, ticks | Load average | Worker tick P50/P95 | Worker publish P50/P95 | Frame work P50/P95 | App publish telemetry |
| --- | --- | --- | --- | --- | --- | --- |
| Streamed (`gallery:0`) | 2234898074736690163, (9214, −4073), 332–1319 | 11.81/29.30/31.05 | 259/300 | 467/494 | 4,890/5,260 | 1/1 (168 of 600 samples) |
| Cave Run | 42, (−495, 234), 221–1174 | 10.46/27.59/30.39 | 6,920/7,966 | 364/548 | 4,105/5,019 | 1/2 (600 of 600) |

Worker publish is the time to build the bundle and write it to the buffer.
For the streamed run, uptime was read just after the goto instead of before
it. The following cannot be measured headless: presentation, vsync and the
display link (frames come from a 60 Hz offscreen timer), GPU present and
compositing, audio, and the device.

Findings, recorded and not fixed:
- `SnapshotBundle.publishTimeUs` is computed as an argument of
  `SnapshotBundle.from` (`AppleHost/SimulationWorker.swift:720` for Cave Run,
  `:811` for Streamed Run), before the bundle is built. The panel's publish
  value therefore reads about 1 µs instead of about 400 µs.
- `AppleHost/GameModel.swift:1580-1581` samples tick and publish time once per
  frame, not once per tick, and drops zero values.

Capture files, under `.goal/runs/` in the goal worktree (gitignored):
`corridor/streamed-corridor.png`, `gallery/gallery-walk-a.png` and `-b.png`
(blocked walk right), `gallery-left/gallery-walk-a.png` and `-b.png`,
`forced-fill/streamed-gallery.png`.

Also open: the `goalq.py visual` record, and independent review and QA of these
results and doc edits. Showcase scenario: exempt (verification pass).

Next pass (the role guard refused the manager's `HANDOFF.md` update, so the
note is here):
- Check the console for a pending privacy prompt. The cause is unproven: load
  was about 30 around the run and the job ran at background priority. Then run
  the three suites once and quote the result line here.
- Rebuild Release and record `goalq.py visual` with captures under
  `build/launch/`. If the `gallery:0` walk right is blocked, walk left.
- Before merging, rewrite the "hosted runner did not connect" wording in
  `PLAN.md` and `docs/interfaces/world-streaming.md`. Deliveries with `--full`
  run every AppleHostTests suite, so check that claim against `main` too.
- Then code review, test, QA, PO acceptance and `merge-goal.sh --checks full`.
  The two telemetry findings have no goal file yet.

The pass changed only `PLAN.md`, `docs/interfaces/world-streaming.md` and this
file. The temporary instrumentation was reverted: `git status --porcelain`
and `git diff HEAD --stat` were empty before the docs were edited. All eight
headless sessions this pass started were stopped, and `pgrep -fl` matches none.
