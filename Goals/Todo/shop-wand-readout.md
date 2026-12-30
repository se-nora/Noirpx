---
id: shop-wand-readout
title: Show a shop wand's stats and spells before buying it
status: todo
priority: 42
complexity: 4
track: noita
depends: [shop-wand-variety, sanctuary-shop-phone-layout]
blocked-by: []
areas: [ui, hud, app-host, input-adapters-ios]
runner: claude
---

## Why

PLAN.md pillar 2: a wand's stats and spells decide how it plays. A shop wand row
reads only "Wand (N slots)" (`SanctuaryPanel.swift`), and so does its
accessibility label. The stats show only after buying, in the wand assembly
panel. Once shop wands differ (`shop-wand-variety`), buying one is a blind draw.

## Scope

- Pointing at a wand row shows that offer's mana, mana regeneration, cast delay,
  recharge, spread and loaded spells, with the assembly panel's names and units.
- Layout is the spec's choice. The shop already reserves a one-line hover label
  (fed by `hoveredMaterialName` today), but five stats and three spell names do
  not fit one line on a narrow portrait screen, so the readout may wrap.
- Touch: iOS HUD actions fire on touch-down
  (`InputMetalView_iOS.touchesBegan`). Assumption (product owner):
  hold-to-inspect. Wand rows buy on lift; holding 0.5 s (the existing long
  press) shows the readout and cancels the purchase. Other rows are unchanged.
  Rejected: tap to select then confirm, which changes how every purchase works.
- Share the stat text with `found-wand-panel`; the goal that lands second reuses
  what the first wrote.
- Non-goals: comparing with the held wand, keyboard-only inspection (the shop's
  keys buy at once), readouts for other offer kinds, prices, offers, and the
  narrow-portrait panel layout (`sanctuary-shop-narrow-portrait`).

## Acceptance

- [ ] Pointing at a wand row shows the listed values of that offer. A test
  matches them for each of the three wands, and again after a reroll.
- [ ] Unaffordable wand rows read out too, and still cannot be bought.
- [ ] The readout clears when the pointer or finger leaves the row, on a page
  change, on purchase and when the panel closes.
- [ ] On touch, lifting before the hold time buys once; holding shows the
  readout and lifting then buys nothing; sliding off the row buys nothing. Tests
  cover all three, and other rows still act on touch-down.
- [ ] The wand row's accessibility label carries the same text.
- [ ] Panel and row rects are identical with and without the readout.
- [ ] `UICatalog` pictures with the longest possible readout cover desktop,
  852x393 and 667x375 paged touch, and 235x511 and 393-wide portrait. Each was
  opened: no value or spell name is cut off, and the readout covers neither the
  inspected row nor the touch controls.
- [ ] Mouse clicks and buy keys behave as before.
- [ ] macOS and iOS builds pass. `## Result` says that touch feel on a device is
  unverified, and why no showcase scenario fits (the sandbox holds no
  sanctuary).

## Result

Written at delivery.
