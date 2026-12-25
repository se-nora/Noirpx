---
id: perk-effective-recharge-display
title: The inventory wand header shows the effective recharge
status: inprogress
priority: 40
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [hud, ui]
runner: claude
---

## Why
`quickHands` shortens a wand's recharge, but the inventory wand header still prints the base `Recharge` value. The wand strip and the inventory already show the effective mana cost (`manaCostRun` in `Sources/GamePresentation/InGameComponents.swift`), so the recharge should follow the same pattern: the number on screen is the number the cast actually waits.

## Scope
Show the effective recharge in the inventory wand header: `quickHands` gives `t - t/4` ticks instead of the base value, read from the run's perk values the way the effective mana cost is. Without the perk the header draws exactly what it draws today. Out of scope: the cast delay, the wand strip, any new HUD entry, and changes to how the simulation applies recharge.

## Acceptance
- A display-list unit test: with `quickHands` active, the inventory wand header shows `t - t/4` for the wand's base recharge `t`, including a value where `t/4` rounds down.
- A display-list unit test: with no perk active, the header shows the base `Recharge` value, unchanged.
- The effective recharge shown equals the recharge the live `WandController` uses after the pick.
- Existing GamePresentation and HUDRender tests pass unmodified.

## Result

The inventory wand header now shows the effective recharge: with `quickHands`
it prints `t - t/4` through `WandPerkValues.rechargeTicks`, the same call the
live `WandController` waits on; without the perk the text is unchanged.

No showcase scenario: sandbox scenarios and `CaptureComparison` do not draw the
inventory panel, and the simulation is unchanged.

Unverified: a muted launch of the Release app in a real window (denied by
permissions; only the headless app ran), a recharge timed in the running app,
and physical-device behaviour.

The Assemble Wand table and the Edit Wand `RC:` line still show the base value;
`wand-panels-effective-recharge` covers them.
