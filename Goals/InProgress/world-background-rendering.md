---
id: world-background-rendering
title: Biome-dependent world-locked underground background + multi-layer parallax sky above ground, lit by player light
status: inprogress
priority: 28
track: noita
depends: [surface-light-penetration-soft-shadows, world-biome-registry, render-graph-infrastructure]
blocked-by: []
areas: [rendering]
group: ""
runner: claude
---

## Why

The world currently renders no background where there is no mass; empty cells are just black. Noita-like presentation needs a visible background layer: biome-themed underground backgrounds (cave walls, stone textures, biome motifs) in subterranean areas, and a layered parallax sky/landscape above the surface (gradient, sun/moon, clouds, distant mountains and hills moving at different rates). Underground, the background is part of the world: it is fixed in world space and scrolls 1:1 with the camera, like the material it sits behind. Above ground, the layers are distant scenery and scroll slower than the camera to give depth.

The player's light (and other lights) should illuminate the underground background, so it is not a flat unlit texture but participates in the lighting model. This goal depends on `surface-light-penetration-soft-shadows` because the multiplicative lighting composite and depth-squared penetration must exist first. The underground background is lit by the same composite, and light penetration into background "material" (cave walls behind empty air) uses the same math. It also needs `world-biome-registry` for biome ambient color/light, sky and layer data, and `render-graph-infrastructure` for the background layers in the render graph.

## Scope

**Render graph integration (per `render-graph-infrastructure`):**
- Add background layers as the first layers in the render graph (below `materials`), in this order, back to front:
  1. `skyBackdrop` (gradient, sun/moon disc)
  2. `skyParallax[0..N]` (clouds, mountains, hills; far to near)
  3. `undergroundBackground`
- Each layer is drawn as a full-screen (or large tiled) textured quad. UVs for `undergroundBackground` derive from world-space position (see below); UVs for `skyParallax` layers derive from camera position scaled by the layer's parallax factor.

**Underground biome backgrounds (NOT parallax):**
- Each biome (from `world-biome-registry`) defines a `backgroundTexture` (procedural or atlas region). There is no `backgroundParallax` field underground.
- The texture is sampled by absolute world position (`uv = worldPos / textureWorldSize`, tiled), so it moves exactly 1:1 with the camera and stays fixed relative to the terrain. This guarantees that light, shadows and material edges line up with the background without drift.
- Background only renders where the simulation has *no* solid/liquid material, i.e. empty/fire/steam cells.
- In continuous descent, biome bands stack vertically; the background texture transitions at band boundaries (blend over ~8–16 cells using the biome transition logic from `world-biome-transitions` when available).

