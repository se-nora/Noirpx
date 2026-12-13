---
id: emissive-light-merging
title: Merge connected emitter cells into fewer area lights
status: planning
priority: 35
complexity: 6
track: perf
depends: [emissive-light-merging-spike]
blocked-by: [nora-decision-emissive-merge-visual-tolerance]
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

### Waiting for the project owner

Merging is lossy: it changes the light map, so it changes the picture. Which
change is acceptable is the project owner's call and cannot be derived from
the principles. `emissive-light-merging-spike` produces the evidence (GPU
time, light-map difference and side-by-side pictures per merge variant) and
records it in PLAN.md.

Exact question, to be answered once the spike has merged:

- **M1, merge variant.** Looking at the spike's pictures and its table: which
  variant ships? a) the variant the spike recommends, b) another named variant
  from its table, c) none; the lava scene stays above the lighting target and
  this goal is dropped.

Without an answer the refinement pass leaves this goal blocked; it does not
pick a variant on its own.

### Design once answered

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
`emissive-self-light-readability` (unless the owner's answer picks a variant
that needs it, in which case that goal lands first), kernel changes.

## Acceptance

Holds for whichever variant the owner picks; `<variant>` is that variant and
`<bounds>` are the maximum and mean light-map differences the spike recorded
for it.

- `NOIRPX_BENCHMARK=1 swift test -c release --filter LightingBenchmarkTests`,
  run once with the per-sample cluster output of
  `lighting-cave-gpu-timing-bimodality`, shipping list against merged list
  interleaved in one session, 1-minute load recorded: the lava scene GPU
  kernel p50 of the merged list is at most 8.3 ms, and the shipping figure of
  the same session is written next to it in PLAN.md "Lighting pass baseline".
  If the spike's table shows no variant reaching 8.3 ms, the answer to M1 is
  option c and this goal is dropped instead.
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

## Blocked

Waiting for the project owner, after `emissive-light-merging-spike` has
merged and its pictures exist. Question M1 (the scope section above): which
variant ships, a) the variant the spike recommends, b) another named variant
from its table, or c) none (the lava scene stays above 8.3 ms and this goal is
dropped)? Pick one letter, or name the variant.
