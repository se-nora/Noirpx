---
id: perk-visual-evidence-route
title: A picture of a run with spellEfficiency and quickHands active
status: inprogress
priority: 41
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [hud, ui, tooling]
runner: claude
---

## Why
The effective spell cost on the wand strip and the inventory has no picture: no UI catalog entry and no headless state has `spellEfficiency` active, so its only evidence is a unit test (`StandardHUDTests.testManaCostTextShowsTheEffectiveCost`). A reviewer cannot see that the HUD shows the cost the cast spends.

## Scope
Add a committed headless route in `scripts/headless-states/` or a `HUDRender` catalog entry (`Sources/HUDRender/UICatalog.swift`) that shows a run with `spellEfficiency` and `quickHands` active, with the effective cost (12 mp) visible on the wand strip and in the inventory. Follow AGENTS.md "Knowing what is on screen": a route plus a line in `docs/game-states.md`; a catalog entry follows the UI screen catalog rule. Out of scope: new perk rules, HUD layout changes, and the effective recharge display (Todo `perk-effective-recharge-display`).

## Acceptance
- The route (`scripts/noirpx-headless goto <state>`) or the catalog entry renders a PNG whose wand strip and inventory show 12 mp for a spell whose base cost differs, with both perks active.
- `docs/game-states.md` lists the route, or the catalog test covers the entry.
- A catalog or route render without the perks is unchanged from today.
- Existing HUDRender tests pass unmodified.

## Result
