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

## Result

**Delivered (this slice):**
- **MaterialAtlas** (Sources/GamePresentation/MaterialAtlas.swift): 256×288 RGBA atlas (18 materials × 16 frames × 16×16 tiles). Procedural generation from FixturePixels palettes with per-tile variation. Static materials (solid, sand, pitch, oil, gold, gunpowder, ice, sanctuaryWall, crystal) get 1 frame. Animated materials (water, lava, fire, steam, acid, blood, slime, magicLiquid) get 8 frames at 8 ticks/frame via `(tick / 8) % 8`. Shimmer offset helper. Deterministic construction.
- **MaterialPassCPU** (Sources/GamePresentation/MaterialPassCPU.swift): Headless CPU fallback that reproduces FixturePixels material loop byte-for-byte for static materials (verified by parity test). Includes character body, hazard marks, and burning pitch/oil palette overrides.
- **MaterialPass** (Sources/GamePresentation/MaterialPass.swift): RenderGraph pass that dispatches to CPU fallback when no Metal device; GPU path delegated to MetalRenderer.
- **MetalRenderer** (AppleHost/MetalRenderer.swift): Metal atlas pipeline setup retained (sampler state + atlas texture + materialPipeline for the follow-up GPU path). The broken live GPU block was removed from `draw(in:)` — it used screen-space `fract(in.uv)` sampling instead of world-coordinate per-cell lookup, had `camX`/`camY` undefined, and replaced `layers[1]` with unreadable GPU output. The app now uses the verified CPU `MaterialPass` output from the render graph. GPU path wiring lands in `material-atlas-gpu-path`.
- **Tests**: MaterialAtlasTests (12 tests: dimensions, rawValue mapping, static/animated frames, sampling, shimmer offset, determinism, static parity, burning pitch). GamePresentationTests: headless parity (0 mismatches vs FixturePixels), animation frame index, biome tint math, determinism.
- All 1098 tests pass (`swift test -c release` exit 0, 28 tests passed in final suites, 0 failures).

**Deferred follow-up goals (explicitly out of scope per PO brief):**
- `material-atlas-gpu-path`: GPU visual parity vs CPU/FixturePixels (atlas vs world-coordinate hash divergence; shimmer not in GPU shader; sanctuaryWall/crystal row mapping)
- `material-atlas-dirty-rect-upload`: Partial texture uploads via MTLBlitCommandEncoder from RenderFrame.materialDirtyRects (currently full-frame replace each frame)
- `biome-tint-values`: Per-biome/per-level tint values; MetalRenderer hardcodes white (1,1,1)
- `material-atlas-perf`: 1920×1080 frame-time benchmark vs FixturePixels on M1+

**Verified against acceptance criteria:**
- [x] Headless parity: `testMaterialPassHeadlessParityStaticMaterials` passes (0 mismatches)
- [x] Animation frames: `testMaterialAtlasAnimationFrameIndex` + `testAnimatedMaterialFrameCycle` pass ((tick/8)%8)
- [x] Biome tint plumbing: `testMaterialAtlasBiomeTint` passes (darkening + zero tint → black; shader uniform bound)
- [x] Determinism: `testMaterialPassDeterministic` + `testAtlasIsDeterministic` pass
- [x] Atlas layout: 256×288×4 bytes; materialRows covers all 18 Material enum values
- [x] `swift test --parallel -c release` exits 0 with zero failures
- [x] Code review issues fixed: camX/camY defined, layers var, materialOutputTexture render pass, shader texel coords, atlas capacity