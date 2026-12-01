---
id: renderer-incremental-merge
title: Renderer incremental texture atlas merge (Metal partial uploads)
status: inprogress
priority: 10
track: infra
depends: [incremental-snapshot-bundle]
blocked-by: []
areas: [renderer]
---

## Why

Fourth slice of `snapshot-incremental-unblock`, runs in parallel with sim-engine goals (different `areas`). `MetalRenderer` currently rebuilds full viewport texture every frame via `FixturePixels.rasterize(snapshot:)`. With `IncrementalSnapshot` in `SnapshotBundle`, the renderer can maintain a resident texture atlas and merge only dirty chunks via partial `replace(region:)` uploads.

## Scope

- `MetalRenderer` adds resident texture atlas: `var chunkTextures: [ChunkPosition: MTLTexture] = [:]`
- On `SnapshotBundle` with `incrementalSnapshot`:
  - For each chunk in `incremental.removed`: delete texture from atlas
  - For each chunk in `incremental.dirty`: rasterize single chunk, `replace(region:)` into atlas texture
  - For chunks in `incremental.allKeys` not in dirty: keep existing atlas texture (no upload)
  - Full viewport composite reads from atlas (unchanged)
- Add `FixturePixels.rasterizeChunk(_ chunk: ChunkSnapshot, viewport: FixtureViewport, frame: UInt64) -> (pixels: [UInt8], rect: CGRect)` for single-chunk rasterize
- Fallback: when `incrementalSnapshot == nil`, full resync from `snapshot` (clear atlas, rebuild all)
- Texture atlas allocation: create 64×64 `MTLTexture` on first encounter of a chunk position

## Acceptance

- `MetalRenderer` maintains texture atlas across frames
- Partial upload: dirty chunks use `replace(region:)` with correct MTLRegion (64×64 texels)
- Removed chunks deleted from atlas (no ghost textures)
- Visual parity: macOS app, 60 s Cave Run — no artifacts vs full-resync baseline
- `SimBenchmark` publish+render P95 ≤ 2 ms (same as before; incremental is optimization)
- Memory: atlas size bounded by `allKeys` (no leak from stale chunks)
- Falls back correctly when `incrementalSnapshot` absent (full resync)