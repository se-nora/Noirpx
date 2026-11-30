---
id: material-tile-atlas
title: Material tile atlas + animated materials + biome tinting
status: inprogress
priority: 10
track: noita
depends: [render-graph-infrastructure]
blocked-by: []
areas: [rendering]
group: rendering-pipeline-foundation
---

## Why

The current `FixturePixels` uses per-pixel palette hashing (4 colors per material) for variation. This works for static materials but cannot express animated materials (flowing water, bubbling lava, flickering fire) or biome-specific tinting (darker caves, fungal glow, icy palettes). A GPU tile atlas enables frame-animated materials and efficient biome tinting via shader uniforms.

## Scope

- Create GPU tile atlas (single 2D texture, 16×16 tiles, 16×16 frames per animated material):
  - Static materials: solid, sand, pitch, oil, gold, gunpowder, ice, sanctuaryWall, crystal — 1 frame each
  - Animated materials (8-frame loop at 8 ticks/frame): water, lava, fire, steam, acid, blood, slime, magicLiquid
  - Atlas layout: rows = materials, columns = animation frames
- `MaterialPass` in render graph:
  - Vertex shader: full-screen quad with UV = world position / 16
  - Fragment shader: `tile = atlas.sample(uv + frameOffset)`, where `frameOffset = (tick / 8) % 8` for animated materials
  - Biome tinting: uniform `vec3 biomeTint` per chunk region (or per material via palette index), multiplied in shader
- Dirty rect upload: `RenderFrame.materialDirtyRects` → partial texture updates via `MTLBlitCommandEncoder`
- CPU fallback: headless `MaterialPass` samples atlas on CPU (deterministic, matches GPU)

Out of scope: Asset pipeline (atlas generated procedurally at startup), specific biome tint values, post-process effects.

## Acceptance

- `MaterialPass` produces visually identical output to current `FixturePixels` material loop for static materials (headless parity test)
- Animated materials cycle through 8 frames at 8 ticks/frame (water flows, lava bubbles, fire flickers, steam rises)
- Biome tint applied: different levels show distinct palette shifts (e.g., deeper = darker/bluer)
- Dirty rect uploads: only changed chunks re-uploaded; full-frame upload fallback works
- Performance: frame time ≤ current `FixturePixels.rasterize` material loop on M1+ at 1920×1080
- Headless test validates:
  - Atlas tile coordinates correct for each material
  - Animation frame index = `(tick / 8) % 8` for animated materials
  - Biome tint uniform affects output predictably
  - Deterministic: same seed + tick → same pixels
- `swift test --parallel -c release` passes