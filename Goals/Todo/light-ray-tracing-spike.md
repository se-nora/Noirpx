---
id: light-ray-tracing-spike
title: Spike forward-traced 2D light that bends and reflects, against the shipping lighting
status: todo
priority: 28
complexity: 8
epic: graphics
depends: []
blocked-by: []
areas: [rendering]
runner: claude
refinement-costs: 6.35
refinement-costs-architect: 2.11
refinement-costs-manager: 3.78
refinement-costs-po: 0.46
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation). The project owner answered
the open question in `light-translucent-filtering` on 2026-12-21: none of its
options A, B or C; explore 2D ray tracing on the GPU for refraction and
reflection, as a spike first. Point lights bend and reflect too, so they are
traced without waiting for a directional light; directional and cone lights are
also in scope to explore. No flashlight is a prerequisite. No goal did that yet.

The shipping kernel (`lightingCompute` in
`Sources/GamePresentation/LightingShaderSource.swift`) gathers light per texel
along straight lines from point lights, so light cannot bend in water or glass.
Rays have to be traced forward from the light instead.

## Scope

A prototype in Metal compute in the `GamePresentationTests` target
(`Tests/GamePresentationTests/LightRayTracingSpike*.swift`, Metal source as a
Swift string), run headless by one documented `swift test` command gated by
`NOIRPX_LIGHT_RAY_SPIKE=<absolute output directory>`. It reads a scene snapshot
(materials and lights) and writes images and timings. Do not gate it with
`NOIRPX_BENCHMARK`, which `scripts/checks.sh --full` sets; add the skip to
`Tests/skip-list.tsv`. Tests that run in the default tier use small grids and
each takes under 3 s in Release. `Sources/`, `AppleHost/` and `Package.swift` do
not change. The code stays committed as test-only code; the goal that follows the
owner's answer promotes or deletes it.

The test target already offers the cave and lava scenes, small fixture scenes,
`LightingPass.packedLights` and `lightMasks`, the shipping kernel through
`LightingMetalHarness`, the interleaved timing of `testEmitterMergeTimings` and
`PNGWriter`. The bending ray walk, a material or index input, surface normals,
directional and cone lights, and integer accumulation are new.

- Trace forward from the lights `LightingPass.packedLights` returns (a fan of
  rays over all angles), and from directional lights (direction, colour,
  intensity) and cone lights (also position, half-angle, reach) that exist only
  in the prototype's scenes. The point lights do not wait for the others.
- State a ray budget as rays per cell of the circumference at the light's outer
  reach (`2 * radius`), so small emitter lights and the player light are sampled
  equally densely. Cap steps and boundary events per ray and state both caps.
- Normalise so that a point light in empty air matches the shipping falloff:
  mean difference at most 2/255. Keep the shipping self-light of emitting cells.
  Use the shipping transmission curve, its cutoff included, on the depth summed
  along the whole bent path.
- Refraction, Fresnel reflection and total internal reflection at material
  boundaries, from a table that belongs to the prototype; `MaterialOptics` does
  not change (its index drives the shipping glint). Air, fire and steam 1.0;
  water and magic liquid 1.33; ice and permafrost 1.31; acid, blood and slime
  1.35; oil 1.47; glass and lava 1.5; crystal 1.54. The values for magic liquid,
  acid, slime and lava are chosen, not physical. Every other material only
  absorbs, with its shipping penetration depth. One index per material, so no
  rainbow.
- Reflection happens only at these boundaries: rock, gold and other opaque
  materials do not bounce light. The page says so and lists the index table,
  marking the chosen values.
- Cell faces are axis-aligned, so a lens or prism needs reconstructed surface
  normals. State the method and show one picture with raw cell-face normals.
- Glass keeps its shipping penetration depth of 4 cells, which passes about 20%
  through 8 cells and 6% through 16. Keep the lens or prism at most 12 cells
  thick, and add one labelled picture with a clearer prototype-only glass.
- A CPU reference of the same tracing, to compare the GPU result with.
- At least two ray budgets or noise-reduction variants, against the shipping
  lighting.
- `light-material-tint` and `light-water-glint` stay as shipped in the app.
  Traced pictures apply the same tint along the path and leave out the glint,
  because the traced reflection replaces it. The page says so.

Traps:

- Compile the prototype with safe math through `MTLCompileOptions.mathMode`
  (`fastMathEnabled` is reported deprecated, and warnings are errors).
- Split long traces over several command buffers and add up their GPU times: one
  long dispatch can hit the GPU time limit.
- Overlapping lava lights can overflow a 32-bit sum: test the worst texel.
- Cave GPU timing falls into two bands (PLAN.md, lighting baselines) and other
  passes load the machine: compare only within one session.