**Above-ground sky (multi-layer parallax):**
- Define a "surface level" Y coordinate (configurable, initially the top of the world where `biome-roster-expansion` places the first biome). Y increases downward, so "above ground" means Y < surfaceLevel.
- Above the surface, empty cells render the sky stack instead of the underground background. The boundary at `surfaceLevel` is a hard edge, or a short blend (≤4 cells) if the hard edge looks wrong in play.
- **Layer stack** (back to front), each with its own parallax factor:
  - `skyBackdrop`: gradient (zenith → horizon colors from biome/registry) plus optional sun/moon disc. Effectively infinite distance: parallax factor 0 (fixed to screen), except the sun/moon disc, which may have a tiny factor (e.g. 0.02) for subtle drift.
  - `skyParallax` layers: an ordered list from the registry, e.g.
    - far clouds (factor ~0.05)
    - distant mountains (factor ~0.10)
    - mid mountains (factor ~0.20)
    - near clouds (factor ~0.25)
    - hills/treeline silhouette (factor ~0.40)
  - Each layer definition: `texture` (atlas region or simple shader pattern, horizontally tileable), `parallaxX`, `parallaxY` (vertical factor, typically ≤ parallaxX), `horizonOffset` (Y offset from `surfaceLevel` at which the layer's base sits), `tint`/`opacity`, and `atmosphericFade` (how strongly it blends toward the horizon color; farther layers are hazier).
  - Layer count is data-driven (registry), with at least 3 mountain/hill layers and 1–2 cloud layers in the default surface biome.
- **Parallax math:** for layer `i` the sampled position is `samplePos = cameraPos * parallax_i + screenOffset`, so a layer with factor 0.2 scrolls at 20% of camera speed. Layers are anchored to the horizon at `surfaceLevel + horizonOffset_i`; as the camera descends, they scroll up and out of view at their own rates. Layers are opaque-over-transparent (alpha-blended) so nearer layers occlude farther ones.
- Layers must not be visible where a solid/liquid material cell exists; materials always draw on top.

**Lighting the background:**
- The `surface-light-penetration-soft-shadows` composite is `lit = base.rgb * clamp(ambient + light.rgb, 0, maxBrightness)`.
- **Underground background:** `base.rgb` comes from the background texture at the cell's world position. The player light (a `RenderLightSource` with `shadowSoftness`) illuminates it: the light's contribution is added to `light.rgb` at that world position, attenuated by distance and the same `1/(1+D²)` penetration, where the ray passes through empty cells (depth = 0, full transmission) but stops at solid cells (an opaque wall blocks light to the background behind it). A cave background behind empty air is lit by the player's light; a solid wall between player and background casts a shadow on the background (soft if `shadowSoftness > 0`).
- **Sky/parallax layers:** these are conceptually distant and have no consistent world position, so they are lit by ambient + directional (sun/moon) only. Point lights (player, wand, torch) do not contribute to them. Night sky darkens with ambient; the sun/moon adds directional light. Per-layer `atmosphericFade` is applied after lighting.
- The light map computation (`LightingPass.lightMap` and `lightingCompute` kernel) already covers the full viewport; reuse the same light texture for underground background sampling in the fragment shader. Sky layers skip the point-light term.

**Data needs from `world-biome-registry`:**
- Per biome: `backgroundTexture` (atlas UV or procedural params) for underground; `skyGradient` (zenith/horizon colors), `sunColor`/`moonColor`, `sunDirection`, and `skyLayers` (ordered list with texture, `parallaxX`, `parallaxY`, `horizonOffset`, `tint`, `opacity`, `atmosphericFade`).
- Surface Y level (could be derived from `world-continuous-descent` or a new constant).

**Out of scope:**
- Procedural background generation (use static atlas textures or simple shader patterns for now; `world-biome-structure-templates` can add motifs later).
- Dynamic time-of-day cycling (static sun/moon per run; follow-up).
- Time-based motion of sky layers (e.g. clouds drifting independently of the camera); layers move only as a function of camera position in this goal.
- Point-light illumination of sky layers.
- Parallax underground backgrounds (underground is intentionally world-locked).
- Background particles/weather (fog, rain; follow-up).

## Acceptance

- Underground: in a biome band (e.g., CoalPit), empty cells show the biome's background texture, not black. The texture is world-locked: moving the camera by Δ pixels shifts the background by exactly Δ pixels (no parallax), and it stays aligned with terrain features.
- Above ground (Y < surfaceLevel): the sky renders as a layered stack: gradient backdrop with sun disc at `sunDirection`, plus at least 3 mountain/hill layers and 1 cloud layer, with colors from the biome's `skyGradient` and `skyLayers`.
- Parallax: moving the camera horizontally by Δ shifts each sky layer by `Δ * parallaxX_i` (±1 px), so nearer layers visibly move faster than farther ones. Vertical movement uses `parallaxY_i` similarly.
- Layer ordering and occlusion: nearer layers draw over farther ones; materials draw over all background layers; sky layers do not appear underground.
- Player light illuminates the underground background: move the player with a light source (wand, torch) in a dark cave; the cave background behind empty air brightens per the multiplicative composite. Place a solid wall between player and background; a soft shadow appears on the background (penumbra width ~ `shadowSoftness * distance`).
- Light occlusion works: light does not pass through solid cells to illuminate the background behind them (uses the same `1/(1+D²)` with material `lightPenetrationDepth`; solids have depth 1–3, so a thick wall fully blocks).
- Sky layers are unaffected by the player light (ambient + directional only) and darken correctly at night ambient.
- CPU and Metal agree: headless render graph test renders a fixture scene (cave with background, wall, player light, sky stack) and compares CPU vs Metal output for each background layer within tolerance.
- Deterministic: same snapshot + camera + light produces byte-identical background layer output across runs.
- Frame time impact of background layers + lighting measured and reported (local Mac only).
- `swift test --parallel -c release` passes; macOS app builds and launches, background visible in play.

## Verification

1. **Automated test** (`BackgroundRenderingTests`):
   - Fixture: 64×64 cave snapshot, biome=CoalPit, surfaceLevel=1000, player at (32, 2000) with light radius 20, shadowSoftness=2. Wall of DenseRock at x=20 spanning y=1990..2010.
   - Render headless one frame. Read each background layer texture.
   - Assert: underground background pixels at player light center are brighter than ambient-only (multiplicative composite applied).
   - Assert: underground background pixels behind the wall (x>20) are darker (shadow cast), with penumbra width >0.
   - Assert: sky region (y<1000) shows gradient colors matching biome `skyGradient`, with each configured `skyLayers` entry present.
   - **World-lock test:** render underground with the camera at x=0 and x=Δ; assert the background shifts by exactly Δ pixels (cross-correlation peak at Δ).
   - **Parallax test:** render the sky at the surface with the camera at x=0 and x=Δ; for each sky layer assert the shift equals `Δ * parallaxX_i` within 1 px, and that shifts are strictly ordered far < near.
   - **Lighting-isolation test:** add a point light near the horizon; assert sky layer pixels are unchanged by it, while the underground background is affected.
   - Assert: CPU and Metal background layer pixel buffers match within 1/255 per channel.

2. **Manual check**:
   - Launch macOS app, start run. Descend through biomes: verify the underground background changes per biome and stays locked to the terrain (no sliding relative to walls).
   - Go above surface: verify sky gradient, sun disc, and that mountains/hills/clouds move at visibly different rates as you walk; verify layers scroll away smoothly as you descend.
   - Equip wand/torch in dark cave: verify the background lights up and walls cast soft shadows on it.

3. **Performance**: run `HeadlessBenchTests` with background enabled; report frame time delta vs background disabled, with sky layers broken out separately from the underground background.

## Result

Slice 1 delivered: empty cells in Cave Run and Streamed Run show a world-locked, textured, biome-themed underground background (8 styles, one per roster biome; streamed runs switch style at band boundaries), lit by the existing lit composite with no new light math. Same colour per world cell on every path (scenario capture, RenderGraph/FixturePixels, chunk atlas, Metal). No biome keeps the legacy colour byte for byte. SimulationCore only gains `bandBoundaryDepth` visibility; no digest/save/replay change; no existing scenario fingerprint moved. Showcase scenario `streamed-lit-background` added (time-boxed, tested). Not delivered here: sky gradient, sun, parallax mountains/clouds, surface opening and biome blending; they are the follow-ups `world-background-biome-blend` (Todo), `world-surface-opening` and `world-sky-parallax-stack` (Planning).

Checks: review APPROVE; tester PASS (BackgroundPattern 11, BackgroundBiomeSource 9, RenderFrameBuilderBackground 8, BackgroundComposition 6, StreamedLitBackground 3, ScenarioCaptureLighting 7; `scripts/checks.sh --quick` exit 0, 4137 passed, warning gate PASS); QA ACCEPT WITH LIMITS; PO ACCEPT. Visual check PASS (streamed galleries bands 0, 2, 4, 6 and cave run; showcase MP4 and stills reviewed).

Unverified dimensions:
- World-lock is proven by tests (`testBackgroundIsWorldLockedWhenTheCameraMoves`), not by a screenshot pair: the cave before/after capture did not move the camera.
- Metal vs CPU compared only at full ambient (the CPU light layer has no residency mask); the hosted MetalRendererTests 22/22 run predates a later crash fix, so the delivery checks are the evidence of record.
- Only 5 of the 8 biome backgrounds were captured on screen; the rest and cave levels beyond 1 are covered by mapping tests only.
- Texture is readable mainly inside the light cone; readability at underground ambient was not judged in play.
- Streamed `.columns` `rasterizeChunk` costs 2.04-2.08x of `.none` per chunk (over the self-set 2x gate; 1.3x on the full viewport pass, drawProxy not slower); accepted, recorded in PLAN.md. Local Mac numbers are noisy; no iPhone numbers.
- Fire and steam cells keep the flat legacy colour and band edges are hard (both in `world-background-biome-blend`).
- The showcase has a 30-tick still tail after the last measured event.
