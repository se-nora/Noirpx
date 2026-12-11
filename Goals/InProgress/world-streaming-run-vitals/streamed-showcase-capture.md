---
id: streamed-showcase-capture
title: Showcase scenarios and capture for the streamed run
status: inprogress
priority: 15
complexity: 6
track: noita
depends: [world-streaming-host-integration]
blocked-by: []
areas: [capture-tools, tooling, streaming]
group: world-streaming-run-vitals
runner: claude
---

## Why
AGENTS.md requires every pass with a visible or behavioral change to ship one
time-boxed showcase scenario rendered with `CaptureComparison --scenario <id>`.
`SandboxScenario`, `SandboxRunner` and `CaptureComparison` host only a
`CaveRun`, so no streamed-run goal can meet that rule today: vitals, biome
bands, the depth HUD and creatures in the streamed world all need a capture
path first. It is the prerequisite for the showcase evidence of every streamed-run goal.

## Scope
- `Sources/SandboxScenarios` (`SandboxScenario`, `SandboxRunner`,
  `SandboxCatalog`): a scenario can declare a streamed run (seed,
  `StreamedRun.Start`, scripted inputs, `durationTicks`) next to the existing
  Cave Run form. Existing scenarios and their outputs are unchanged.
- `Sources/CaptureComparison`: `--scenario <id>` renders a streamed scenario to
  MP4 through the same snapshot and render path the app uses for a streamed
  run, camera following the character.
- One first scenario in `Sources/SandboxScenarios/Scenarios/`: a scripted
  descent of the guide corridor from the top start that crosses at least one
  chunk-install boundary, with `durationTicks` justified by the measured tick
  at which the stated depth is reached.
- Docs: the showcase scenario section of README.md.
- Non-goals: new streamed gameplay, changes to `StreamedRun` behaviour,
  the comparison (side-by-side) mode for streamed scenarios.

Assumption: the pass reads `SandboxRunner` and `CaptureComparison` first and
keeps one scenario type with a run-kind case, not a second parallel catalog.

## Acceptance
- A test runs the new scenario twice and gets equal state digests, and asserts
  the character passes the stated depth inside `durationTicks`.
- A test loops over `SandboxCatalog.all` and runs every scenario to its end
  without error; digests of the existing Cave Run scenarios are unchanged.
- `.build/release/CaptureComparison --scenario <id> --out
  .goal/showcase/<id>.mp4` produces a playable MP4 that shows the descent with
  no unloaded fill; its absolute path is in the QA evidence.
- An unknown scenario id still fails with the existing explicit error.

## Result
A scenario now declares its run as `SandboxWorld` (`.cave` or `.streamed`), in
one catalog. `StreamedSandboxRunner` drives a `StreamedRun`; `SandboxRunner`
stays Cave-Run-only (about 94 call sites read `runner.run` as a `CaveRun`) and
rejects a streamed scenario with `wrongRunKind`. A streamed scenario with a
cast/paint/wand action or an invalid start is rejected explicitly (a painted
blast is rejected too). `CaptureComparison --scenario <id>` renders a streamed
scenario with a follow camera, lighting, and the unloaded-chunk fill; the frame
count is ceil(durationTicks/2) and a test pins zero frames with unloaded chunks.
`SandboxCatalog.appPlayable` (cave scenarios only) is the app's default list;
README and PLAN describe the two run kinds.

First scenario `guide-corridor-descent`: seed 351 picked from a 1000-seed scan,
`move(1)` at tick 0 and `move(0)` at tick 11, steering reached depth 600 at tick
186 with 78 chunk installs (no fallback to `.corridor(depth: 80)`), `durationTicks`
216. Fingerprint file added; the existing fingerprint files are unchanged.
The app's sandbox list holds 17 Cave Run scenarios (11 + 6 pages), not the 11
the brief said; a host test pins the 17 ids in order.
Showcase: `.goal/showcase/guide-corridor-descent.mp4` (108 frames at 30 fps).
Follow-up goal `streamed-sandbox-playback` plays streamed scenarios in the app.

The video uses the CPU scenario renderer, as cave scenarios do, not the Metal
renderer; Metal parity for streamed frames is not shown. Streamed scenarios
accept only move, jump and levitate inputs.

Unverified: MP4 frame count by ffprobe (108 comes from CaptureComparison output
and three decoded frames); downward motion is judged from terrain change across
three frames; the full AppleHostTests suite ran only at delivery
(`merge-goal.sh --checks full`); iOS and device performance; in-app playback of a
streamed scenario (out of scope); the pinned depth tick and install count hold
only for this seed and generator.
