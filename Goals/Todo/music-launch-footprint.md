---
id: music-launch-footprint
title: Check that the game no longer eats the Mac's memory while you play
status: todo
priority: 35
complexity: 6
epic: performance
depends: [hosted-audio-restart-crash]
blocked-by: []
areas: [app-host, tests-infra]
runner: claude
refinement-costs: 7.09
refinement-costs-architect: 1.84
refinement-costs-manager: 4.71
refinement-costs-po: 0.54
---

## Why

On 2026-12-13 and 14 the game was measured using 84 GB and then 37 GB of memory
(135 GB at its worst) after about seven minutes. Fixes were made, and a test
shows that the last one removes the cause it found. But nobody has since
measured the game in a real window with music, which is how it is actually
played. The automatic measurement has no window and no sound, and it reported
"all fine" even without the fix. This goal answers one question: does the memory
still run away when you play? If not, that gets recorded; if so, we get the
numbers needed to fix it. The old before-and-after-music comparison is dropped:
that change shipped long ago and the result would change nothing.

Earlier work: `snapshot-allocation-churn`, `published-bundle-task-retention`
(its `## Result`: "The windowed runaway footprint has not been re-measured"),
`memory-footprint-probe`, `music-launch-evidence`.

## Project owner

2026-12-30: "footprint is allowed, but this goal needs refining as it is old, it
is unclear to me what we are trying to achieve here though".

The goal does not need the `footprint` command: the app reports the same kernel
value itself (`state` reply, `footprintBytes` / `footprintPeakBytes`,
`AppleHost/Headless/MemoryFootprint.swift`). `footprint <pid>` is an optional
cross-check. The unattended permission list
(`scripts/runners/claude-permissions.json` in the loop skill) had no rule for it
on 2026-12-30; a refused cross-check does not block the goal.

## Scope

- Add a `--windowed` option to the headless host: a real window that never takes
  focus or moves the pointer and keeps drawing through its own display link, a
  real audio engine with a muted in-memory router, and the existing commands and
  `state` reply. Count the frames actually drawn. Script pass-through in
  `scripts/noirpx-headless` and `scripts/footprint-run.py` (keep `--serve`
  first).
- The normal app pauses audio when it loses focus
  (`AppleHost/AudioEngine.swift`). Confirm that a window that never becomes
  active still plays music.
- Measure a Release build: a cave run and a streamed run.
- Add a "game falls behind" run: repeatedly pause the measured game's main
  thread (for example with a headless command) while the simulation worker keeps
  publishing, without loading the rest of the Mac. Run it with the current code,
  and again with the old behaviour of `published-bundle-task-retention`
  temporarily put back (one queued main-actor task holding each published
  bundle; scratch change, never committed). Both runs use the same pause
  pattern, long enough that the old behaviour passes the limit. Stop the
  old-behaviour run as soon as it does.
- The window is built around the real game view (`HostView`), not the shipping
  app's SwiftUI window scene; `## Result` says so.
- Update `README.md`, `docs/interfaces/host-and-input.md` and the "Physical
  footprint" section of `PLAN.md`.

Pointers: `AppleHost/Headless/HeadlessOptions.swift` (parsing; `--muted` is
accepted and ignored today), `HeadlessRun.swift` (activation policy:
`.accessory` instead of `.prohibited`), `HeadlessHost.swift` (engine choice,
window, drawing, input already goes to the view's handlers),
`AppleHostTests/HeadlessHostTests.swift`
(`testDrawableAndOffscreenRendersOfTheTitleAreByteEqual` for drawable copies).

Non-goals: comparing old builds or measuring what the music costs; fixing any
growth found; separate readings at loading, sanctuary or death summary (each
run's lifetime peak includes its loading); deliberate CPU load; iOS; sound
quality; the shipping app's window scene; repairing `screenctl`.

No showcase scenario: a measurement tool and a measurement.

## Acceptance

- [ ] A `--windowed` session leaves the frontmost app and the pointer unchanged.
  Without the flag, headless behaviour is unchanged.
- [ ] Tests cover option parsing, the muted real-engine choice and frame
  counting. A script self-test shows that stalled frames make a run invalid.
- [ ] A cave run and a streamed run of at least 420 s each: every sample is
  `playing` with tick and drawn-frame count advancing, music is confirmed
  playing, and current bytes, peak bytes and load average are recorded. A title
  screen reading is recorded.
- [ ] With the old behaviour put back, the falls-behind run exceeds
  2,000,000,000 bytes and is then stopped. If it does not, the result is "no
  answer", not "fixed".
- [ ] With the current code, the same pauses for at least 420 s stay under
  2,000,000,000 bytes, with tick and drawn-frame count advancing between pauses.
- [ ] If every current-code peak is under the limit, `PLAN.md` and `## Result`
  say the runaway was not seen under these conditions. If any is over, `## Result`
  gives the numbers and proposes a performance goal.
- [ ] Every started process is confirmed gone.
- [ ] A window that does not draw (for example because it is covered) makes the
  run invalid, never a pass, and it is not brought to the front to avoid this.
  If a required run cannot be made, the goal is reported blocked with that run
  unverified.

## Result
