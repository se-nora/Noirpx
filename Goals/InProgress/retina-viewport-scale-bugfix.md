---
id: retina-viewport-scale-bugfix
title: Fix Retina viewport scale — world renders at 2× intended size
status: inprogress
priority: 5
track: infra
depends: []
blocked-by: []
areas: [rendering]
---

## Why

On macOS Retina displays, the world renders at double the intended scale (1018 cells wide instead of 509). The root cause is a mismatch between the material texture size (logical cells) and the Metal viewport size (drawable pixels), combined with hardcoded UVs in the vertex shader.

**Current pipeline:**
1. `FixtureViewport` computes `scale = 2.0` on Retina (drawable pixels = 2× logical cells)
2. Material texture created at logical size: `width: viewport.columns, height: viewport.rows` (509×287)
3. Metal viewport set to drawable size: `viewport.width × viewport.height` (1018×574)
4. Vertex shader UVs hardcoded to 0–2 range (`float2(0,1)`, `float2(2,1)`, `float2(0,-1)`)
5. Fragment shader samples texture with these UVs → UV > 1 clamps to edge → right/bottom half of viewport shows stretched edge pixels

**Result:** Left 509 pixels show compressed world, right 509 pixels show rightmost column stretched → world appears 2× wide. Same vertically.

Input drawing (`InputMetalView`) uses `FixtureViewport.cell(atX:y:)` which correctly accounts for `scale`, so input ↔ render mismatch compounds the bug.

## Scope

**Files to modify:**
- `AppleHost/MetalRenderer.swift`
  - Change material texture creation to drawable pixel size: `width: Int(viewport.width), height: Int(viewport.height)`
  - Update chunk copy logic to scale by `viewport.scale` (or recompute `dstOriginX/Y` using scaled coordinates)
  - Fix vertex shader UVs to 0–1 range (or pass scale uniform and compute in fragment shader)
  - Ensure light texture matches material texture size
- `AppleHost/InputMetalView_macOS.swift` / `InputMetalView_iOS.swift`
  - Verify `cell(atX:y:)` uses drawable pixels (already passes `drawableSize.width/height`) — should be correct once render matches

**Alternative fix (simpler, less memory):** Keep texture at logical size, fix shader UV mapping by passing `textureSize`/`viewportSize` uniforms and computing correct UVs in fragment shader (like `materialFragment` does at line 584).

## Acceptance

- On Retina Mac (or Simulator with 2× scale): world renders at exactly 509 cells wide (long edge), matching `FixtureViewport.longEdgeCells`
- Input drawing (paint/dig) aligns with rendered cells — no offset between cursor and affected cell
- Non-Retina (1×) continues to work identically
- No performance regression (texture memory 4× on Retina is acceptable: 1018×574×4 ≈ 2.3 MB vs 0.6 MB)
- Existing tests pass: `FixtureViewportTests`, `CaptureComparison` (uses 200 cells, not 509), `RenderFrameBuilderTests`

## Verification

Manual:
1. Launch Release build on Retina Mac
2. Verify visible world width ≈ 509 cells (count chunks or use debug overlay)
3. Paint/dig — cursor cell matches rendered cell

Automated:
- Add test: `FixtureViewport` with drawable 1018×574 → `columns=509, rows=287, scale=2.0`
- Add test: `MetalRenderer` material texture size equals `Int(viewport.width) × Int(viewport.height)`