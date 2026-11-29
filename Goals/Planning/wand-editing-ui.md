---
id: wand-editing-ui
title: Drag-and-drop wand spell arrangement in sanctuary
status: planning
priority: 15
track: noita
depends: []
blocked-by: []
areas: [ui]
---

## Why

Sanctuary crafting gating exists (`CraftingGating.isAllowedInSanctuary`) but no drag-and-drop UI to arrange spells in wand slots, add/remove spells, or see capacity/mana stats. Without UI, spellcraft is unplayable. Pure UI work (no sim conflict), unblocks player expression, makes spell-modifier-effects testable by humans.

## Scope

- Sanctuary scene wand grid with:
  - Drag-and-drop spell icons between wand slots
  - Add spell from inventory to empty slot
  - Remove spell from slot (back to inventory or discard)
  - Slot validation: capacity limit, spell type compatibility
  - Real-time display of wand stats: capacity, cast delay, recharge, mana max/regen, spread
- Integration with existing `Wand`, `WandController`, `SanctuaryShopInventory`
- Touch and mouse input support (iOS + macOS)
- Visual feedback: valid/invalid drop targets, mana cost preview

Out of scope: spell crafting grid (already exists), wand purchasing, per-run spell unlocks.

## Acceptance

- [ ] Player can move spell between slots and save wand
- [ ] Invalid arrangements rejected (capacity exceeded, incompatible types)
- [ ] Wand stats update live during editing
- [ ] Works on macOS (mouse) and iOS (touch)
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds