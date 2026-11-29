---
id: wand-editing-ui
title: Drag-and-drop wand spell arrangement in sanctuary
status: inprogress
priority: 15
track: noita
depends: []
blocked-by: []
areas: [host]
---

## Why

Sanctuary crafting gating exists (`CraftingGating.isAllowedInSanctuary`) but no drag-and-drop UI to arrange spells in wand slots, add/remove spells, or see capacity/mana stats. Without UI, spellcraft is unplayable. Pure UI work (no sim conflict), unblocks player expression, makes spell-modifier-effects testable by humans. Serves Spellcraft pillar (PLAN.md #2).

## Scope

### What changes
- New `WandEditLayout.swift` in `GamePresentation/` — pure Int display list for sanctuary wand grid (mirrors `CraftingLayout.swift` pattern).
- New hit regions + `DisplayActionTag` cases for wand slot drag source/drop target, remove spell, commit/discard edit.
- Extend `HUDLayout.sanctuaryShopUI` to embed wand edit grid when `GameModel.isSanctuaryWandEditAllowed`.
- Wire `GameModel` actions: `moveWandSpell(from:to:)`, `removeWandSpell(at:)`, `commitWandEdit()`, `discardWandEdit()` → core commands on simulation worker.
- Real-time wand stats panel: capacity, cast delay, recharge time, mana max/regen, spread (read from `Wand` struct).
- Slot validation: capacity limit (max 8), no duplicate spells (optional), visual red/green drop targets.
- Touch (iOS) + mouse (macOS) drag-and-drop via existing hit-test pipeline (`DisplayList.hitTest`).

### Out of scope
- Spell crafting grid (already exists, gated separately).
- Wand purchasing (already works via `buySanctuaryWand`).
- Per-run spell unlocks (handled by `SanctuaryShopGenerator`).
- Simulation-side changes — wand stats are already in `Wand` struct; `WandController.setSpell/clearSlot` exist.
- Save/restore of edit-in-progress state (session-only, discarded on sanctuary exit if not committed).

### Files/systems touched
- `Sources/GamePresentation/WandEditLayout.swift` (new)
- `Sources/GamePresentation/DisplayList.swift` (new `DisplayActionTag` cases)
- `Sources/GamePresentation/HUDLayout.swift` (embed wand edit grid)
- `Sources/GamePresentation/DisplayListState.swift` (add `wandEditMode`, `wandEditBuffer` if needed)
- `AppleHost/GameModel.swift` (edit action forwarding to simulation worker)
- `Sources/SimulationCore/Session/CaveRun.swift` (commit/discard edit commands)
- `Sources/SimulationCore/Spells/WandController.swift` (already has `setSpell/clearSlot`)

## Acceptance

- [ ] Player can drag a spell from one wand slot to another in sanctuary; arrangement persists after commit.
- [ ] Player can remove a spell from a slot (spell returned to shop offer pool or discarded); slot becomes empty.
- [ ] Invalid drops rejected visually (capacity exceeded >8, or same spell in multiple slots) and do not commit.
- [ ] Real-time wand stats panel updates live during editing: capacity, cast delay, recharge, mana max/regen, spread.
- [ ] Works on macOS (mouse drag) and iOS (touch drag) using existing `DisplayList.hitTest` pipeline.
- [ ] `swift test --parallel -c release` passes (add DisplayList-based layout tests like `WorldMapTests`).
- [ ] Xcode macOS Debug build succeeds.
- [ ] No simulation digest change (pure presentation; `SimulationCore` behavior unchanged).

## Result

Refined by manager pass on 2026-11-29. Architecture: single Goal/Todo entry (all work in `host` area, not parallelizable). Sub-goal split unnecessary — one coherent UI feature. Product decision confirmed: no separate spell inventory; purchased spells populate wand slots directly. Wand editing = arranging spells already in wand slots + removing them. `GameModel` actions forward to simulation worker via existing command pipeline.