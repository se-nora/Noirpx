---
id: terrain-tier-readability
title: Make topsoil, dense rock and volcanic rock stand out in the dark
status: todo
priority: 55
complexity: 3
epic: graphics
depends: []
blocked-by: []
areas: [rendering]
group: terrain-tier-followups
runner: claude
---

## Why
PLAN.md pillar 1 (living material world). In little light, topsoil, dense rock and volcanic rock are hard to tell from the cave background, so the player cannot see what is wall and what is open cave.

## Scope
- Raise the brightness of the `topsoil`, `denseRock` and `volcanicRock` palettes in `Sources/GamePresentation/MaterialPresentation.swift`. Keep each hue. Palettes only: no outlines, no edge shading, no lighting change, no background change.
- Rule: the mean luma (0.299 R + 0.587 G + 0.114 B over the four palette entries) of each of the three is at least 1.5 times the mean luma of every background style in `Sources/GamePresentation/BackgroundPattern.swift` (each biome style's tile and the legacy colour). Lit and unlit pixels scale by the same factor, so the ratio is what the eye gets in the dark.
- The three stay apart from each other and from `solid`: the smallest mean-RGB distance among these four materials is not lower than it is before the change. Delivery takes that figure first.
- Glass, metal, sandstone and the other materials keep their colours.
- No simulation change, so no rules version bump and no fingerprint change.
- Showcase: add a short scenario of the three tiers beside open background with `videoAmbient` `.game` (one file in `Sources/SandboxScenarios/Scenarios/`, one line in `SandboxCatalog.all`), with its fingerprint.

## Acceptance
- [ ] A test fails if any of the three palettes is below 1.5 times any background style's mean luma.
- [ ] A test fails if the four terrain materials get closer in colour than they were.
- [ ] Before and after captures of the new scenario at the game ambient are in the QA evidence, and the Result says what they show.
- [ ] No other palette changes; the existing presentation tests pass, with pinned terrain colours updated and listed.

## Result

Written at delivery.
