---
id: creature-corpse-loot-carry
title: Corpses, loot tables, and carried wands
status: inprogress
priority: 42
complexity: 8
runner: claude
track: noita
depends: [creature-species-framework, creature-attack-archetypes, gold-pickups, wand-stats, flasks]
blocked-by: []
areas: [entities]
---

## Why
Noirpx creatures vanish into blood and five gold cells. Noita leaves physical corpses, varied loot, and humanoid enemies that carry and use wands and flasks, which ties combat to the material and wand systems.

## Scope
Add a corpse entity or cell footprint that settles, can burn or be destroyed, and emits species-specific blood/gibs. Add per-species loot tables for gold, flasks, and wands. Humanoid species carry a wand or flask, use it through the existing attack path, and drop it on death for the player to pick up. Keep drops deterministic and capped.

## Acceptance
- Corpses settle on terrain, burn, and leave a visible remains footprint; blood/gib output is species-specific. - Loot tables produce deterministic gold, flask, or wand drops and never duplicate a carried item. - A wand-carrying creature casts through its carried wand and drops it on death; the player can pick it up. - Same seed and inputs replay identically; drop counts respect caps.

## Result
First slice delivered: corpses, remains materials, loot tables, gold and flask
pickups, and carried flasks. Carried wands are not part of this slice; they
continue in creature-carried-wand-drop.

- Materials: corpse (18), bone (19) and ash (20). Corpse settles like sand,
  ignites from fire, lava or gunpowder, burns to ash with fire above it,
  dissolves in acid and is destroyed by explosions; bone and ash do not burn.
- Each species defines its death fluid, blood/corpse/bone cell counts, loot
  table and optional carried flask. Remains are ordinary cells (at most 24 per
  death) written as tick+1 paint commands at the old blood site.
- LootTable rolls drops from a per-death SplitMix64 seed (run seed, creature
  id, death tick), at most 4 per death. A carried flask drops exactly once and
  removes flask entries from the roll.
- PickupEntity (gold, flask) lives only in the CaveRun session: it falls,
  expires after 1800 ticks, is collected on contact (gold to runGold, flask
  fills to capacity and loses the rest), is capped at 24 live pickups with the
  oldest evicted, and is cleared in the sanctuary. SaveCodec.rulesVersion is 17.
- Rendering: palettes and lighting depths for the new materials (in main's
  0xAABBGGRR byte order), RenderFrame pickups with glyphs on the CPU and
  creature passes, and death-fluid particle colors.
- Showcase: corpse-burn-loot. A crawler dies to a firebolt at tick 71, its
  corpse rests at 72, ash and fire coexist at ticks 115-152, and the player
  collects the gold at 166.
- Docs: PLAN.md (remains-as-cells decision, caps, truncation), INTERFACES.md,
  materials-reactions.md, cave-world-and-cave-run.md, save-format.md,
  snapshots-digest.md.
- Checks: checks.sh --quick passes (2088 XCTest passed, 36 skipped; iOS
  Simulator build; replay gate 5/5; simcore-layout). Golden
  CaveRunTests/testPhasedReplayCrossSeed_256x128 is re-pinned, with workers
  1, 2 and 4 agreeing.

Unverified: how remains and pickups look in the live app (the visual check is
recorded UNVERIFIED: no creature could be found and killed in the dark
headless view); the showcase MP4 has not been viewed by a person; the Metal
GPU path matching the CPU rasterizer for the new materials and pickups;
AppleHostTests after the rebase; dropping remains past the 148-command cap on
mass-death ticks (covered only by the 24-cell catalog invariant); the slow
tier and full gate; iPhone performance. Pickups are lost on save and load, as
designed for this slice (follow-up pickup-save-state).
