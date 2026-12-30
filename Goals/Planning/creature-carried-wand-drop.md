---
id: creature-carried-wand-drop
title: Spell-caster creatures drop their carried wand as a pickup
status: planning
priority: 45
complexity: 7
epic: spells-and-wands
depends: [creature-wand-casting-integration]
blocked-by: [nora-decision-caster-wand-drop]
areas: [entities, spells, persistence-core, rendering]
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why
Creature casters carry a wand, but a kill gives the player at most wand parts
(`WandPartDropTable`, merged with `wand-part-loot-drops`). Pickups are saved and rendered
(`pickup-save-state`, merged), so a new drop kind touches the loot table, the run save, the
pickup renderer and the collect path.

## Scope
Written for answers 1a and 2a of the Blocked section (a caster drops its whole wand, not parts;
a pickup with the player already at `maximumWandCount` (8) is refused and the pickup stays on the
ground, like parts at `maxCarriedParts`). Another answer changes the lines that name them.
- The wand drops once, in the carried-flask way (`LootTable.drops(for:carriedFlask:seed:)`): it
  is the creature's own wand with the stats and slot loadout it cast with, loot rolls never add a
  second wand, and the creature's wand field is cleared.
- `LootDrop.wand` case, handled in `LootTable` (drops at LootTable.swift:44, :78-83), the
  `CaveRun` collect switch (~CaveRun.swift:982-993), `RunSaveState.validatePickups` and
  `SaveError.invalidPickup`, `SaveCodec` pickup encode (~:1765-1795) and decode (~:2537) with a new
  kind code, and `RenderPickup` (init switch, glyph, colour).
- Bump `SaveCodec.rulesVersion` (24 at refinement) and re-record goldens that move.
- Add a `WandPartDropTable` entry if the caster kind from `creature-wand-casting-core` needs one.
- Showcase: a scenario where a caster dies, drops a wand, the player collects it, with MP4 evidence.
Out of scope: wand assembly, pickup feedback effects, caster casting behaviour.

## Acceptance
- A test kills a caster in `CaveRun` and asserts exactly one wand pickup appears with the stats
  and slot loadout of the wand it cast with, over a set of loot seeds (no second wand from rolls).
- Two runs of the same seed and inputs give identical `sessionDigest` and pickups for 300 ticks
  through cast, death and pickup.
- The showcase scenario test asserts drop and collection within its time box.
- Collecting adds the wand; at 8 wands collecting is refused and the pickup stays; both tested.
- Save and load round-trips a wand pickup byte-identically; a corrupted wand pickup throws
  `invalidPickup`.
- Every `LootDrop` consumer handles the new case (exhaustive switches compile without defaults).

## Blocked

The idea reserved two decisions for the project owner ("Before Todo the project owner decides",
"the full-inventory behavior chosen by the project owner"); neither PLAN.md nor the code settles
them. Nothing is lost by waiting: `creature-wand-casting-integration` is still in Todo.

1. What does a killed caster drop? (a) its whole wand as one pickup, and no parts from
   `WandPartDropTable` for that kill; (b) only wand parts, as today, and this goal is dropped;
   (c) both the wand and the parts.
2. What happens when the player walks onto a wand pickup while carrying 8 wands
   (`SaveCodec.maximumWandCount`)? (a) refused, the pickup stays on the ground; (b) it swaps
   with the active wand, which drops as a pickup.

The file is written for 1a and 2a.
