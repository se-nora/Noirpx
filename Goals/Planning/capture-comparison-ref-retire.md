---
id: capture-comparison-ref-retire
title: Retire CaptureComparison's legacy --ref capture path
status: planning
priority: 60
complexity: 5
track: infra
depends: [capture-comparison-ref-mode]
blocked-by: [nora-decision-world-comparison-video]
areas: [capture-tools]
runner: claude
---

## Why

The `--ref` path of `CaptureComparison` is a second, scripted capture driver
(`BeaconCapture`, `CaveCapture`) beside the scenario catalog. Its only caller is
the loop's merge report (`noirpx-notify`), which uses it for the before/after
world video sent to the project owner.

Open question for the project owner: should merge reports keep sending that
before/after world video? Do not refine this goal before the answer.

## Scope

- If the video is no longer wanted: first remove the world-video step from
  `noirpx-notify` (its script and `SKILL.md`, and the stub in
  `noirpx-loop-v2/scripts/test-telegram-status.sh`; these live outside this
  repository), then remove the path with its options, drivers and docs.
- If it is wanted: drop this goal.

## Acceptance

- To be written at refinement, after the answer.