- `PNGWriter` does not compress. Commit cell-resolution images, recompressed
  losslessly, and keep the page folder under 5 MB.
- Video is encoded with ffmpeg, as the scenario renderer does
  (`Sources/CaptureComparison/ScenarioRender.swift`).
- Use only the recorded cave seed of the lighting tests and hand-built scenes;
  generate no other worlds.
- Put new code in new files: other goals may edit the existing lighting tests.

Out of scope: any change to the shipping renderer, kernel or CPU light map;
simulation changes; a player flashlight, which is not a prerequisite; new
materials; the implementation goals, which follow the owner's answer.

`light-translucent-filtering` depends on this goal. Its A/B/C question is
answered (none of them) and its rule that refraction needs a directional light
is superseded: its refinement starts from the answer to this spike.

If time runs short, drop variants beyond two. `## Result` says what was dropped.

## Acceptance

- One documented command renders every comparison scene headless: a cave, the
  lava scene, point lights beside a water surface, and a glass lens or prism with
  a point light, with a directional light and with a cone light. Shipping has no
  directional or cone light, so its panel in those scenes shows the scene without
  that light and is labelled so.
- Every water and glass scene also shows the traced result with all indices 1.0
  (no bending or reflection), so their effect is visible apart from the change to
  forward tracing. The cave comparison includes a water pool lit by point lights,
  hand-placed in the recorded cave if none is in reach. A synced video shows that
  pool's surface changing by a cell with the light still, over hand-authored
  frames (no simulation).
- In a fixed scene with flat, axis-aligned water and glass slabs, the ray
  direction recorded from the tracer matches Snell's law within 0.5 degrees on
  entry and exit, on CPU and GPU, for a point light and a directional light (45
  degrees in air gives 32.1 in water and 28.1 in glass). Beyond the critical
  angle (48.8 degrees in water, 41.8 in glass) no light leaves. The error on a
  slanted surface is reported, not asserted.
- A pocket behind at least 32 cells of rock on every side is exactly 0. No ray
  passes a wall cell, or slips between two diagonally touching wall cells,
  without that wall's absorption. Behind a one-cell rock wall in an otherwise
  empty scene, the mean light is within 2/255 of the shipping light map.
- Light accumulates in integer fixed point with atomic adds, with the scale and
  overflow headroom stated. No random source depends on the clock. The same input
  gives byte-identical images in two runs on the same Mac.
- In the small test scenes GPU and CPU differ by at most 1/255 on average, and at
  least 99% of texels are within 2/255. Mean, share and maximum are reported for
  every comparison scene. A missed GPU/CPU, Snell or falloff tolerance with a
  named cause does not block delivery: it is stated on the page and in
  `## Result`, and the test records the figure without asserting it. The
  tolerance itself is not changed.
- Per variant, noise is the mean difference to a converged render with at least
  32 times the rays. Static flicker is the mean and maximum difference between
  consecutive frames (0 if the ray pattern never changes). Moving flicker uses a
  light moving 0.25 cells per frame for 60 frames: mean and p99 per texel of the
  second difference between frames. Shipping stands beside it with the light
  rounded to whole cells, as it ships. The moving case is also a synced video on
  the page. Caustics of each variant are shown.
- GPU p50 and p95 per variant stand next to the shipping kernel from the same
  session at the same map size, for cave and lava: at least 96 interleaved rounds
  in balanced order after 5 warm-ups, counting every pass including clear and
  resolve. Report map size, light count, load average and any two-band
  distribution. Time the lava scene with both the per-cell and the `block4` light
  list, so the result holds whether or not `emissive-light-merging` has merged.
- The delivery has no diff in `Sources/`, `AppleHost/`, `Package.swift` or
  `Tests/ScenarioFingerprints/`, and the existing lighting digest tests pass
  unmodified. `## Result` says that no showcase scenario is added because the app
  does not change.
- `docs/comparisons/light-ray-tracing-spike/index.html` with `overview*.png`
  follows the spike page rules in `AGENTS.md`, gives a recommendation and says
  that the iPhone cost is unmeasured.
  `~/.config/opencode/skills/noirpx-loop-v2/scripts/render-page.sh
  docs/comparisons/light-ray-tracing-spike/index.html <dir>` prints `PAGE OK`,
  and its `page.png` shows the images.
- `## Result` names the page's path and ends with the owner question and its
  numbered choices as its own last paragraph, one choice keeping the current
  lighting. No choice adds a new game light source as part of adopting tracing:
  effects that need a directional or cone light are labelled "needs a light the
  game does not have", and adding one is a separate choice.
