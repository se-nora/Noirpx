---
id: sanctuary-gameplay
title: Sanctuary safe zone with shop, wand editing, perk selection, and healing
status: planning
priority: 17
track: noita
depends: [sanctuary, sanctuary-run-save, sanctuary-gameplay-space, wand-editing-ui, perks, gold-pickups, flasks, levitation-flasks, world-continuous-descent]
areas: [app-host, ui, sim-rules, worldgen, persistence-core]
---

## Why

PLAN.md pillar 4 lists "Safe zone and shop" and "Perks" as missing. `sanctuary` (p50, done) added the sanctuary wall material and room generation, `wand-editing-ui` (p15, done) added the crafting grid, `perks` (p55, done) added perk data, but the actual sanctuary gameplay loop — entering the safe zone, full heal, shop with wands/flasks/perks for gold, wand editing, perk selection, and descending to the next biome — is not wired together. The sanctuary is the pacing anchor of every Noita run.

## Scope

- **Sanctuary state machine** (in `GameModel` / `ContinuousRun`):
  - `.approaching` (player near sanctuary bottom) → `.inSanctuary` (camera locked, world paused)
  - `.shopping` (shop UI open) → `.editing` (wand crafting UI) → `.perks` (perk selection UI)
  - `.descending` (player presses "Descend") → world resumes, next biome generates
- **Full heal**: On `.inSanctuary` entry → `health-damage-system.heal(.player, maxHealth)`, all statuses cleared
- **Shop** (new `SanctuaryShop`):
  - 3 random wands (from `wand-part-types-and-stats`, `wand-part-loot-drops`), priced 50–200 gold
  - 2 random flasks (from `flasks`), priced 30–100 gold, pre-filled with biome-appropriate liquid
  - 3 random perks (from `perks`), priced 100–300 gold
  - Purchase: gold deducted, item added to inventory/wand slots/flask slots/perk slots
  - Reroll: 10 gold (once per sanctuary)
  - Stealing: not in MVP (requires `creature-factions-and-packs`)
- **Wand editing** (reuses `wand-editing-ui`):
  - Open from shop or pause menu in sanctuary
  - Grid: 5×8 slots, drag spells from inventory to wand, rearrange, see stats (`wand-stats`)
  - Spell modifiers combine per `spell-modifier-payloads` / `spell-modifier-effects`
  - Save: wand serialized to `WandEntity` in player inventory
- **Perk selection** (reuses `perks`):
  - 3 perk cards displayed (from `PerkGenerator.offer(seed, biomeIndex, depth)`)
  - Pick one → added to `PlayerState.perks`, effects applied (health, resistances, abilities)
  - Perk effects: `FireImmunity`, `ExplosionImmunity`, `GoldMagnet`, `Levitation`, `ExtraMaxHealth`, etc.
- **HUD & UI** (extends `GameUI.standard`):
  - Sanctuary overlay: heal animation, gold counter, shop/perks/edit buttons
  - Shop grid: item sprite, name, price, description, buy button
  - Perk cards: large art, name, description, pick button
  - Wand editor: same as `wand-editing-ui` but with sanctuary background
- **Persistence** (integrates `sanctuary-run-save`, `save-load-runs`):
  - Save at sanctuary: full run state + shop inventory (for reroll consistency)
  - Load: restore to sanctuary with same shop offers

## Acceptance

- Player reaches sanctuary bottom → screen transitions, full heal plays, all statuses cleared
- Shop shows 3 wands, 2 flasks, 3 perks with prices; gold updates on purchase
- Wand editing opens, shows current wand + inventory, drag-and-drop works, stats update live
- Perk selection shows 3 cards, picking one applies effect (e.g., FireImmunity → lava no longer burns)
- "Descend" button → next biome generates, player spawns at top, world resumes
- Save in sanctuary → quit → load → same sanctuary, same shop, same gold, same perks
- Deterministic: same run seed + same biome index → identical shop offers, perk cards
- Sandbox scenario `SanctuaryGameplay` — scripted sanctuary visit with purchase, edit, perk pick in 1000 ticks