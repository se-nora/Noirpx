---
id: world-biome-structure-templates-streamed
title: Place biome structures in the streamed world
status: todo
priority: 43
complexity: 7
track: noita
depends: [world-biome-structure-templates, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
group: world-biome-variety
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

The eight biome structures (`CaveStructureKind`) exist only in Cave Run. The streamed world, which is to become the
default run, has none, so its rock looks the same everywhere inside a biome. This goal puts the existing structures
into the streamed world and builds the placement that later structure goals reuse.

## Scope

- A new file `Sources/SimulationCore/World/StreamedStructure.swift` holds a small value type (kind and outer
  `CellRect`) and the placement. `CaveStructure` stays as it is: it stores flat grid keys, which do not fit streamed
  coordinates.
- The world is cut into world-aligned tiles of 128 x 128 cells. Each tile has at most one structure. Its centre is
  hashed from the world seed and the tile with the next free salt (27 today; 1-26 are taken). The centre is inset so
  the footprint and its one-cell margin stay inside the tile. Why: a tile needs no knowledge of its neighbours, so
  structures never overlap and load order cannot matter.
- The kind is the structure kind of the band that owns the centre cell (`band(at:)`, roster level `band + 1`).
- A candidate is accepted only if, in the terrain before structures:
  - every footprint cell (the template and its one-cell solid ring) is `.solid`,
  - no cell of the one-cell margin around the footprint holds a pocket material (empty is allowed),
  - footprint and margin are clear of the world border and of every planned room (`sanctuaries` and any other room
    the generator plans by then).
  A rejected candidate leaves the tile empty.
- `StreamedWorldGenerator.material(at:)` and `materials(in:)` both apply the structures on top of the terrain. Test
  whether a tile's candidate touches the asked rectangle before computing any terrain for it.
- Acting-cell budget: `StreamedWorldContentBudgetTests` multiplies a band's acting cells by a growth factor for
  spreading pockets. Structure cells are sealed in rock, so the test counts them separately, with factor 1. If a band
  then exceeds its limit, use tiles of 256 x 256 cells instead.
- `terrainVersion` goes up by one from its value on `main`, and the generator fingerprints are re-pinned. Older
  streamed saves are refused with the existing error. Neither `SaveCodec.rulesVersion` nor
  `SimulationSnapshot.digestVersion` moves: only generated streamed content changes.
- One time-boxed streamed showcase scenario: the character blasts the rock beside the guide corridor or a gallery with
  `bomb` and uncovers a structure. A test proves that a structure is uncovered inside the time box.
- `docs/interfaces/world-streaming.md` describes the layer and its priority, `docs/interfaces/save-format.md` the
  version.
- Non-goals: new structure kinds, structures one can walk into (`world-biome-structure-templates-open-access`), loot
  or creatures in structures, any Cave Run change.

## Acceptance

Committed tests cover only the five daily seeds (`DailyWorld.seeds`), because generating worlds is slow; trying more
seeds while developing is fine. The daily seeds change every day, so one structure per band must never be a matter of
luck. A band has 4,096 tiles, so the test asks for at least 10 and may stop counting there. Put the smallest count in
`## Result`. If it is below that, give each tile more hashed tries. A seed that fails shows a defect in the generator
or in what the test assumes: fix that, never pin or swap a seed.

- [ ] On every daily seed, each of the eight bands holds at least 10 structures of its biome's kind, and no
  structure's kind differs from that of the band at its centre.
- [ ] Every placed structure keeps the acceptance rules above. No two footprints overlap.
- [ ] `material(at:)` equals `materials(in:)` over rectangles that cut through structures, tile edges and chunk edges.
- [ ] The chunks around a structure that spans a chunk border are identical when loaded in two different orders.
- [ ] A structure that nothing touches is unchanged after 120 simulated ticks, with one worker and with several, and
  the digests agree.
- [ ] After a structure is partly dug out, save and restore give the same cells, dug and undug.
- [ ] Cells outside structure footprints equal the terrain before structures, and the creature spawn plan of the
  sampled chunks is unchanged.
- [ ] The acting-cell budget test passes for all eight bands with structures counted.
- [ ] A streamed save with the previous `terrainVersion` is refused with the existing error. Cave Run goldens,
  fingerprints and saves do not change.
- [ ] The streaming benchmark stays within its budgets.
- [ ] The showcase MP4 is rendered, opened and described.

## Result
