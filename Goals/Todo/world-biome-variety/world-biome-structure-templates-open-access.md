---
id: world-biome-structure-templates-open-access
title: Add biome rooms the player can walk into below the galleries
status: todo
priority: 44
complexity: 8
track: noita
depends: [world-biome-structure-templates-streamed, larger-witch-body, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
group: world-biome-variety
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

The existing structures are filled patterns of at most 7 x 5 cells, smaller than the player. Nothing in a biome is
built at a size one can enter. A room per biome gives the galleries places to find and makes a biome recognisable from
inside.

## Scope

- Rooms exist in the streamed world only. They are a new kind of planned room, not an opening cut into
  `CaveStructureKind` templates, which have no empty cells.
- A room hangs below a band's gallery and opens through its ceiling into the gallery floor. Why: every gallery meets
  the guide corridor, so the room is reachable by construction. An opening into an arbitrary cavern cannot be proven
  reachable from one chunk.
- Placement: each gallery is cut into world-aligned tiles of 512 columns. A tile tries up to 8 hashed columns in a
  fixed order (next free salt) and takes the first that fits, or none. The whole room stays inside its tile's columns.
- Size: interior 48 x 18 cells, shell 3 cells thick, ceiling opening 12 columns wide. The opening is at the end of the
  room where the gallery floor is lowest.
- The room's top row is just below the lowest gallery floor row over the opening. A column fits when:
  - the gallery floor differs by at most 2 rows over the opening's columns,
  - the gallery floor over the room's other columns is not lower than over the opening,
  - the room grown by `pocketClearance` is clear of the guide corridor, the border and every other planned room.
  The fall from the gallery floor to the room floor is then at most 23 cells, below
  `PlayerVitals.safeFallCells` (24). If the body or gallery constants differ by then, keep these two rules: the body
  fits with one spare cell on each side, and the fall does no damage.
- A room overwrites caverns inside its outer rectangle. No pocket lies within `pocketClearance` of it, as with
  `StreamedSanctuary.pocketExclusion`. Structures from `world-biome-structure-templates-streamed` and territories
  (`TerritoryGenerator`) treat it as a planned room.
- One authored layout per biome, written as text rows in one table (new file
  `Sources/SimulationCore/World/StreamedBiomeRoom.swift`), mirrored when the opening is on the other end. Shell and
  furniture use only materials that do not act: `solid`, `crystal`, `metal`, `glass`, `sandstone`, `denseRock`,
  `volcanicRock`. Why: they cost nothing per tick and leave the acting-cell budget alone. The shell is diggable, not
  `.sanctuaryWall`.
- Layout themes: Mossy Surface, a sunken shrine; Collapsed Mine, a propped store room; Coal Works, a boiler room;
  Flooded Galleries, a pump room; Frozen Vault, a colonnade; Fungal Hollow, a hollow with thick stalks; Ember Shafts, a
  forge; Crystal Lab, a test chamber. Furniture leaves a walkable path over the full floor for the player's body.
- Rooms are ordinary terrain for creatures: the existing spawn plan may use their floor. It runs on the final terrain.
- `terrainVersion` goes up by one, fingerprints are re-pinned, older streamed saves are refused.
- One time-boxed streamed showcase scenario: the character drops from a gallery into a room, crosses it and levitates
  out. `docs/interfaces/world-streaming.md` gets a section with the layout table, `docs/interfaces/save-format.md` the
  version. PLAN.md, where it calls open-access variants of the sealed structures a follow-up goal, says that walkable
  rooms exist in the streamed world.
- Non-goals: loot, chests or special creatures in rooms, doors, healing or other room effects, rooms off the guide
  corridor or caverns, a second layout per biome (`world-biome-structure-templates-second-motif`), Cave Run.

## Acceptance

Committed tests cover only the five daily seeds (`DailyWorld.seeds`), because generating worlds is slow; trying more
seeds while developing is fine. The daily seeds change every day, so one room per gallery must never be a matter of
luck. A gallery has 32 tiles, so the test asks for at least 8 and may stop counting there. Put the smallest count in
`## Result`. If it is below that, raise the number of columns a tile tries. A seed that fails shows a defect in the
generator or in what the test assumes: fix that, never pin or swap a seed.

- [ ] On every daily seed, every band's gallery has at least 8 rooms, all with that band's biome layout.
- [ ] Every layout is well formed: the stated size, only the listed materials, a 12-column opening, and a path on
  which the player's body fits from below the opening to the far wall, in both mirrorings.
- [ ] For one room per biome, a simulated character walks from the gallery into the opening, lands with no fall
  damage, reaches the far wall and levitates back to the gallery floor on one charge of energy.
- [ ] No room overlaps the corridor, a sanctuary, another planned room or a structure, and no pocket lies within
  `pocketClearance` of a room.
- [ ] `material(at:)` equals `materials(in:)` over rectangles that cut through rooms and chunk edges, and two chunk
  load orders give identical cells.
- [ ] Cells farther than `pocketClearance` from every room are unchanged, except structures that a room displaces.
- [ ] A room that nothing touches is unchanged after 120 ticks. Digging into its shell survives save and restore.
- [ ] The acting-cell budget test and the streaming benchmark stay within their limits.
- [ ] A streamed save with the previous `terrainVersion` is refused with the existing error. Cave Run is unchanged.
- [ ] Stills of all eight rooms are opened and described, and the showcase MP4 is rendered and opened.

## Result
