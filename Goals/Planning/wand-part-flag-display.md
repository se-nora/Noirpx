---
id: wand-part-flag-display
title: Show wand part flags where parts and wands are listed
status: planning
priority: 46
complexity: 3
track: noita
depends: [wand-part-flag-semantics]
blocked-by: []
areas: [ui, hud]
runner: claude
---

## Why

Part flags change how a wand casts, but the player cannot see which part or
wand carries one, so the choice at assembly is blind.

## Scope

Name each flag, in short player-facing words, wherever a carried part or an
assembled wand is described (the assembly screen and any part pickup text).
Existing readouts also show composed numbers that a flag overrides: mana costs on
a `manaFree` wand and spread degrees on a `noSpread` wand (the in-game HUD, wand
editing and the assembly panel). Show the effective values.
New screen states go into `Sources/HUDRender/UICatalog.swift`.

Out of scope: which drops get flags (`wand-part-flag-drops`), casting behavior.

## Acceptance

To be written by the refinement pass.
