---
id: scenario-playback-interpolation
title: Let showcase playback render between ticks
status: planning
priority: 25
complexity: 6
track: noita
depends: [entity-render-interpolation]
blocked-by: []
areas: [rendering, capture-tools]
runner: claude
---

## Why

Scenario playback has no CameraController and samples at tick boundaries, so no showcase scenario can
show the glide of entity-render-interpolation on video.

## Scope

- Give scenario playback in CaptureComparison an option to render extra frames between ticks, using
  the same previous-frame and alpha blend as the app.
- The option is off by default.
- Out of scope: changing any existing scenario or its duration.

## Acceptance

- A scenario with a creature moving across the screen renders frames between ticks in which the
  sprite sits between tick cells.
- With the option off, the existing scenario fingerprints (`Tests/ScenarioFingerprints`) and videos
  are unchanged.
- `scripts/checks.sh --full` passes.

## Result
