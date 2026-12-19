---
id: liquid-flow-subchunk-resolution
title: Liquid flow field finer than one value per chunk
status: planning
priority: 45
complexity: 8
track: noita
depends: [character-liquid-coupling]
blocked-by: []
areas: [sim-rules, character]
runner: claude
---

## Why

`liquid-chunk-flow-field` stores one mean flow per chunk, so `character-liquid-coupling` pushes an airborne character by the chunk's average even through still water near it; the `liquid-current-carry` showcase shows a drain 50 cells away carrying a hopping player. Noita-like liquids should push the character only where liquid actually moves near its body. Sampling several body cells does not fix this because the body nearly always sits in one chunk.

## Scope

- Give the flow query finer resolution (sub-tiles inside a chunk, or a local window around the queried cell), keeping `SimulationSnapshot.liquidVelocity(at:)` deterministic and independent of worker count.
- Measure the cost against the flow bench budget (`liquid-flow-bench-remeasure`) before choosing a tile size; record the choice in PLAN.md.
- Update the character coupling to the new query result and re-tune the showcase if its numbers move; bump `SaveCodec.rulesVersion` only if saved state changes.
- Out of scope: buoyancy, creatures, gas flow.

## Acceptance

- A test shows a character in still water in a chunk whose other half drains gets no push, while a character beside the moving liquid does.
- Replay gate digests agree between scan and phased workers; the bench shows the cost within the agreed budget.
- The showcase scenario is updated or added to show the local push.

## Result
