---
id: showcase-frame-export
title: CaptureComparison writes chosen showcase frames as PNG files
status: planning
priority: 40
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [tooling]
runner: claude
---

## Why

A loop agent cannot look at a rendered showcase MP4: in the
`world-streaming-run-hud-map` pass, `ffmpeg` frame extraction was denied to the
implementer and the tester, so what the video shows was not checked by eye.

## Scope

- A `CaptureComparison` option that writes selected frames of a scenario render
  as PNG files next to the MP4, so QA can open them.
- Non-goals: changing what the capture pipeline renders.

## Acceptance

- One documented command renders a scenario and writes the requested frames as
  PNG files; a test checks the file count and that each frame has the video's
  size.
- Without the option, the render output is unchanged.

## Result

Written at delivery.
