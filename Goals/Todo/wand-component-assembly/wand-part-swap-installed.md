---
id: wand-part-swap-installed
title: Swap one installed wand part in the sanctuary and get the old one back
status: todo
priority: 45
complexity: 6
track: noita
depends: [wand-sanctuary-assemble-ui, wand-part-save-codec]
blocked-by: []
areas: [spell-system, ui]
group: wand-component-assembly
runner: claude
---

## Why

`wand-sanctuary-assemble-ui` builds a whole wand from three carried parts and
spends them. A player cannot change one part of an assembled wand: the other two
would have to be found again, and the replaced part is gone.

## Scope

- In the sanctuary assembly panel, an assembled wand shows its installed core,
  grip and emitter, and any one of them can be exchanged for a carried part of
  the same type.
- The replaced part goes back to the carried parts.
- The record of installed parts is the one `wand-part-save-codec` saves.
- A wand with no recorded parts (starting, looted or shop-bought) still needs all
  three parts to assemble.
- Out of scope: swapping outside the sanctuary, choosing which wand is changed.

## Acceptance

- Exchanging one installed part changes the wand's stats as
  `WandComposer.composeWand` gives for the new set, and the replaced part is in
  the carried parts afterwards, identical to when it was installed.
- The same holds after a save and load.
- If the old wand's spells would not fit, the exchange is refused and nothing
  changes.
- A wand with no recorded parts offers no single-part exchange.
