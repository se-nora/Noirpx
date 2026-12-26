---
id: wand-panels-effective-recharge
title: The wand assembly and edit panels show the effective recharge
status: inprogress
priority: 42
complexity: 3
track: noita
depends: [perk-effective-recharge-display]
blocked-by: []
areas: [hud, ui]
runner: claude
---

## Why
With `quickHands`, the inventory header shows the recharge a cast really waits,
but the Assemble Wand table (`Sources/GamePresentation/WandAssemblyPanel.swift`,
`statRows`) and the Edit Wand stats line
(`Sources/GamePresentation/WandEditLayout.swift`, `RC:`) still show the base
value. The same wand then has two different recharge numbers.

## Scope
Pass both readouts through `WandPerkValues.rechargeTicks`, built from
`DisplayListState.activePerks` as `InventoryPanelComponent` does. In the
assembly table this covers the Now and New columns. Display only: the
`WandAssemblyPlan` wand and saved wands keep their base recharge, so the perk is
never applied twice. Add a catalog entry for each panel with Quick Hands active.
Update the two panels' descriptions in `docs/interfaces/hud.md` and the
perk-display sentence in `docs/interfaces/spells-crafting.md`. Correct the stale
comment "Quick hands draws nothing" in `Tests/HUDRenderTests/UICatalogTests.swift`.
Out of scope: cast delay, mana costs, other stats, layout, part flags, and how
the simulation applies recharge.

## Acceptance
- Display-list test: with `quickHands` and a ready preview, the assembly
  Recharge row shows `t - t/4` in Now and New, including a value where `t/4`
  rounds down. New reads `-` when the preview is not ready.
- Display-list test: with `quickHands`, the edit panel shows `RC:` followed by
  `t - t/4`.
- With no perk, and with `spellEfficiency` only, both panels' text is unchanged.
- A test shows that for one wand and perk set, the inventory header, the
  assembly Now column and `RC:` give the same number.
- A test assembles a wand with `quickHands` active: its stored
  `rechargeTimeTicks` is the base value, and the live `WandController` recharges
  for the number the New column showed.
- Existing GamePresentation and HUDRender test assertions pass unmodified.
- `HUDRender --catalog` before and after: every existing picture is identical,
  and the two new entries show the reduced recharge.
- Headless macOS app: with Quick Hands taken, screenshots of Assemble Wand and
  Edit Wand show the inventory header's recharge for the active wand.
- No showcase scenario: scenarios do not draw these panels and the simulation is
  unchanged. State this in `## Result`.

## Result
The Assemble Wand table (Now and New) and the Edit Wand `RC:` show the effective
recharge (`WandPerkValues.rechargeTicks` of `DisplayListState.activePerks`). The
planned wand, saved wands and save formats keep the base value. Text without
Quick Hands is unchanged. The catalog has `wand-edit-quick-hands` and
`sanctuary-wand-assembly-quick-hands`.

No showcase scenario: scenarios do not draw these panels and the simulation is
unchanged.

Checked: code review, focused tests (the Quick Hands tests fail on `main`),
`checks.sh --quick`, unchanged existing catalog pictures, and headless macOS
Release screenshots at seed 1 (recharge 15 reads 12 in the inventory, Edit Wand
and Assemble Now; Assemble New 46 reads 35).

Not verified: a physical iPhone, the iOS Simulator, app captures with other
seeds, and live recharge timing in the app (covered by a `WandController` test).
