---
id: streamed-sealed-vaults
title: Sealed reward vaults in the Streamed Run
status: planning
priority: 44
complexity: 5
track: noita
depends: [world-biome-structure-templates-streamed]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why

PLAN.md pillar 4 (descent and run structure). Cave Run buries up to ten sealed
vaults of gold or magic liquid per level (`VaultGenerator`, called only from
`CaveWorldGenerator`). The Streamed Run, which is to become the default run, has
none, so it lacks this reward for digging away from the path.
`vault-spell-glyph` lists vaults in the Streamed Run as out of scope, and no other
open goal adds them.

## Scope

- Place vaults from the world seed and the position alone, with the tile placement
  that `world-biome-structure-templates-streamed` builds. A tile holds a structure
  or a vault, never both.
- A vault is a small cavity of gold or magic liquid inside a closed rock shell, in
  the sizes Cave Run uses. State the density and how it was chosen.
- Vaults keep clear of the start, the sanctuary rooms, every other planned room,
  the carved paths and the open surface.
- Magic liquid can act every tick: count the vault cells in
  `StreamedWorldContentBudgetTests`.
- `terrainVersion` goes up by one, so an older streamed save is refused with the
  existing error.

Out of scope: glyphs, wands, parts or chests in vaults; healing ichor
(`player-healing-sources`); new structure kinds; any change to Cave Run worlds.

## Acceptance

- On each of the five daily seeds every depth band has vaults, counted through the
  placement function without generating the whole world. The smallest count is in
  `## Result`.
- A generated vault's shell is closed on every side, and none overlaps a room, a
  path, a structure or the surface.
- The same seed gives the same cells for any chunk load order and worker count,
  including a vault that crosses a chunk border.
- Gold dug out of a vault raises the run's gold like other gold.
- After a vault is opened, a save and load keeps it open. A save with the previous
  terrain version is refused.
- Cave Run worlds are byte-identical to before.
- A time-boxed streamed showcase scenario opens a vault beside a path; a test proves
  it happens within the time box.
