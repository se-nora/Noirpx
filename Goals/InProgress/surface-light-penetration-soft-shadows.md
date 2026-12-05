---
id: surface-light-penetration-soft-shadows
title: Multiplicative surface lighting, depth-squared penetration, soft shadows
status: inprogress
priority: 20
complexity: 8
track: noita
depends: []
blocked-by: []
areas: [rendering]
group: ""
runner: claude
---

## Why

Lighting currently reads as a glowing volume instead of light falling on the
world. The composite shader (`fragmentMain` in `AppleHost/MetalRenderer.swift`)
computes `base * ambient + light`: the light map is *added* on top of the
scene, so empty air around a light glows on its own and a white light washes
whatever it touches toward white instead of revealing its color.

Light also stops at the first solid cell (`rayTransmission` in
`Sources/GamePresentation/LightingPass.swift` returns 0 when it meets an
opacity-1 cell, and the Metal `lightingCompute` kernel mirrors it), so only
the exposed surface is lit and every shadow edge is a hard binary cut along
a single ray.

The target look: light *brightens* what it falls on, the lit color is the
material's own color (tinted by the light's color), light bleeds a short,
physically plausible distance into materials, and shadows have soft
penumbrae whose softness can be tuned.

## Scope

1. **Brighten, don't add.** The composite becomes multiplicative:
   `lit = base.rgb * clamp(ambient + light.rgb, 0, maxBrightness)` with
   `maxBrightness = 1` by default, so a full-intensity white light shows a
   material at its unlit-full base color and never pushes it toward white;
   colored light tints by multiplication. Empty air/background is lit only
   as much as its own base color allows, which removes the volumetric glow.
   Apply the same composite in the Metal fragment shader, the CPU fallback
   path, and the headless `RenderGraph` composite so all three agree. Keep
   ambient at 0.15 and keep the loading-screen draw (ambient = 1, black light
   texture) rendering unchanged.
2. **Depth-squared penetration into materials.** Replace the per-cell opacity
   product along a light ray with an in-material depth model:
   - Each material gets a presentation-only `lightPenetrationDepth` (cells)
     next to the existing `materialOpacity` table — small for solids (order of
     1–3 cells), larger for liquids, and transparent (no attenuation) for
     empty/fire/steam. Exact values are the implementer's tuning choice;
     record them in the table with a one-line rationale.
   - Along the ray from the light to the sample, accumulate the effective
     depth `D = Σ (pathLengthInCell / lightPenetrationDepth(material))`,
     including the sample cell itself, so a lit wall's exposed surface and
     the first cells inside it receive light.
   - Transmission is `1 / (1 + D²)` (inverse-square in depth), with an
     early-out cutoff once transmission falls below the existing 0.001
     threshold.
