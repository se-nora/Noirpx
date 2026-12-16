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

## Result

The sanctuary panel has an Assemble Wand button (key P). It opens a panel with one selector each for core, grip and emitter; a click or tap cycles that type's carried parts, and "swap a part" means changing a selection before Assemble. A Now/New stat table previews the result. Assemble replaces the active wand (`wands[0]`) with the composed wand, uses up the three selected parts and moves the old wand's spells into the new slots in order. The selected spell stays selected, and the new wand starts idle with full mana. If the spells would not fit, assembly is refused, nothing changes, and the panel says how many spells to remove in Edit Wand. Preview and assembly use the same function with the run's seed. Assembly is refused outside the sanctuary, and the worker re-checks the part ids before applying them. Escape and Cancel change nothing. Added: headless command `grant-wand-parts`, route `sanctuary-wand-assembly`, UI catalog entry `sanctuary-wand-assembly`.

Checks before delivery: `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (XCTest 3313 passed, 47 skipped; Swift Testing 32 passed; warning gates pass; replay digests match). `WandAssemblyHostTests` 12/12 (Release). Code review APPROVE, QA PASS, PO ACCEPT. Headless Release captures show the panel open, a cycled core changing the preview from capacity 5 to 3, and the HUD wand strip showing 3 slots after Assemble.

Showcase: none. The sandbox scenario system cannot reach a sanctuary.

Limits:

- Installed parts are not recorded on the wand, so swapping one installed part and getting the old part back is not possible yet (`wand-part-swap-installed`).
- Carried parts are still not saved (`wand-part-save-codec`).
- Buying a wand in the shop replaces an assembled wand, and the parts used for it stay spent.
- With the faster-mana-regen perk on a loaded run, an assembled wand's regen can be boosted twice when leaving the sanctuary, because the perk's regen baseline is lost on load. From code reading, untested; no player path offers this perk today (noted in `perk-runtime-wiring`).
- Not checked: live app window, physical device, performance, touch feel, phone layouts on screen (layout tests only).
