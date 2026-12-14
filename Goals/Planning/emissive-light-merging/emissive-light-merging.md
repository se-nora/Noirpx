---
id: emissive-light-merging
title: Merge connected emitter cells into fewer area lights
status: planning
priority: 35
complexity: 6
track: perf
depends: [emissive-light-merging-spike]
blocked-by: []
areas: [rendering]
group: emissive-light-merging
runner: claude
---

## Why

Each emitting cell is its own light. Per-tile culling is shipped and the dense
lava scene of PLAN.md "Lighting pass baseline" (2,897 lights) still takes
13.96 ms of GPU lighting at p50 before tint (PLAN.md "after
`lighting-lava-ray-cost`") and 15.55 ms with the tinted kernel (PLAN.md
"Lighting pass baseline (material tint)"), against the 8.3 ms target. The
shadow rays of the roughly 1.4 M in-range lava light-texel pairs are the cost
(PLAN.md, about 14.0 ms of the 14.2), and the exact levers measured by
`lighting-lava-ray-cost` do not close the gap. Merging connected emitter cells
into fewer lights cuts the number of rays and is the remaining lever (PLAN.md
pillar 7, scale and performance). The 15.55 ms figure comes from a loaded Mac
and from a harness that predates the per-sample benchmark of
`lighting-cave-gpu-timing-bimodality`; the delivery pass measures the shipping
figure again in the same session as the merged one.

## Scope

### Merge variant

The project owner chose `block4` on 2026-12-14, for now: emitters of one kind
in one world-anchored 4 x 4 block become one light, as
`EmitterLightReduction` builds it. Comparison:
`docs/comparisons/emissive-light-merging-spike/index.html`.

### Design

- The chosen reduction step runs inside the one gate every light list passes
  through, `LightingPass.packedLights(from:camera:width:height:)`
  (`Sources/GamePresentation/LightingPass.swift`; called by the CPU
  `lightMap` and by `AppleHost/MetalRenderer.swift`), so the CPU path, the
  Metal kernel input, the app collector (`RenderFrameBuilder.computeLightSources`)
  and the capture collector (`LightingPass.fixtureLightSources`) all get the
  same reduced list and stay in parity. It reuses the reduction function the
  spike (`emissive-light-merging-spike`) built behind its test parameter; the
  parameter becomes the shipping behaviour.
- Deterministic: a function of the visible cells only (no frame index, no
  random numbers, stable iteration order).
- Golden digests of scenes with emitters (`LightingMetalTests`) are
  re-recorded once, with the measured difference stated; the digest of the
  scene without emitters stays byte-identical.
- Reversible: one named constant (or enum case) selects the shipping list, so
  reverting to one light per cell is a one-line change.

Non-goals: emitter intensity or radius tuning, the self-light floor of
`emissive-self-light-readability` (`block4` does not need it), kernel changes.

## Acceptance

`<variant>` is `block4` and `<bounds>` are the light-map differences the spike
recorded for it: lava maximum 248/171/20 and mean 1.32/1.52/0.20 (R/G/B), cave
zero.

- `NOIRPX_BENCHMARK=1 swift test -c release --filter LightingBenchmarkTests`,
  run once with the per-sample cluster output of
  `lighting-cave-gpu-timing-bimodality`, shipping list against merged list
  interleaved in one session, 1-minute load recorded: the lava scene GPU
  kernel p50 of the merged list is at most 8.3 ms, and the shipping figure of
  the same session is written next to it in PLAN.md "Lighting pass baseline".
- A test pins the light-map difference of the merged list against per-cell
  lights at no more than `<bounds>` (maximum and mean per channel) on the cave
  and lava scenes.
- CPU and Metal light maps of the merged list differ by at most 2/255 per
  channel; two CPU runs on the same snapshot are byte-identical; a test shows
  the CPU path and the Metal input receive the same reduced list.
- A scene without emitters produces a byte-identical light map and its golden
  digest is unchanged; a lone emitter cell is kept as it is.
- The re-recorded digests of emitter scenes are listed in `## Result` with the
  reason.
- A showcase scenario with a lava pool and a one-cell lava stream (new, or
  `light-through-liquids` extended) renders with
  `.build/release/CaptureComparison --scenario <id> --out .goal/showcase/<id>.mp4`;
  the QA evidence names the MP4 path and PNG frames of the pool and of the
  stream (`--frames` once `showcase-frame-export` has merged; otherwise a
  frame read from the MP4 by the tester). `Tests/ScenarioFingerprints` stay
  unchanged (the merge is presentation only).
- `scripts/checks.sh --full` passes.
