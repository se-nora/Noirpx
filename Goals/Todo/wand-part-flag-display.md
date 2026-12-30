---
id: wand-part-flag-display
title: Show wand part flags and the numbers they override
status: todo
priority: 45
complexity: 4
epic: spells-and-wands
depends: [wand-part-flag-semantics]
blocked-by: []
areas: [ui, hud, spell-system]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

PLAN.md pillar 6. Part flags change how a wand casts, but the player cannot see
which carried part or wand has one, so the choice at assembly is blind. Readouts
also show mana costs and spread that a flag overrides.

## Scope

Flag names the player reads, listed in bit order, joined by ", ":

| `WandPartFlags` | Text |
|---|---|
| `alwaysCast` | Bonus bolt |
| `manaFree` | Free mana |
| `noSpread` | No spread |
| `chainCast` | Double cast |

Plain words, because the internal names do not say what the player gets. The
names live in `Sources/GamePresentation/`, not in the core, in one exhaustive
mapping over `WandPartFlags.allKnown`.

Effective values: `Wand` in `SimulationCore` gets the two rules that
`WandController.castingCost` and `castingSpreadDegrees` apply today (0 mana with
`manaFree`, else the perk cost; 0 spread with `noSpread`). The controller and
every readout call them, so the two cannot drift. No casting change.

Where the player sees it:

1. Assembly panel (`WandAssemblyPanel.swift`): each selector label ends with the
   shown part's flag names. A part without a flag reads as it does today.
2. Assembly panel stats: a `Flags` row after the number rows, for the current
   wand and the preview, `-` when a wand has none. The row is absent when both
   have none. The `Spread` row shows effective spread.
3. Inventory wand lines (`InGameComponents.swift`): the wand's title block names
   its flags on their own line. A wand without flags has no extra line.
4. Wand strip and inventory spell costs (`manaCostRun`): effective cost. A cost
   of 0 shows nothing, as zero-cost spells do today.
5. Wand edit panel (`WandEditLayout.swift`): `SPREAD:` shows effective spread;
   a `FLAGS:` line follows the stats line when the wand has a flag.

No pickup text exists in the game, and this goal adds none. The pickup flash and
ground colours are `wand-part-pickup-cue`.

New states in `Sources/HUDRender/UICatalog.swift`, built from parts that carry
flags: an assembly panel whose longest selector label and `Flags` row are shown,
an inventory and a wand edit panel with a wand holding all four flags.
`headlessWandPartGrant` stays flagless.

Non-goals: which drops get flags (`wand-part-flag-drops`), casting behaviour,
restoring `Wand.flags` from a save (`wand-part-flag-drops`), new HUD icons.

No showcase scenario: scenarios show the world, not menus. Say so in `## Result`;
the catalog pictures are the visual evidence.

## Acceptance

- [ ] Presentation test loops every bit of `WandPartFlags.allKnown`: each has a
      non-empty distinct name, and names list in bit order.
- [ ] Tests: a `manaFree` wand shows no mana cost in the wand strip and the
      inventory; a `noSpread` wand shows 0 spread in the edit panel and the
      assembly `Spread` row.
- [ ] Tests: selector labels and the `Flags` row name the flags; with flagless
      parts and wands the display lists are unchanged.
- [ ] The new catalog entries render with `HUDRender --catalog`, and at the
      narrowest catalog width no flag text is cut off or leaves its panel.
- [ ] Existing casting tests and `Tests/ScenarioFingerprints/` are unchanged.

## Result

Not started.