3. **Soft shadows with a smoothness parameter.** Add
   `shadowSoftness: Float` (cells; `0` = today's single-ray hard shadow) to
   `RenderLightSource` and the packed `GPULight`, with a sensible non-zero
   default applied where lights are built (`RenderFrameBuilder`,
   `LightingPass.fixtureLightSources`, player light). The light is treated
   as a disc of that radius: transmission is the average over a small fixed,
   deterministic set of ray origins across the disc (no random jitter, no
   frame-dependent noise), so penumbra width grows with softness and with
   distance from the occluder. The sample count is a single named constant
   shared by CPU and Metal.
4. Keep CPU (`LightingPass.lightMap`) and Metal (`lightingCompute`) on the
   same math — same penetration table, same `1/(1+D²)` curve, same softness
   sample pattern — and keep the existing radius plateau + smoothstep tail
   falloff unchanged.
5. Update `PLAN.md` lighting notes if they describe the additive composite
   or hard occlusion as current design.

Out of scope: bloom, HDR tone mapping, normal/specular lighting, shadow
maps, new light types, and moving the opacity/penetration mask off the CPU.

## Acceptance

- A full-intensity white light on a colored material yields that material's
  base color (± rounding), never white; a red light on a white material
  yields red; empty cells next to a light are not brighter than their base
  color would allow (no volumetric halo).
- Light reaches past a solid surface: the exposed cell and the cells behind
  it receive light following `1/(1 + D²)`; transmission at in-material depth
  `d` decreases monotonically and matches the curve within tolerance; a thick
  wall still fully shadows the far side.
- Liquids attenuate less per cell than solids; empty/fire/steam do not
  attenuate.
- `shadowSoftness = 0` reproduces a single-ray shadow edge; increasing
  softness widens the penumbra monotonically; samples fully inside the
  umbra stay at 0 contribution and samples with an unobstructed view of the
  whole disc stay at full contribution.
- Deterministic: the same lights + snapshot produce byte-identical CPU light
  maps across runs.
- CPU and Metal agree on a shared fixture scene (wall, liquid pool, colored
  and white lights, soft and hard shadows) within a small per-channel
  tolerance, verified by a test or a recorded capture comparison.
- Focused `LightingTests` cover each bullet above; `swift test --parallel -c
  release` passes; the macOS app builds and launches, and a capture of a
  lit cave shows surface brightening, wall penetration, and soft shadow
  edges.
- Frame time of the lighting pass is reported before and after on the local
  Mac (local measurement only); if softness sampling makes it noticeably
  slower, the sample-count constant is tuned and the tradeoff recorded.

## Result

Lighting multiplies the base colour (`base * clamp(ambient + light, 0, 1)`) on
the Metal, CPU and headless composite paths. Light soaks into materials with
transmission `1/(1+D²)` from a per-material penetration depth. Shadows are soft:
4 fixed rays over a disc, default softness 1.5. CPU and Metal share packing,
constants and mask; the parity tests compile the shipping shader source (maximum
difference 1/255).

Performance (local loaded Mac, 509x318, Release; details in PLAN.md "Lighting
pass baseline"): GPU kernel cave 0.85 -> 5.06 ms, dense lava scene 10.96 ->
23.33 ms. The 4 ms / 2x threshold stays exceeded after reducing 8 -> 4 rays; the
lava scene is over the 16.67 ms frame budget. Accepted as a recorded tradeoff;
follow-up `lighting-tile-light-culling`.

Unverified:

- No world frame seen in the running app (UI scripting denied). The in-app
  shader, lit frame and HUD blend are covered only by the offscreen
  `AppleHostTests/MetalRendererTests` (Debug and Release).
- The Release app, built from the final branch on current `main`, was launched
  to the title screen only (clean log, no renderer or shader error); no run was
  started in it.
- Soft shadow edges were seen only in a synthetic CPU-rendered scene, not in a
  cave capture. All captures use the CPU path.
- `HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes` exceeded its
  45 s CPU-time limit on a loaded machine, before and after this change
  (`fire-oil-watchdog-baseline`).
- Test-time limits (no test over 3 s, suite within 60 s) could not be measured
  on a loaded machine. `RenderGraph.executeHeadless` now builds the CPU light
  map with 4-ray soft shadows (cave CPU light map 102 -> 376 ms), so RenderGraph
  tests that call it are probably slower because of this change, not only
  because of load: `testShimmerAtTickBoundary` 2.0 s before, 5.0 and 8.3 s after.
- The full `swift test --parallel -c release` suite last ran before the rebase
  onto `main` (c3bcdb90); on the final tree only the lighting suites, the
  Release build and `AppleHostTests/MetalRendererTests` ran. The delivery
  merge's full checks are the first full run on the final tree.
- iPhone and iOS Simulator, including GPU lighting cost (the 5.06 ms cave
  kernel time is a local Mac figure), and the owner's judgement of the look:
  how dark the cave now reads, and whether the default 1.5-cell softness reads
  as soft (penumbra 13 cells hard vs 14 at softness 2)
  (`emissive-self-light-readability`).
