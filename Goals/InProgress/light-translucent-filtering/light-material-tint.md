---
id: light-material-tint
title: Light takes on the colour of the translucent material it passes through
status: inprogress
priority: 30
complexity: 5
track: noita
depends: [surface-light-penetration-soft-shadows]
blocked-by: []
areas: [rendering, renderer]
group: light-translucent-filtering
runner: claude
---

## Why

Light that enters water, lava, or any other translucent material is only dimmed,
never coloured, so a pool lights its sand floor the same hue as open air. This
serves the PLAN.md pillars "Living material world" and "Readable, atmospheric
presentation": a player can tell what a light has passed through.

## Scope

Beer-Lambert colour filtering on top of the depth falloff delivered by
`surface-light-penetration-soft-shadows`. Read that goal's merged code and
`## Result` first; names and numbers below describe its branch.

- A presentation-only table in `GamePresentation` (for example
  `MaterialOptics.swift`), an exhaustive switch over `Material`, holds each
  material's optical data: the penetration depth (moved here from
  `LightingPass.lightPenetrationDepth`) and a per-cell RGB transmission `T`.
- Store absorption `σ = -ln T` per channel. Along each light ray accumulate
  `τ += pathLengthInCell × σ` in the walk that accumulates `D`, and transmit
  `1 / (1 + D²) × exp(-τ)` per channel. The soft-shadow disc averages the RGB
  results. The existing early-out stays on `D`.
- `T` is hue only: the least-absorbed channel of every material is exactly 1,
  so dimming stays solely in `D` and is not counted twice.
- Per-cell `T` (R, G, B). Water is fixed by the acceptance; the others are
  starting values that may be tuned within the acceptance:

  | Material | T per cell |
  | --- | --- |
  | water | 0.981, 0.989, 1.000 |
  | ice | 0.990, 0.996, 1.000 |
  | crystal | 1.000, 0.980, 0.995 |
  | steam | 0.990, 0.990, 1.000 |
  | acid | 0.980, 1.000, 0.980 |
  | slime | 0.982, 1.000, 0.982 |
  | magicLiquid | 1.000, 0.980, 1.000 |
  | oil | 1.000, 0.990, 0.980 |
  | blood | 1.000, 0.900, 0.900 |
  | lava | 1.000, 0.850, 0.750 |
  | every other material | 1, 1, 1 |

  Steam keeps its clear penetration depth (no dimming) and gets only the tint.
  Blood and lava absorb more per cell because light reaches only a few cells
  into them.
- CPU (`LightingPass.lightMap`) and Metal (`LightingShaderSource`) share the
  math and constants. The per-texel mask carries depth and absorption (today a
  single-channel `r32Float` texture uploaded by `AppleHost/MetalRenderer.swift`).
- Update the lighting notes and lighting baseline in `PLAN.md`.

Deliberate differences from the original idea in `light-translucent-filtering`:

- No `opacity_factor` or `scatter_factor`: the per-material depth table already
  gives each material its own falloff (water falls off more slowly than rock).
  Scattering is not delivered; a straight ray cannot model it.
- No glass, fog, or diamond: these materials do not exist. Steam stands in for
  fog or gas. Adding materials is out of scope.
- No dependency on `material-property-catalog`: that catalog is simulation data
  in `SimulationCore`, and optical values are presentation-only.
- The water targets are restated so that they are consistent with one another
  (under 2% change at one cell; about 0.75, 0.85, 1.0 at 15 cells).

Out of scope: refraction, reflection, new light types, bloom, and any change to
`SimulationCore`, saves, replays, or the digest.

## Acceptance

Tests live in `Tests/GamePresentationTests/LightTranslucentFilteringTests.swift`.

- White light over a path of 1.0 water cell: the colour filter is at least 0.98
  in every channel.
- Over a path of 15.0 water cells the filtered light has R/B = 0.75 ± 0.03 and
  G/B = 0.85 ± 0.03, and B equals the unfiltered `1 / (1 + D²)` value within
  1e-4.
- A table test covers every `Material` case: `0 < T <= 1`, the largest channel
  of `T` is exactly 1, empty, fire, and the non-translucent materials are
  `(1, 1, 1)`, and every material in the table above other than blood and lava
  has all channels at or above 0.98. Lava light is ordered R > G > B and water
  light B > G > R after passing through them.
- The ray walk, mask builder, and shader contain no per-material optical
  constant or material check; all of it comes from the optics table.
- A scene without tinted materials produces a CPU light map byte-identical to
  the one before this change. Existing lighting tests pass; any expectation
  changed because its scene contains a tinted material is listed with the
  reason.
