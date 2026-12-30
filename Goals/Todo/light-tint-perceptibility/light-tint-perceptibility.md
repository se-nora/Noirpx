---
id: light-tint-perceptibility
title: A player can see the colour light picks up in water and lava
status: todo
priority: 35
complexity: 6
epic: graphics
depends: [light-tint-perceptibility-spike]
blocked-by: []
areas: [rendering, renderer]
group: light-tint-perceptibility
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why

`light-material-tint` filters light per material and measures the shift
(submerged sand B/R x1.099 on the CPU composite, x1.064 in the app), but by eye
the sand under a water pool reads darker olive-brown, not bluer: the in-game
ambient (0.15, uncoloured) and the yellow sand palette swallow a blue-filtered
light. The PLAN.md pillar "Readable, atmospheric presentation" asks that a
player can tell what a light passed through; the delivered effect is correct
but not yet readable.

## Scope

- Owner decision (2026-12-14): build candidate (a), setting `column`
  (the ambient takes the tint of the water above each cell). Candidates (b),
  (c) and (d) are not built.
- Ship the candidate that `light-tint-perceptibility-spike` recommends in
  PLAN.md "Light tint perceptibility candidates": one of (a) ambient under a
  translucent material takes its tint, (c) a hue shift in the composite, or
  (d) a different ambient level. The spike's table decides; this goal does not
  re-measure.
- The change lives where the tint is composed: `LightingPass`
  (`Sources/GamePresentation/LightingPass.swift`), `FixturePixels.applyLightMap`
  and `LightingShaderSource`, with the CPU path and the Metal kernel changed
  together. Water T (R/B 0.75 at 15 cells, `Sources/GamePresentation/MaterialOptics.swift`)
  stays as shipped. If the spike finds no candidate reaches the threshold,
  this goal is blocked on the owner's question: may water T exceed R/B 0.75
  at 15 cells (candidate b)? Add the `## Blocked` section then. The same
  holds if the spike recommends candidate (d) with an app ambient other than
  0.15: the ambient level changes the look of every scene, so the owner
  confirms the value before this goal runs.
- The showcase video ambient (0.5) is not changed unless the spike shows the
  chosen candidate needs it; the video benefits from the app path through
  `scenario-capture-lighting`.
- `light-water-glint` (running) edits the same lighting math and the optics
  table; the shared `rendering` area serializes the two, and this goal
  rebases on its result. `lighting-tint-cave-regate` re-gates the same kernel;
  both share `rendering`.
- Out of scope: refraction, scattering, caustics, new materials, any change
  to SimulationCore, saves, replays or the digest.

## Acceptance

- CPU and Metal light maps agree within 2/255 per channel
  (`Tests/GamePresentationTests/LightingMetalTests.swift`); scenes without a
  translucent material are byte-identical to before, golden digests unchanged.
- The `light-through-liquids` composite meets the spike's threshold (delta E
  of at least 2.3 between dry and submerged sand at 11 cells after lightness
  matching), asserted by a test that reuses the spike's harness.
- Visible in the running app, via the headless route:
  `scripts/noirpx-headless goto sandbox-list --out <dir>`, then
  `scripts/noirpx-headless send --out <dir> "click-tag sandboxScenario:<n>"`
  where `<n>` is the catalog index of `light-through-liquids` from
  `swift run -c release CaptureComparison --list-scenarios`, then
  `scripts/noirpx-headless send --out <dir> "capture tint-after"`; the state
  file reads `appScreen: sandbox` and the capture is read before and after the
  change (read `docs/game-states.md` first). The QA evidence names both PNG
  paths and the measured delta E of the app capture's two sand patches.
- GPU lighting kernel p50 for the cave and lava scenes, before and after in
  one session (`NOIRPX_BENCHMARK=1 swift test -c release --filter LightingBenchmarkTests`),
  is written in `## Result`; a rise above 5 % in either scene is called out.
- Showcase scenario: `light-through-liquids` is re-rendered with
  `.build/release/CaptureComparison --scenario light-through-liquids --out .goal/showcase/light-through-liquids.mp4`
  and its fingerprint file is unchanged.
- `scripts/checks.sh --full` passes.

## Result

Written at delivery.
