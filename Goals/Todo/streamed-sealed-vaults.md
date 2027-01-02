---
id: streamed-sealed-vaults
title: Sealed reward vaults in the Streamed Run
status: todo
priority: 44
complexity: 5
epic: world
depends: [world-biome-structure-templates-streamed, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
refinement-costs: 6.61
refinement-costs-architect: 2.36
refinement-costs-manager: 3.47
refinement-costs-po: 0.78
---

## Why

PLAN.md pillar 4 (descent and run structure). Cave Run buries up to ten sealed
vaults of gold or magic liquid per level (`VaultGenerator`, called only from
`CaveWorldGenerator`). The Streamed Run, which is to become the default run, has
none, so it lacks this reward for digging away from the path.
`vault-spell-glyph` lists vaults in the Streamed Run as out of scope, and no other
open goal adds them.

Streamed vaults hold gold only, unlike Cave Run's: magic liquid turns the rock
around it into sand, water and so on and is used up after 8 turns
(`MagicLiquidBehavior`), so no rock shell keeps it sealed. Changing that is
separate work (`cave-run-magic-liquid-vaults-stay-sealed`).

## Scope

- A new file `Sources/SimulationCore/World/StreamedVault.swift` places vaults from
  the world seed and the position alone, on the 128 x 128 tiles of
  `world-biome-structure-templates-streamed`.
- A hash of seed and tile, with its own next free salt, first decides the tile's
  role: one tile in four is a vault tile, the others are structure tiles.
  Structure placement skips vault tiles. A rejected vault tile stays empty. This
  way a tile never holds both, and neither count depends on where the other fails
  to fit. Structure fingerprints and any affected showcase are recorded again.
- One tile in four is one candidate per 65,536 cells, close to Cave Run's ten
  vaults in 1024 x 512.
- A vault is a cavity 3 or 5 cells wide and 3 or 5 high, as in Cave Run, filled
  with gold inside a one-cell rock ring.
- A candidate is accepted only if, in the terrain before structures and vaults:
  - the ring and a one-cell margin around it are all `.solid`. This keeps vaults
    off paths, caverns and pockets, and leaves two rock cells, so the gold magnet
    cannot reach through the wall,
  - ring and margin stay inside the tile and clear of the world border and of
    every planned room (start and sanctuary rooms included),
  - the ring is more than 16 cells from the spawn room,
  - if `world-surface-opening` has landed, ring and margin are below the surface.
  A vault may lie right beside a path and may cross a chunk border.
- `material(at:)` and `materials(in:)` both apply the vaults. Test whether the
  candidate touches the asked rectangle before computing terrain for it.
- `StreamedWorldContentBudgetTests` counts vault gold separately with factor 1:
  enclosed gold acts but does not spread. If a band exceeds its limit, make one
  tile in eight a vault tile. Do not raise the limit or change the pocket
  thresholds.
- `terrainVersion` goes up by one from its value on `main`, and the affected
  fingerprints are recorded again. Neither `SaveCodec.rulesVersion` nor
  `SimulationSnapshot.digestVersion` moves.
- One time-boxed streamed showcase scenario: beside the corridor or a gallery the
  character opens a vault with an existing spell and collects gold. Find its fixed
  seed and start by searching with the placement function. A `bomb` can destroy
  gold, so open the shell from the path side.
- `docs/interfaces/world-streaming.md` describes the layer,
  `docs/interfaces/save-format.md` the version.

Out of scope: magic liquid, glyphs, wands, parts or chests in vaults; healing
ichor (`player-healing-sources`); new structure kinds; any change to Cave Run
worlds, including its magic liquid vaults.

## Acceptance

Committed tests use only the five daily seeds (`DailyWorld.seeds`), apart from
tests that compare stored output. A seed that fails shows a defect: fix it, never
pin or swap a seed.

- [ ] On every daily seed each of the eight depth bands holds at least 32 vaults,
      counted through the placement function over tiles spread across the band;
      the test may stop at 32. One development run over the same five seeds,
      without the early stop, finds at least 64 in every band; otherwise give each
      tile more hashed tries. The smallest full count is in `## Result`.
- [ ] The structure goal's minimum of 10 structures per band still holds on every
      daily seed.
- [ ] Every vault counted above keeps the acceptance rules as generated: ring and
      margin all rock, interior all gold, no overlap with a planned room, a path,
      a structure or (if it has landed) the surface.
- [ ] `material(at:)` equals `materials(in:)` over rectangles that cut through
      vaults, tile edges and chunk edges.
- [ ] The chunks around a vault that crosses a chunk border are identical when
      loaded in two different orders.
- [ ] A vault with only rock within 8 cells of its ring is unchanged after 120
      simulated ticks, with one worker and with several, and the digests agree.
- [ ] Cells outside vaults equal the terrain without vaults, except where a
      structure stood in a tile that is now a vault tile. The creature spawn plan
      of the sampled chunks is unchanged.
- [ ] Touching the gold of an opened vault raises `runGold` by one per cell.
      Through the intact shell nothing is collected, also with the gold magnet's
      doubled reach.
- [ ] After a vault is opened and partly emptied, save and restore give the same
      cells. A save with the previous `terrainVersion` is refused with the
      existing error.
- [ ] The acting-cell budget test passes for all eight bands with vaults counted,
      and the streaming benchmark stays within its budgets.
- [ ] Cave Run goldens, fingerprints and saves do not change.
- [ ] A test proves that the showcase opens a shell cell and raises `runGold`
      within its time box. The MP4 is rendered, opened and described.

## Result

Written at delivery.
