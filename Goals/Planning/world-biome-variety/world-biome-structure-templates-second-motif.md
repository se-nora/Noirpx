---
id: world-biome-structure-templates-second-motif
title: Second structure motif per biome and several preferred kinds per band
status: planning
priority: 46
complexity: 6
track: noita
depends: [world-biome-structure-templates]
blocked-by: []
areas: [generation]
runner: claude
group: world-biome-variety
---

## Why

`world-biome-structure-templates` ships one sealed room motif per biome and one
preferred kind per band (`CaveBiomeBand.structureKind`), so two runs through the
same biome show the same room. A second motif per biome and a choice among
kinds per band make rooms differ between seeds within one biome, which is what
the parent's goal text asked for ("1-2 preferred template types per band") and
the first slice left out.

## Scope

- Add a second template per biome to the `CaveStructureKind` table (new cases,
  each with its `CaveStructureTemplate`), 8 more kinds in total. A motif is a
  patterned interior inside the one-cell solid ring, built only from materials
  that exist when the goal is refined, readable as the biome's architecture
  at its size (Mossy Surface: a second root or overgrowth shape such as a
  crystal-capped pair of columns; Collapsed Mine: a collapsed-beam or
  cart-track shape; Coal Works: a machinery-room shape; Flooded Galleries: a
  drain or siphon shape; Frozen Vault: an arch or column row; Fungal Hollow:
  a spore pillar or arch; Ember Shafts: a bridge or forge shape; Crystal Lab:
  a pillar-and-bridge shape). The refinement pass fixes each pattern and
  names it in the table in `docs/interfaces/cave-world-and-cave-run.md`.
- Give each band 1 or 2 preferred kinds. Extend `CaveBiomeBand.structureKind`
  to a small list only if the design needs it; the alternative is a second
  band field or choosing the second kind from the biome in the generator. The
  refinement pass picks the smallest change and records it in PLAN.md.
- The kind choice per structure is a seeded function of the coordinate hash,
  so same seed + size + config gives identical placement. Bands with one kind
  or none behave as before; bands without a kind still cost no hash call.
- Keep the placement rules of the parent (solid rock only, 6 cells from spawn
  and goal, the hazard-free 1-cell margin, no overlap with shafts, tunnels,
  vaults, the spawn template, landing cells or earlier structures, the late
  pass between `sealHazards` and `enforceBorders`).
- Out of scope: open-access rooms (`world-biome-structure-templates-open-access`),
  loot or creatures in rooms, streamed worlds.

## Acceptance

- Each roster biome has two distinct templates in the table, and
  `CaveStructureKind.allCases` holds both for all 8 biomes; a test checks that
  every template is well formed (rectangular, odd width and height, only
  existing materials, at least one non-solid cell, no two kinds sharing a
  template, the existing `testTemplateTableIsWellFormed` rules) and that the two
  templates of a biome differ.
- Over the seeds 42 and 1-8 at roster levels 1-8, each biome places each of its
  kinds in at least one world (a test counts kinds per biome), and a band never
  places a kind its config does not list.
- Same seed + size + config gives bit-identical structure placement and kind
  choice; a different seed changes the kind of at least one band in the matrix.
- Placement rules of the parent hold for every placed structure over the same
  matrix (clearance, solid footprint, disjoint footprints, hazard-free margin),
  and the placed interior cells stay unchanged for 120 ticks.
- Worlds from configs without kinds stay byte-identical to before the goal.
- If the placement moves any generated roster world, `SimulationSnapshot.digestVersion`
  is bumped, the scenario fingerprints and replay goldens are re-recorded, and
  docs and PLAN.md describe the new state; otherwise the pins do not move.
- `swift test --parallel -c release` passes; tests for the new kinds added.

## Result
