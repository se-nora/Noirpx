---
id: frost-step-perk
title: A perk that freezes water under the player's feet
status: planning
priority: 53
track: noita
depends: [material-thermal-model]
blocked-by: []
areas: [sim-rules, player, sandbox-scenarios]
runner: claude
complexity: 4
---

## Why

Every current perk is an immunity, a stat, an economy bonus or crafting access.
None changes how the world reacts to the player, which is where Noita-like perks
create new routes and tactics (PLAN.md, Player survival kit).

## Scope

- One new perk: water directly under or just ahead of the walking player freezes
  into ice that can be stood on, so pools can be crossed without swimming.
- The ice then follows the ordinary ice rules (melting, digging).
- Fixed reach and a per-tick cap on frozen cells.
- The new `PerkType` case goes at the end, because saves encode perks by index.

Out of scope: freezing lava, blood or other liquids; freezing creatures; damage
or resistance changes; other new perks.

Open for refinement:
- reach and thickness;
- behaviour while the player is already under water (they must not be sealed in);
- how it meets the thermal model's melting;
- perk name and offer weight.

## Acceptance

- [ ] With the perk, a headless walk across a water pool ends on the other side
      without the player entering the water.
- [ ] Without the perk, the same input behaves as before.
- [ ] A player who is already submerged is not enclosed in ice and can still get
      out.
- [ ] No more than the cap of cells freezes per tick, and two identical runs give
      the same digest.
- [ ] The perk appears in offers with its name and description, and survives save
      and load; `rulesVersion` is bumped.
- [ ] A showcase scenario shows the crossing; its fingerprint is committed.
