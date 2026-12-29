---
id: replay-recorder-debug-toggle
title: Start and stop replay recording from the debug panel
status: todo
priority: 40
track: infra
depends: [replay-recorder]
blocked-by: []
areas: [app-host, hud, simulation-worker, replay]
runner: claude
complexity: 5
refinement-costs: 1.47
refinement-costs-architect: 0.71
refinement-costs-manager: 0.76
---

## Why

Replay recording starts only with the `--record-replay` launch argument, read
once at launch (`AppleHost/HostView.swift`), so a tester who meets a bug
mid-session cannot capture the input leading up to it. The original recorder
goal asked for a toggle in the debug panel so a tester can start and stop a
recording during a session; `docs/manual-verification-report.md` (R1, R3) lists
"no in-app toggle" as not implemented. Serves the seeded-reproducibility
pillar: replays are only useful if they are easy to make.

## Scope

One goal, two module briefs in build order (the pieces share one tag and one
status type, so a HUD-only slice would ship a button that does nothing).

**Brief 1: GamePresentation and HUDRender**

- New `DisplayActionTag.toggleReplayRecording`, with every exhaustive consumer
  updated in the same change: the tag name mapping in
  `Sources/GamePresentation/DisplayList.swift` (used by the headless
  `click-tag`), the `HUDAccessibility` label/hint/value, and
  `GameModel.isSandboxControl`.
- A GamePresentation value type for the status (off / waiting for a run /
  recording with a path / unavailable with a reason) and a `DisplayListState`
  field for it, so the renderer never sees AppleHost types.
- `DebugPanelComponent` (`Sources/GamePresentation/InGameComponents.swift`)
  gains a button row at least `state.minimumTouchTarget` tall that shows the
  status (path truncated to fit) and carries a hit region for the tag, plus a
  `.hudPanel` backdrop region so clicks on the panel no longer reach the world
  (precedent: `MaterialPickerComponent`). Do not rewrite the error row: the
  goal `host-error-visible` (same `areas`) also edits `DebugPanelComponent.lines`
  and the `debug-panel` catalog picture, so the two are serialized; whichever
  lands second rebases on the other.
- `Sources/HUDRender/UICatalog.swift`: new entries `debug-panel-recording`
  (open file, path shown) and `debug-panel-recording-unavailable`; the existing
  `debug-panel` entry now shows the Off state.

**Brief 2: AppleHost** (after brief 1 merges into the branch)

- New `SimulationCommand.setReplayRecording(Bool)`, sent from
  `GameModel.handleActionTag` through `simulationWorker.enqueueCommand` and
  drained by `drainAndProcessCommands` (which also drains while paused). It is
  not a simulation input and must stay out of any future command recording
  (`replay-record-commands`).
- `SimulationWorker`: a worker-thread flag `replayRecordingRequested`, set
  initially from the launch argument. Rotation (`restartReplayRecording`)
  opens a file on a run install only while the flag is set, so a file is never
  reopened after the user stopped. Start with a run installed opens a file at
  once; start on the title or in the sandbox waits and opens on the next run
  install. Stop clears the flag and closes the file. A write failure keeps the
  flag so the next install retries, and reports the error.
- Mid-run header: add a per-run consumed-input counter (one add per consumed
  input, reset at each run install, touching no world state) and write it as
  the header's `startTick` when a file opens mid-run; the first tick line is
  `startTick + 1`. Files started by the launch argument or at run install stay
  byte-identical (`startTick` 0). `N` is then the consumed-input index within
  the installed run, not within the file; format version stays 1
  (`ReplayPlayer` already honours `startTick`).
- Status channel: `onReplayRecordingChanged` worker callback (the existing
  `on...` pattern, hopping to the main actor) into a `GameModel` published
  value feeding the new `DisplayListState` field. Status is host state, not
  part of `SnapshotBundle`.
- `HostView`: resolve `ReplayRecorder.defaultDirectory` (with the
  `NOIRPX_REPLAY_DIR` override) once per process whether or not the launch
  argument is present, and always give each window a recorder when it resolves
  (construction does no I/O). The launch argument becomes only the initial
  value of the flag. A bad override gives no recorder and the panel shows
  "unavailable: <reason>"; the stderr line stays only when `--record-replay`
  was given.
- Docs in the same change: `docs/interfaces/host-and-input.md` ("Replay
  recording": the toggle, the meaning of `N` and `startTick`, the cost
  paragraph), PLAN.md's replay recording decision bullet, and the manual
  verification report's R1 row if it states "no in-app toggle". Update the
  sentence about `launchDirectory` if that API is retired or changes role.
- If `scripts/noirpx-headless` can point `NOIRPX_REPLAY_DIR` into the `--out`
  directory, add a route `debug-panel-recording` (open the panel, click the
  tag) and a line in `docs/game-states.md`; if it cannot, skip the route and
  say so in `## Result`. A route must never write into the user's real replay
  folder.

Non-goals: a hotkey, iOS access to the panel (it has no button for it today),
recording commands, playback, a digest overlay, a file browser, persisting the
toggle across launches.

Showcase scenario: exempt. This is a debug-only host control that writes
files; it changes no simulation rule, and a scenario's end-state fingerprint
can neither show nor observe it. The catalog pictures (and the headless route
if it lands) are the visible evidence; say this in `## Result`.

## Acceptance

- `AppleHostTests/ReplayRecorderHostTests.swift` (worker-driven, with
  `NOIRPX_REPLAY_DIR` in a temp folder):
  - no launch argument and no command: no replay file is created;
  - a start command mid-run opens a file whose header `startTick` is the run's
    consumed-input count and whose first tick line is `startTick + 1`;
  - after a stop command, a restart and a new run open no file;
  - a start sent while no run is installed opens no file until the next run
    install, whose file has `startTick` 0;
  - a launch-argument recording is byte-identical to the output before this
    change;
  - the cave-run state and digest after N ticks are equal with and without
    toggling (extend `testRecordingDoesNotChangeTheCaveRun`);
  - the status callback reports the open path, off, and a write error;
  - an invalid `NOIRPX_REPLAY_DIR` records nothing and reports unavailable.
- GamePresentation tests: the panel row shows Off, Waiting, Recording with the
  path, and Unavailable with the reason; its hit region carries
  `toggleReplayRecording` and is at least `minimumTouchTarget` tall; a
  `.hudPanel` backdrop region is present; the accessibility label and value
  exist; every tag consumer handles the new case (tests loop over all tags).
- `HUDRender --catalog <dir>` writes `debug-panel-recording.png` and
  `debug-panel-recording-unavailable.png`, the `debug-panel` picture reads Off,
  and `UICatalogTests` pass; the pictures are opened and described in the
  evidence.
- `scripts/checks.sh <worktree> --quick` passes with the warning gate; no new
  warning.
- `## Result` lists what stayed unverified (for example the iPhone, and an
  in-window click if the headless route is skipped).
