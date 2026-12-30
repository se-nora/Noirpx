---
id: render-graph-composed-frame
title: The game draws the world through one call to the render graph
status: todo
priority: 20
complexity: 8
epic: graphics
depends: [chunk-atlas-removal]
blocked-by: []
areas: [rendering, renderer, app-host, tests-infra]
runner: claude
---

## Why

What is drawn over what, and what hides the witch, is one rule set. It is
written out in several places:

- `MetalRenderer.draw` runs the graph's passes, then adds the unloaded fill, the
  witch, the hazard marks that hide her, projectiles, particles, creatures, the
  blast flash and the exit line by hand, in an order each step depends on.
- `RenderGraph.composite` and `RenderGraph.image` repeat that order for tests
  only. They leave out the unloaded fill and draw the exit line after lighting,
  so tests can pass on a picture the game never shows.
- The capture tools have further copies (`captures-draw-composed-frame`).

A new thing in the world therefore has to be added in each copy, and a missed
one shows up as a wrong picture, not as an error.

The project owner settled the decisions below. The picture in the game does not
change.

## Scope

### 1. One call

`RenderGraph` (`Sources/GamePresentation/RenderGraph.swift`) owns the drawing
order and what hides the witch. A caller makes one call and gets back a
**composed frame**:

- **The cells before lighting:** background, materials, unloaded fill, hazard
  marks, projectiles, particles, creatures, pickups, blast flash and exit line.
  Alpha stays the lit flag: 255 lit, 0 for the exit line's dashes.
- **The witch and her loose hat,** in their own finer pictures, with whatever
  covers them already cut out.

The call takes the frame, the previous frame and the interpolation amount, the
viewport and camera, the snapshot, and for a streamed run the residency mask and
world bounds. Its exact shape is the implementer's choice, within these limits:

- A caller cannot see or reorder layers. The numbered layers, `execute`,
  `compositeDynamicLayers` and the `WitchLayer` steps are private to the module.
  Only what `Sources/CaptureComparison` still calls stays public, until
  `captures-draw-composed-frame` moves it over.
- The buffers for the witch's pictures are reused from frame to frame, as today.
- `material-chunk-pixel-cache` will later hand in a finished material picture.
  Leave a clear place for it; do not add an unused parameter now.
- If `creature-figures` has merged, its figures and what hides them belong to the
  composed frame in the same way as the witch.

### 2. Two ways to finish a composed frame

- **The game:** `MetalRenderer.draw` uploads the composed frame and lights it on
  the GPU as today. The HUD keeps its own texture and stays outside.
- **Tests and tools:** one CPU function lights a composed frame, respects the
  unlit mark, scales it up and puts the witch on top. It replaces what
  `RenderGraph.composite`, `image` and `executeHeadless` do now.

### 3. Deletions

- In `RenderGraph`: `composite`, `compositeCells`, `image`, `executeHeadless`,
  the stub UI layer, and any public access that no caller outside the module
  needs.
- The GPU branch in `MaterialPass` and `RenderContext.device`, which is always
  nil.

### 4. Tests

- Tests that index layers or call the deleted functions go through the one call
  and the CPU function: `RenderGraphTests`, `ExitBandMarkerTests`,
  `WitchLayerTests`, `BackgroundCompositionTests`, `ParticleSystemTests`,
  `DynamicLayerCompositeTests`, `PlayerOverlayTests`, `AmbientSourceTests`,
  `OverlayColorTests`, `PickupRenderingTests`, `EntityInterpolationTests`,
  `EntityInterpolationGoldenTests`, `RenderBossTests`, and in `AppleHostTests`
  `MetalRendererTests` and `WitchMetalTests`.
- A test that only checks how layers are numbered or passed around is deleted.
  A test that checks a drawing rule keeps its assertion.
- A pinned test picture may change only because the test path now matches the
  game: the exit line is no longer lit and the unloaded fill appears. `## Result`
  names each one.

### 5. Docs

- Add to `docs/GLOSSARY.md`: **Composed frame:** the world as drawn for one
  moment, before lighting, with everything that covers something else already
  resolved.
- PLAN.md (Rendering) and `docs/interfaces/host-and-input.md` describe the one
  call, the drawing order and the two ways to finish.

### Non-goals

- The capture tools and the `FixturePixels` rasterizers
  (`captures-draw-composed-frame`).
- The HUD, the light model, light masks and tile lists.
- Any change to the drawing order or to what the game shows.

## Acceptance

- [ ] In `AppleHost/`, only the call to `RenderGraph` decides drawing order:
      `grep -rnE 'compositeDynamicLayers|applyDynamicLayers|hideHazardMarks|hideExitDashes|applyBlastFlash|ExitBandMarker\.draw|UnloadedChunkFill\.|WitchLayer\(' AppleHost`
      returns nothing.
- [ ] The game's picture is the same: headless captures at the same ticks are
      byte-identical before and after for a Cave Run with creatures, projectiles
      and a blast; the exit line in the dark; the witch behind burning pitch and
      behind a creature; her hat off her head; a streamed run with unloaded
      chunks in view; and a sandbox scenario.
- [ ] One test draws all of the above kinds of thing on top of each other and
      checks which one is seen in each cell, and what is cut out of the witch.
- [ ] A hosted test shows that Metal and the CPU function agree within 2/255 on
      the same composed frame. The cases of the merged `metal-flash-pixel-parity`
      pass with their assertions unchanged.
- [ ] The time for the CPU part of a frame, measured before and after in a
      Release build on the same scene, is not higher after, and drawing a frame
      allocates no new witch buffers.
- [ ] `## Result` lists every deleted test with its reason; no other assertion is
      weakened.
- [ ] Digest pins and `Tests/ScenarioFingerprints/` are unchanged.
- [ ] `scripts/checks.sh <worktree> --quick` and `--full` pass; the macOS and iOS
      builds succeed with no new warning.
- [ ] The Release macOS app, launched muted, shows a Cave Run, a streamed run and
      a sandbox scenario as before.
- [ ] Pure refactor: no showcase scenario.

## Result

Written at delivery.
