---
id: emissive-light-merging
title: Merge the emitter cells of each 4 x 4 block into one light
status: todo
priority: 35
complexity: 6
epic: performance
depends: [emissive-light-merging-spike]
blocked-by: []
areas: [rendering]
group: emissive-light-merging
runner: claude
refinement-costs: 1.53
refinement-costs-general-purpose: 0.99
refinement-costs-manager: 0.54
---

## Why

Each emitting cell is its own light. In the dense lava scene of PLAN.md
"Lighting pass baseline" (2,897 lights) the GPU lighting kernel takes 15.72 ms
at p50 against the 8.3 ms target, and the shadow rays of the roughly 1.4 M
in-range lava light-texel pairs are the cost. The exact levers are spent
(`lighting-tile-light-culling` shipped, `lighting-lava-ray-cost` measured the
rest). `emissive-light-merging-spike` measured the lossy lever: with the
`block4` list the same scene has 222 lights and a p50 of 4.73 ms (PLAN.md
"Lighting pass baseline (emitter merging spike)", one session on a loaded Mac).
This goal ships that list, so a lava field no longer costs more than the whole
lighting budget (PLAN.md pillar 7, scale and performance).

## Scope

### Merge variant

The project owner chose `block4` on 2026-12-14, for now: emitters of one kind
in one world-anchored 4 x 4 block become one light, as
`EmitterLightReduction.block4` builds it (centroid, summed intensity, radius
widened by the distance to the farthest member). Comparison:
`docs/comparisons/emissive-light-merging-spike/index.html`.

### Design

- **One gate.** The reduction runs inside
  `LightingPass.packedLights(from:camera:width:height:)`
  (`Sources/GamePresentation/LightingPass.swift`), before validation and
  projection. Every light list passes through it: the CPU `lightMap`, the Metal
  kernel input (`AppleHost/MetalRenderer.swift`), the app collector
  (`RenderFrameBuilder.computeLightSources`) and the capture collector
  (`LightingPass.fixtureLightSources`). They all get the same reduced list and
  stay in parity; neither collector changes, and `RenderFrame.lightSources`
  stays one source per emitting cell.
- **One switch.** A named constant on `EmitterLightReduction` selects the
  shipping reduction (`block4`). Setting it to `perCell` restores one light per
  cell: a one-line change, and the only place the choice is written.
- **Test seam.** An internal `packedLights` overload takes the reduction; the
  public entry passes the shipping constant. The benchmark and the difference
  test pack the per-cell list through that overload. No second public entry.
- **Camera independence.** Both collectors take whole visible chunks, and the
  chunk edge (64) is a multiple of 4, so a block never straddles the edge of
  the collected area and its merged light does not depend on where the camera
  stands. A check fails when the chunk edge stops being a multiple of the
  shipping block size.
- **Deterministic.** A function of the collected cells only: no frame index, no
  random numbers, no iteration over a dictionary or set (as the spike built it).
- **Emitter match.** Emitters are still recognised by value against
  `FixturePixels.emissiveLight`, as in the spike; every other source passes
  through unchanged and in order.
- **Unchosen variants.** `block2`, `rimDark` and `rimFloor` stay in the enum
  for the benchmark and the picture test behind the comparison page; nothing in
  the render path selects them, and the `rimFloor` floor stays test-only.
- **Docs.** The comments of `EmitterLightReduction` and `LightingShaderSource`
  and PLAN.md "Lighting pass baseline (emitter merging spike)" describe
  `block4` as the shipping list (they say today that only tests and the
  benchmark call the reduction).

Non-goals: emitter intensity or radius tuning; the self-light floor of
`emissive-self-light-readability` (`block4` does not need it); kernel or
tile-list changes; removing the unchosen variants; tagging emitters at
collection instead of matching by value; iPhone measurement.

## Acceptance

- **Timing.** One session of
  `NOIRPX_BENCHMARK=1 swift test -c release --scratch-path .build --filter LightingBenchmarkTests/testEmitterMergeTimings`
  (per-cell list and shipping list interleaved in the same rounds), with the
  1-minute load before and after and every lava GPU sample of both lists
  printed, as the cave benchmark of `lighting-cave-gpu-timing-bimodality`
  prints them. The lava GPU kernel p50 of the shipping list is at most 8.3 ms.
  PLAN.md "Lighting pass baseline" records, from that session, both lists' lava
  and cave p50 and maximum, the merge cost per frame and the load. If the
  samples of one list fall into two bands, `## Result` gives the p50 of each
  band.
- **Light-map difference.** A test compares the CPU light map of the shipping
  list with the per-cell list on the cave and lava scenes of
  `LightingMetalTests` and pins the maximum and mean absolute difference per
  channel: cave zero in every channel; lava at most 248/171/20 (maximum) and
  1.32/1.52/0.20 (mean), R/G/B, the spike's figures. If a goal merged since
  0.319.0 changed the light model (the `lava` golden digest on `main` differs
  from the spike's), the test pins the figures measured on the current model
  and `## Result` gives them next to the spike's.
- **Parity.** CPU and Metal light maps of the shipping list differ by at most
  2/255 per channel on the cave and lava scenes; two CPU runs on one snapshot
  are byte-identical; a test shows that the app collector's and the capture
  collector's lists pack to the same reduced list (`ParityTest`).
- **Unchanged cases.** A scene without emitters produces a byte-identical light
  map; a lone emitter cell packs as it does per cell. In
  `LightingMetalTests.testGoldenDigestCPU` the `cave` and `seeded` digests are
  unchanged; every re-recorded digest is listed in `## Result` with the
  reason.
- **Camera independence.** A test packs one snapshot for cameras shifted by 1,
  2 and 3 cells on each axis inside the same set of visible chunks: the packed
  lights differ by exactly that shift and nothing else.
- **Switch.** A test packs the lava scene through the overload with `perCell`
  and gets one packed light per emitting cell, so the way back stays working.
- **Showcase.** A new scenario with a lava pool at least 30 x 20 cells and a
  one-cell lava stream that flows for the whole time box renders with
  `.build/release/CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4`.
  The QA evidence names the MP4 and PNG frames of the pool and of the stream
  (`--frames` once `showcase-frame-export` has merged; otherwise a frame read
  from the MP4 by the tester), and says whether the halo of the pool or of the
  stream visibly jumps between frames while the lava moves (the spike judged
  stills only). The new scenario's fingerprint is recorded; every existing file
  in `Tests/ScenarioFingerprints` is unchanged (the merge is presentation
  only).
- `scripts/checks.sh --full` passes.
- `## Result` states what stays unverified: at least the physical iPhone.
