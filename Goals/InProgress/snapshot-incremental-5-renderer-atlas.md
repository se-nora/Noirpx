---
id: snapshot-incremental-5-renderer-atlas
title: MetalRenderer incremental texture atlas
status: inprogress
priority: 14
track: infra
depends: [snapshot-incremental-4-bundle-publication]
blocked-by: []
areas: [renderer]
---

## Why

`MetalRenderer.draw()` calls `FixturePixels.rasterize(snapshot:)` which iterates ALL chunks and rebuilds the full viewport texture every frame. With incremental `SnapshotBundle`, the renderer can maintain a resident texture atlas and upload only dirty chunk rects.

## Scope

**Files modified:**
- `AppleHost/MetalRenderer.swift`
  - Add `private var textureAtlas: MTLTexture?` (viewport-sized, persistent across frames)
  - Add `private var atlasValidKeys: Set<ChunkPosition> = []` tracking which chunks are current in atlas
  - In `draw()`:
    - Get `bundle.snapshot.chunks` (type `IncrementalChunks`)
    - Let `dirtyChunks = Set(bundle.snapshot.chunks.dirty.map { $0.position })`
    - If `textureAtlas == nil` OR `dirtyChunks.count > atlasValidKeys.count / 2` (heuristic: full rebuild if >50% dirty): full rebuild (current path via `FixturePixels.rasterize`)
    - Else: incremental merge
      - For each `chunkSnapshot` in `bundle.snapshot.chunks.dirty`:
        - Rasterize chunk sub-rect via new `FixturePixels.rasterizeChunk(snapshot: chunkSnapshot, viewport: viewport, chunkWorldOrigin: chunkSnapshot.position.cellOrigin())`
        - `textureAtlas.replace(region: chunkRegion, mipmapLevel: 0, withBytes: ..., bytesPerRow: ...)`
      - Update `atlasValidKeys = bundle.snapshot.chunks.fullKeys`
    - Render full-screen quad sampling `textureAtlas` (shader unchanged — samples atlas as viewport texture)
    - Fallback: any error/missing chunk → full rebuild

- `Sources/GamePresentation/FixturePixels.swift`
  - Add `static func rasterizeChunk(snapshot: ChunkSnapshot, viewport: FixtureViewport, chunkWorldOrigin: CellPosition) -> [UInt32]`
  - Input: single `ChunkSnapshot`, `FixtureViewport`, chunk world origin (top-left cell of chunk)
  - Output: `[UInt32]` pixel buffer for chunk bounds (64×64 cells = 64×64 pixels at 1:1)
  - Pure function, no side effects, deterministic (seeded by `snapshot.tick` for shimmer)
  - Reuse existing material→color mapping, shimmer logic

- `Sources/GamePresentation/WorldMap.swift`
  - In `update(snapshot:visibleCells:biomeConfig:spawn:goal:)` (line 123):
    - Use `snapshot.chunk(at:)` for O(1) chunk lookup instead of building `chunkByPosition` dict from full array
    - Merge `snapshot.chunks.dirty` into internal `chunkByPosition` dict
    - Remove keys not in `snapshot.chunks.fullKeys` (stale chunks)
    - Process visible range as before

**Thread safety:** `MetalRenderer` runs on main thread only. `textureAtlas` and `atlasValidKeys` are main-thread confined. `WorldMap` is main-thread (`@Published` in `GameModel`).

**Fallback:** Full rebuild if atlas missing, >50% dirty, or any chunk missing — correctness must not depend on incremental path.

**No new public API** — internal to `MetalRenderer`, `FixturePixels`, `WorldMap`.

## Acceptance

- `MetalRenderer` maintains persistent `textureAtlas` across frames
- Incremental merge path: only dirty chunks re-rasterized and uploaded via `replace(region:)`
- Full rebuild fallback when atlas missing, >50% dirty, or any chunk missing
- Visual output identical to full-rebuild baseline (verified by `CaptureComparison` tool)
- `FixturePixels.rasterizeChunk` produces correct 64×64 pixel buffer for chunk
- `WorldMap` reveals same cells incrementally — no visual difference
- Frame time (P95) not increased vs. full-rebuild baseline; target ≤ 2 ms for `cave_run`
- No regressions in existing tests