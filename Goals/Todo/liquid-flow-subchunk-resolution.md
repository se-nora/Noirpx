---
id: liquid-flow-subchunk-resolution
title: Store the liquid flow per small tile, not per chunk
status: todo
priority: 45
complexity: 8
epic: materials
depends: [character-liquid-coupling, phased-benchmark-ab-comparison, beacon-run-removal]
blocked-by: []
areas: [sim-rules, character, persistence-core]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

A drain 50 cells away carries a hopping player through still water, because the
flow field holds one mean per 64 x 64 chunk. The `liquid-current-carry` showcase
shows it. A current should push a body only where the liquid near it moves
(PLAN.md pillar 1, living material world).

## Scope

Rule:
- The field holds one mean per square tile inside a chunk. The mean keeps its
  definition: over the liquid cells that moved this tick, with the same clamp.
  Each move counts for the tile of its destination cell.
- A tile without a move has no entry, and its flow is zero.
- `SimulationSnapshot.liquidVelocity(at:)` keeps its signature and answers from
  the tile of the queried cell. `FixtureCharacter` still samples its body centre
  cell and keeps its drag formula.
- The tile edge is one named constant that divides the chunk edge. Nothing
  outside the core depends on its value.

Tile edge, chosen by measurement before the rest is finished:
- Try 8 cells, then 16. Build both, and compare each with the merge base through
  `scripts/compare-simbenchmark.py --mode phased` (from
  `phased-benchmark-ab-comparison`).
- Take the first edge whose candidate/base instruction ratio is at most 1.02 on
  every row. The script's own 1.01 verdict does not decide here, because this
  change buys something. Run an undecidable row again once; if it stays
  undecidable it counts as over the limit.
- If neither edge passes, ship 16 and file a goal in area `perf` that names the
  rows over the limit.
- Record the edge and the figures in PLAN.md, "The chunk flow field is saved and
  hashed", and the P50 rows as information only.

Code:
- Recording: `ChunkFlowRecorder`, `PhasedWorker.recordFlow(from:to:)` and
  `flowSums`, the merge and publish in `Simulation`. Workers sum integers per
  tile, so the result does not depend on the worker count. No allocation per
  tick after warm-up.
- Entries are sorted by (tileY, tileX) in world tile coordinates. Evicting a
  chunk drops all of its tiles.
- Rename in one cutover, with no old name left: `ChunkFlowVelocity`,
  `chunkFlows`, `ChunkFlowRecorder`, `invalidChunkFlow` and the matching codec,
  test and document names say tile instead of chunk.
- Saves: an entry's position becomes a tile position. Cave Run limits the count
  to the tiles of its world. The streamed run requires each tile's chunk to be
  resident and limits the count to tiles per chunk times resident chunks.
- Versions: bump `SimulationSnapshot.digestVersion`,
  `SaveCodec.runFormatVersion`, `StreamedRunCodec.formatVersion` and
  `SaveCodec.rulesVersion` (the character moves differently). The older
  `formatVersion`, `v3FormatVersion` and `v4FormatVersion` stay: those headers
  carry the digest version, which already rejects old files. No migration.

Showcase: lay out `liquid-current-carry` again. The player hops beside the drain
and is carried towards it. Its summary and `durationRationale` name the new
measured ticks.

Ruled out: a value per cell (about 32 KB per chunk, saved and hashed) and a
window around the queried cell (needs every move of the tick stored).

Out of scope: buoyancy, creatures, gas flow, what counts as a move, and the size
of the push.

## Acceptance

- [ ] In one chunk whose right part drains, a character hopping in the still left
      part never moves sideways. The same character beside the drain moves
      towards it.
- [ ] Two tiles of one chunk with opposite flow answer with opposite signs, and a
      tile without a move answers zero. A move across a tile border counts only
      for the destination tile. Negative streamed coordinates find the right
      tile.
- [ ] The published field is identical at 1, 2, 4 and 8 workers on every tick of
      the existing `PhasedScheduleTests` flow test, and scan and phased digests
      agree wherever they agree today.
- [ ] Save and restore mid-flow continues with identical digests in Cave Run and
      in a streamed run. Out-of-order, duplicate, out-of-world, non-resident and
      over-limit entries are rejected with a named error.
- [ ] Evicting a streamed chunk removes all of its tiles and no others.
- [ ] `## Result` holds the comparison table for every edge tried, the chosen
      edge and why. The allocation tests of the tick still pass.
- [ ] `liquid-current-carry` passes its test inside its time box, and the same
      layout without water never moves the player sideways.
- [ ] Moved fingerprints and goldens are recorded again with the reason.
- [ ] A search for the old names finds only history. `liquid-flow-velocity.md`,
      `save-format.md`, `snapshots-digest.md` and `character.md` in
      `docs/interfaces/`, and PLAN.md, describe the tiles.

## Result
