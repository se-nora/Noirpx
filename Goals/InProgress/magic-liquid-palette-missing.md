---
id: magic-liquid-palette-missing
title: Magic liquid no longer appears in the material draw list
status: inprogress
priority: 19
track: noita
depends: []
blocked-by: []
areas: [hud, worldgen]
---

## Why
The player reports that magic liquid disappeared from the material draw list, so it can no longer be painted. The palette is discovery-driven (`MaterialBrush.drawable` -> `MaterialDiscovery.selectable` -> `HUDLayout`/`HostView`), and magic liquid is still a `Material` case with a palette color, so the cause is either that caves no longer contain it, that discovery never observes it, or that the palette filters it out.

## Scope
Reproduce on latest `main` with a fixed seed and an in-app observation of the palette. Instrument each link in the chain: `MaterialBrush.drawable` (derived from `Material.allCases`), `MaterialDiscovery.selectable`, `GameModel.scanAndDiscover` (active-chunk-only scan and early exit), `HUDLayout` palette construction, and `HostView`/`HUDControls` wiring. Check the generator placement path (`placeMagicLiquid` and the per-band `CaveBiomeDensity` entries) and the `canPlace`/`dangerous` guards to see whether magic liquid is generated, diluted, or rejected. Use `git log`/ `git bisect` over the presentation, generator, and discovery commits to identify the regression (or document that this is an intended content removal that was never surfaced to the player). Fix the root cause so magic liquid appears in the list when present in the world and can be selected and painted.

## Acceptance
- The root cause is reported with file and commit; no speculative fix. - A generated cave at a fixed seed places magic liquid again (or the goal records the deliberate removal and the fix is a replacement material). - Seeing or painting magic liquid adds it to the palette, and selecting it paints it, verified in the running app plus a regression test for the discovery -> selectable -> palette path and for generator placement. - No other material drops out of the palette; existing discovery tests pass. - MARKETING_VERSION minor bump if appearance changes; screenshot of the palette containing magic liquid.
