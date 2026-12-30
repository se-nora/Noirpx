---
id: streamed-creature-packs
title: Spawn streamed creatures in packs of two
status: todo
priority: 42
complexity: 6
epic: creatures
depends: [creature-factions-and-packs, streamed-creature-habitat-gaps]
blocked-by: []
areas: [creature-ai, entities, streaming, worldgen]
runner: claude
refinement-costs: 1.74
refinement-costs-architect: 0.57
refinement-costs-manager: 0.97
refinement-costs-po: 0.20
---

## Why
In the streamed world, hitting a creature never makes a partner turn on you,
because no streamed creature has a pack id. Pack alerts already work in Cave
Run. Serves PLAN.md pillar 3 (Hostile caves).

Streamed spawns have no groups today: each chunk has two independent slots,
each rolling its own kind and site (`StreamedCreatureSpawn.swift`). Tagging
existing spawns would rarely put two of one species within alert range (32
cells), so the pack has to be part of the spawn plan.

## Scope
- In the spawn plan: when slot 0 places a kind that Cave Run allows in packs, a
  filled slot 1 becomes the same kind on a valid site within 32 cells of slot
  0. With no such site, slot 1 keeps its own roll and there is no pack; a slot
  is never emptied by this rule.
- `StreamedCreatures.populate` gives both mates one `packId`. A mate respawned
  while the other is still listed joins the listed mate's pack.
- No save format change: streamed saves hold no creatures and the plan rebuilds
  the pack. Correct the passage in `docs/interfaces/save-format.md` that says
  resumed streamed creatures have no pack.
- Record the rule in PLAN.md and `docs/interfaces/world-streaming.md`.
- One time-boxed showcase scenario.
- Non-goals: packs of three or more, packs across chunks, morale, ranged
  infighting, new species, changing the two slots per chunk or the live cap.

## Acceptance
- For a fixed seed, planned pack mates share a species and lie within 32 cells
  of each other.
- Pack grouping, compared by (chunk, plan index), is equal for two chunk load
  orders. Raw creature ids may differ.
- In a generated streamed run, hitting one mate makes the other chase on the
  next tick; a creature of the same species outside the pack does not react.
- Tests cover one mate killed, evicted, and refused by the live cap: no
  duplicate, no alert outside the pack, and the behaviour is documented.
- The density sweep reports placed counts per kind and band before and after.
  Every kind placed before is still placed, and the floors pinned by
  `streamed-creature-habitat-gaps` still hold.
- Existing streamed save fixtures load unchanged.
- Moved goldens and fingerprints are listed, and the showcase shows the alert.
