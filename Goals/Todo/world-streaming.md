---
id: world-streaming
title: Noita-scale streamed world with on-demand chunks
status: todo
priority: 21
complexity: 10
track: noita
depends: [snapshot-incremental-unblock, sim-dirty-rects, biome-descent]
blocked-by: []
areas: [sim-engine, worldgen]
---

## Why
Noita's base map is 35,840 × 24,576 cells (about 880 million) and its main world including sky and hell is 35,840 × 73,728, generated and loaded in 512 × 512 chunks with only about a dozen resident at once. Cave Run is a fully materialized 256 × 128 world (32,768 cells), less than one viewport, so every level is a room rather than a place. Raising the resident world alone cannot close a 26,880x area gap.

## Scope
Replace full-world materialization with camera-driven chunk generation and residency for a no longer rectangular-bounded run targeting at least 16,384 × 32,768 cells (about 61% of Noita's base-map area) for the first slice, with the PO allowed to narrow the dimensions if the first slice does not fit the budget. Generate 512 × 512 world-generation chunks deterministically from the run seed and chunk coordinates, independent of visit order, and store simulation in the existing 64 × 64 chunks. Keep resident memory bounded (declare a generation-chunk and cell ceiling), unload distant chunks, regenerate unmodified chunks identically on return, and persist only player-modified chunks. Prioritize generation and simulation by camera distance. Keep the fixed tick, seeded reproducibility, and immutable snapshots.

## Acceptance
- A run can descend and travel horizontally across at least 16,384 × 32,768 cells without materializing the whole world. - Generating a chunk directly equals generating it after neighbors, after an unload, and after a reload; player modifications survive unload/reload. - Resident memory stays under the declared ceiling during a long descent benchmark, and p95 tick stays within the 8 ms budget. - A deterministic replay test crosses several generation chunks and produces the same digest. - Screenshots show terrain several screens beyond the old world edge. - MARKETING_VERSION minor bump.
