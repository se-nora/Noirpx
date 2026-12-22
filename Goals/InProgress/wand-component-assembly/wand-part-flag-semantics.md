---
id: wand-part-flag-semantics
title: Give wand part flags (alwaysCast, manaFree, noSpread, chainCast) behavior in WandController
status: inprogress
priority: 44
complexity: 5
track: noita
depends: [wand-part-types-and-stats]
blocked-by: []
areas: [spell-system]
runner: claude
group: wand-component-assembly
---

## Why

`WandPartFlags` (`alwaysCast`, `manaFree`, `noSpread`, `chainCast`) are carried by `WandPart` but nothing reads them, so a part's flags have no effect on casting. Assembled wands need these modifiers to make part choice matter in the build-craft loop.

## Scope

- Carry the flags of the assembled parts onto the composed wand (a wand-level flag set derived from its parts) without changing the stat composition.
- `WandController` honors each flag deterministically, with no new RNG draws:
  - `alwaysCast`: define and implement the always-cast behavior (which spell, when it fires) and document it.
  - `manaFree`: casts spend no mana.
  - `noSpread`: spread is treated as zero when casting.
  - `chainCast`: define and implement the chained-cast behavior and document it.
- Document the behavior in `docs/interfaces/spells-crafting.md`.
- Out of scope: part loot drops, assembly UI, save codec (their own goals).

## Acceptance

- Each of the four flags changes casting behavior as documented, with a focused test per flag and a test that a wand without the flag is unchanged.
- Same seed and same parts replay to identical casts (determinism test).
- A visible-behavior showcase scenario or a stated reason none fits.
- All tests pass: `swift test --parallel -c release`

## Note from wand-part-loot-drops

Dropped wand parts carry no flags, so in play no part has one yet. This goal or
a follow-up must decide which drops get them.
