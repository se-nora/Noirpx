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
