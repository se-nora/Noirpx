---
id: level-exit-visuals
title: The level exit band is marked in the world
status: inprogress
priority: 45
complexity: 5
track: noita
depends: [level-complete-transition-wiring]
blocked-by: []
areas: [rendering, renderer]
runner: claude
---

## Why

PLAN.md pillar 4 (descent and run structure) and pillar 6 (readable
presentation). A level completes when the player's body reaches the exit band:
its bottom row at or below `world.extents.minY + height / 16`
(`level-transition-core`). The only cue is the HUD distance readout wired by
`level-complete-transition-wiring`; nothing in the world shows where the band
begins, so the transition arrives without warning and the player cannot aim
for it.

## Scope

- The simulation publishes the exit boundary row; rendering only reads it.
  `RenderFrame` (built by `RenderFrameBuilder`) carries the boundary row as an
  optional value taken from the one `CaveRun` value that defines the rule (the
  same source as the cells-remaining readout). It is absent in a sanctuary,
  in sandbox scenarios without a cave run, and after completion latches.
- A world-anchored marker along the boundary row across the visible columns,
  original art: a thin patterned line whose pattern animates from the frame
  tick (deterministic, no wall clock). It draws over empty cells and over
  material cells alike, without hiding what is beneath (translucent or
  dotted), and it scrolls with the camera.
- Readable in the dark: the marker is shown at a fixed brightness wherever the
  row is on screen, also where no light reaches. It is not implemented as one
  light per cell (the lit-scene budget in PLAN.md "Lighting pass baseline" has
  no room), and it adds no entries to the light list.
- One shared function in `GamePresentation` draws the marker for a frame,
  camera and viewport; the CPU path (`RenderGraph.composite`, used by
  `CaptureComparison` and the headless host) and `MetalRenderer.draw` both
  call it, so the two paths agree by construction. The step sits after
  lighting and before the HUD; the delivery pass records in PLAN.md how the
  Metal path keeps the marker unlit (drawn into the unlit overlay it already
  mixes over the lit image, or an equivalent that passes the parity check
  below).
- This goal is void if `world-continuous-descent` merges first, because that
  goal replaces level transitions; in that case it is dropped at dispatch.

Non-goals: world generation or any cell change (no exit structure, portal or
material), the completion rule, HUD readout, transition animation or audio,
a minimap marker.

## Acceptance

- Unit tests (`Tests/GamePresentationTests`): with a boundary row inside the
  viewport, marker pixels appear exactly on that screen row and nowhere else;
  with the row outside the viewport or absent, the composite is byte-identical
  to the frame without a boundary; in an unlit frame (ambient only) the marker
  pixels are at the fixed brightness, not multiplied by ambient; two frames
  with the same tick are byte-identical and two ticks one pattern step apart
  differ.
- A `CaveRun` driven test: the published boundary row equals
  `world.extents.minY + height / 16`, is absent in the sanctuary and after
  completion.
- Metal parity: an `AppleHostTests/MetalRendererTests` case reads a marker
  pixel back from the offscreen target and matches the CPU composite within
  the tolerance constant of `metal-flash-pixel-parity` when that test exists,
  otherwise within 4/255 per channel.
- Showcase: a new scenario `level-exit-band` in
  `Sources/SandboxScenarios/Scenarios/` (one line in `SandboxCatalog.all`)
  whose camera shows the boundary row in a dark cave section; its test asserts
  marker pixels on the boundary row within the time box. If sandbox scenarios
  cannot carry a cave-run boundary, the scenario layer gets the smallest
  addition that lets one declare the row, and `## Result` says so. Render with
  `.build/release/CaptureComparison --scenario level-exit-band --out .goal/showcase/level-exit-band.mp4`
  and put the absolute MP4 path in the QA evidence.
- A Release screenshot of the launched macOS app near the bottom of a level
  (reached with the launch-argument hook of
  `level-complete-transition-wiring`, or by play) shows the marker.
- World generation and simulation digests are unchanged;
  `scripts/checks.sh --full` passes.

## Result

In a Cave Run, a thin dashed cyan line now marks the row you have to fall to for
the level to complete. It stays at full brightness where no light reaches,
leaves gaps that show the cells beneath, scrolls with the camera, steps with the
simulation tick, stays under the HUD, and is gone in the sanctuary and after
completion. Cave sandbox scenarios draw it too, so the scenario layer needed no
addition. New showcase: `level-exit-band`
(`.goal/showcase/level-exit-band.mp4` in the goal worktree).

Unverified:

- No frame of the showcase MP4 was viewed. The drawing path is covered by the
  scenario render test and by headless captures of the same scenario.
- iOS launch and tests; physical iPhone visibility and performance.
- The line scrolling with the camera in the running app (stills only; unit and
  Metal tests cover the follow camera).
- Performance cost of the marker pass.
