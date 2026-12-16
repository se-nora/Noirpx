---
id: wand-sanctuary-assemble-ui
title: Sanctuary UI to assemble/swap wand parts onto carried wand
status: inprogress
priority: 26
complexity: 6
track: noita
depends: [sanctuary, wand-part-types-and-stats]
blocked-by: []
areas: [ui]
group: wand-component-assembly
runner: claude
---

## Why

Sanctuary is the safe zone between levels where wand editing is already gated. Players need a UI panel to view carried wand parts, drag them into core/grip/emitter slots, preview recomputed stats, and confirm assembly — the central build-craft interaction of Noita-like wand building.

## Scope

**GamePresentation UI (DisplayListState + HUD layout):**
- `DisplayListState.sanctuaryWandAssemblePanel` — carried parts list (core/grip/emitter), preview wand stats
- `DisplayActionTag.assembleWand(coreId: String?, gripId: String?, emitterId: String?)` — sanctuary-only action
- `DisplayActionTag.swapWandPart(slot: WandPartType, partId: String?)` — swap individual part
- `GameModel.isSanctuaryWandAssembleAllowed` → delegates to `CraftingGating.isAllowedInSanctuary(sanctuaryState)`
- HUD render branch for sanctuary wand assembly panel (reuse existing wand edit layout infrastructure)

**Gating:**
- Assemble/swap actions only valid when `sanctuaryState == .inSanctuary(...)`
- Attempting assemble outside sanctuary → no-op (fail-closed)

**SimulationCore integration:**
- `CaveRun.assembleWand(core: WandPart?, grip: WandPart?, emitter: WandPart?) -> Wand` — validates sanctuary, recomputes stats via `composeWand`, returns new wand + resets wand runtime state
- Parts consumed from carried inventory on successful assembly

**Tests:**
- Unit test: assembleWand rejects non-sanctuary state (fail-closed)
- Unit test: same parts + seed → identical composed wand
- GamePresentation HUD test: assembleWand action exists in DisplayListState, gated to inSanctuary

## Acceptance

- Sanctuary assemble UI action exists in DisplayListState and is gated to inSanctuary
- `CaveRun.assembleWand` only succeeds in sanctuary, recomputes wand stats deterministically
- HUD render branch for sanctuary assembly panel present
- All tests pass: `swift test --parallel -c release`

## Non-Goals

- Procedural part textures
- In-run wand editing outside sanctuary
- Spell-slot editing UI (already exists via crafting grid in sanctuary)
- Part acquisition UI (parts acquired via loot drops)

## Note from wand-part-types-and-stats

`WandComposer.composeWand` can shrink slot capacity. The assembly flow must decide how spells in the old wand move into the composed wand's empty slots when capacity shrinks (keep order, return overflow spells to the carried inventory, or refuse the assembly) and test that rule.