- On a fixture with a water pool, a lava block, white and coloured lights, and
  soft and hard shadows, CPU and Metal light maps differ by at most 2/255 per
  channel. Two CPU runs on the same snapshot, camera, and lights are
  byte-identical.
- `NOIRPX_BENCHMARK=1 swift test -c release --scratch-path .build --filter LightingBenchmarkTests`
  is run before and after on the same machine. The GPU kernel p50 of the cave
  scene and of the lava scene each rise by at most 25%; both results are
  recorded in `PLAN.md`. The lava scene was already over the 16.67 ms frame
  budget when measured, and this goal records that rather than fixing it.

  Ruling (PO, 2026-12-08): The GPU kernel p50 limit is met for lava (+0.0%
  median, 15.55 ms) and NOT met for the cave (+26.3% median of five consecutive
  p50s; base spread 14.0%, so the median rule decides; lowest-to-lowest +13.3%,
  interleaved +9.4%). The branch runs 5.35-12.36 ms against a 4.72-5.38 ms
  base, on a loaded Mac (1-min load 10-65). These readings fall in the known
  ~6 / ~11 ms cave clustering (`lighting-cave-gpu-timing-bimodality`). The
  three-run cap is used up and two other mask layouts were measured and
  rejected (PLAN.md). The goal is delivered with the cave GPU-cost criterion
  UNVERIFIED. It is gated again by `lighting-tint-cave-regate`. Local Mac
  numbers only, not iPhone evidence.

- A headless capture of a sand-floored water pool under a white light shows the
  submerged sand shifted toward blue compared with dry sand.
- `scripts/checks.sh <worktree> --quick` passes, and the macOS app builds and
  launches.

## Result

Delivered: light reaching a surface is tinted by the translucent material it
passes through (`GamePresentation/MaterialOptics`, CPU and Metal), with the
`light-through-liquids` showcase scenario. Presentation only.

Changed test expectations:

- The four golden light-map digests (`LightingMetalTests`) moved because each
  scene holds tinting material: fixture `eced3b8a` to `f358e462` and seeded
  `79b36759` to `efb3b5e3` (water pool, ice column); cave `0e653d9b` to
  `ce910c53` (ice, slime, acid, oil, blood, magic liquid); lava `e8085a29` to
  `a190ad2a` (the cave's materials plus lava).
- `LightingTests`: steam still does not dim but now tints red behind the block;
  the water-cell expectation keeps blue unabsorbed.
- The untinted scene digest is unchanged (`fa2981dc...a28`).

Measured:

- CPU lit render, shift `s` = 0, T_stable = 0: submerged over dry B/R gain
  1.0989 (raw gain the same; bar 1.08), `build/launch/headless-lit.png`.
- App (Metal): sand B/R 0.497 submerged, 0.467 dry (x1.064, direction only; the
  boxes are different cells and include pillar shadow). Captures
  `build/launch/tint-headless/list/tint-before.png` (tick 8) and
  `tint-after.png` (tick 120) are both this branch, not before and after the
  change.
- CPU against Metal on the tinted fixture: at most 1/255 per channel.
- By eye the submerged sand reads darker olive-brown, not clearly bluer. In the
  app the lava glow hides any lava tint; that rests on the CPU tests. The
  in-app box saved as `lava_surface` is the sand receiver under the lava.
- Showcase video: `.goal/showcase/light-through-liquids.mp4` (ambient 0.5).

Unverified:

- Cave GPU cost (ruling below).
- All benchmarks predate the rebase onto newer `main`, which changed only
  optics table entries (corpse, bone, ash at T = 1) and the scenario catalog.
  CPU light map p50 rose 45% (lava) and 14% (cave) on a loaded Mac; not gated.
- Whether a player can see the tint, in the app or in the video.
- Anything on an iPhone.

Follow-ups: `lighting-tint-cave-regate`, `scenario-capture-lighting`,
`light-tint-perceptibility`.

Ruling (PO, 2026-12-08): The GPU kernel p50 limit is met for lava (+0.0%
median, 15.55 ms) and NOT met for the cave (+26.3% median of five consecutive
p50s; base spread 14.0%, so the median rule decides; lowest-to-lowest +13.3%,
interleaved +9.4%). The branch runs 5.35-12.36 ms against a 4.72-5.38 ms base,
on a loaded Mac (1-min load 10-65). These readings fall in the known
~6 / ~11 ms cave clustering (`lighting-cave-gpu-timing-bimodality`). The
three-run cap is used up and two other mask layouts were measured and rejected
(PLAN.md). The goal is delivered with the cave GPU-cost criterion UNVERIFIED.
It is gated again by `lighting-tint-cave-regate`. Local Mac numbers only, not
iPhone evidence.
