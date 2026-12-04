---
id: world-background-rendering
title: Biome-dependent underground background + sky above ground, lit by player light
status: todo
priority: 28
track: noita
depends: [surface-light-penetration-soft-shadows, world-biome-registry, render-graph-infrastructure]
blocked-by: []
areas: [rendering]
group: ""
runner: claude
---

## Why

The world currently renders no background where there is no mass — empty cells are just black. Noita-like presentation needs a visible background layer: biome-themed underground backgrounds (cave walls, stone textures, biome motifs) in subterranean areas, and a sky background (gradient, clouds, distant terrain) above the surface. The player's light (and other lights) should illuminate the background, so the background is not a flat unlit texture but participates in the lighting model. This goal depends on `surface-light-penetration-soft-shadows` because the multiplicative lighting composite and depth-squared penetration must exist first — the background is lit by the same composite, and light penetration into background "material" (cave walls behind empty air) uses the same math. It also needs `world-biome-registry` for biome ambient color/light and motif data, and `render-graph-infrastructure` for the background layer in the render graph.

## Scope

**Render graph integration (per `render-graph-infrastructure`):**
- Add a `background` layer as the first layer in the render graph (below `materials`).
- Background is drawn as a full-screen (or large tiled) textured quad per biome band, with UVs derived from world-space position so it scrolls with camera.

**Underground biome backgrounds:**
- Each biome (from `world-biome-registry`) defines a `backgroundTexture` (procedural or atlas region) and `backgroundParallax` factor (e.g., 0.2–0.5 for depth feel).
- Background only renders where the simulation has *no* solid/liquid material — i.e., empty/fire/steam cells.
- In continuous descent, biome bands stack vertically; the background texture transitions at band boundaries (blend over ~8–16 cells using the biome transition logic from `world-biome-transitions` when available).

**Above-ground sky:**
- Define a "surface level" Y coordinate (configurable, initially the top of the world where `biome-roster-expansion` places the first biome).
- Above surface: render a sky layer — gradient (zenith → horizon colors from biome/registry), optional sun/moon disc, distant cloud/silhouette parallax layers.
- Sky is also lit by the multiplicative composite: ambient + directional (sun) + player/point lights. Night sky darkens with ambient; sun/moon adds directional light.

**Lighting the background:**
- The `surface-light-penetration-soft-shadows` composite is `lit = base.rgb * clamp(ambient + light.rgb, 0, maxBrightness)`.
- For background, `base.rgb` comes from the background texture/sky gradient at that world position.
- Player light (a `RenderLightSource` with `shadowSoftness`) illuminates the background: the light's contribution is added to `light.rgb` at the background's world position, attenuated by distance and the same `1/(1+D²)` penetration where the ray passes through empty cells (depth = 0, so full transmission) but stops at solid cells (opaque wall blocks light to background behind it).
- This means: the cave background behind empty air is lit by the player's light; a solid wall between player and background casts a shadow on the background (soft if `shadowSoftness > 0`).
- The light map computation (`LightingPass.lightMap` and `lightingCompute` kernel) already covers the full viewport; extend it to write into the background layer's light buffer, or reuse the same light texture for background sampling in the fragment shader.

**Data needs from `world-biome-registry`:**
- Per biome: `backgroundTexture` (atlas UV or procedural params), `backgroundParallax`, `skyGradient` (zenith/horizon colors), `sunColor`/`moonColor`, `sunDirection`.
- Surface Y level (could be derived from `world-continuous-descent` or a new constant).

**Out of scope:**
- Procedural background generation (use static atlas textures or simple shader patterns for now; `world-biome-structure-templates` can add motifs later).
- Dynamic time-of-day cycling (static sun/moon per run; follow-up).
- Parallax clouds with independent motion (static or camera-relative only).
- Background particles/weather (fog, rain — follow-up).

## Acceptance

- Underground: in a biome band (e.g., CoalPit), empty cells show the biome's background texture (parallax 0.3), not black. Texture scrolls with camera at parallax rate.
- Above ground (Y < surfaceLevel): sky gradient renders, colors from biome's `skyGradient`. Sun disc visible at `sunDirection`.
- Player light illuminates background: move player with a light source (wand, torch) in a dark cave; the cave background behind empty air brightens per the multiplicative composite. Place a solid wall between player and background; a soft shadow appears on the background (penumbra width ~ `shadowSoftness * distance`).
- Light occlusion works: light does not pass through solid cells to illuminate background behind them (uses same `1/(1+D²)` with material `lightPenetrationDepth` — solids have depth 1–3, so thick wall fully blocks).
- CPU and Metal agree: headless render graph test renders a fixture scene (cave with background, wall, player light) and compares CPU vs Metal background layer output within tolerance.
- Deterministic: same snapshot + camera + light produces byte-identical background layer across runs.
- Frame time impact of background layer + lighting measured and reported (local Mac only).
- `swift test --parallel -c release` passes; macOS app builds and launches, background visible in play.

## Verification

1. **Automated test** (`BackgroundRenderingTests`):
   - Fixture: 64×64 cave snapshot, biome=CoalPit, surfaceLevel=1000, player at (32, 2000) with light radius 20, shadowSoftness=2. Wall of DenseRock at x=20 spanning y=1990..2010.
   - Render headless one frame. Read background layer texture.
   - Assert: background pixels at player light center are brighter than ambient-only (multiplicative composite applied).
   - Assert: background pixels behind wall (x>20) are darker (shadow cast), with penumbra width >0.
   - Assert: sky region (y<1000) shows gradient colors matching biome `skyGradient`.
   - Assert: CPU and Metal background layer pixel buffers match within 1/255 per channel.

2. **Manual check**:
   - Launch macOS app, start run. Descend through biomes: verify background changes per biome, parallax feels correct.
   - Go above surface: verify sky gradient, sun disc.
   - Equip wand/torch in dark cave: verify background lights up, walls cast soft shadows on background.

3. **Performance**: run `HeadlessBenchTests` with background enabled; report frame time delta vs background disabled.