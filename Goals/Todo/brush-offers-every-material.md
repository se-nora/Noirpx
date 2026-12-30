---
id: brush-offers-every-material
title: The brush offers every material from the first frame
status: todo
priority: 20
epic: controls
depends: []
blocked-by: []
areas: [game-presentation, app-host, hud, docs-interfaces]
runner: claude
complexity: 3
---

## Why
The project owner, 2026-12-30: "the brush is a dev tool for me to test various things, it
will not end up in the end-game game mode, all materials should be drawable always from
this brush tool".

Today the brush offers only materials already discovered in the session, so one that the
world has not shown yet cannot be painted or tested. Read from the code, not run.

## Scope
Names are from 2026-12-30; search again before editing.
- Every material in `MaterialBrush.drawable`, gold included, can be selected and painted
  at any time, in both run kinds. Four places filter by `materialDiscovery.selectable`
  today: in `AppleHost/GameModel.swift` `selectMaterialShortcut`, `cycleWandMaterial` and
  the `.selectMaterial` action, and `MaterialPicker.entries` in
  `Sources/GamePresentation/InGameComponents.swift` (through
  `DisplayListState.discoveredMaterials`). Remove the filter, do not pre-fill the
  discovered set: `crafting-recipe-reference` needs it to mean "found by the player".
- Remove what then has no reader: `DisplayListState.discoveredMaterials`, its stand-in in
  `Sources/HUDRender/main.swift`, and `MaterialDiscovery.selectable` / `isSelectable`.
  `MaterialDiscovery` and its scan stay for `crafting-recipe-reference`.
- The picker draws nothing when its panel is taller than the space it has. The full list
  must fit on the smallest supported canvases.
- The crafting grid takes its ingredient from the same selection, so it can use every
  material too. That follows from the shared selection; say so in `## Result`.
- Docs: `docs/interfaces/hud.md`, `docs/interfaces/host-and-input.md`, `README.md` and
  the material discovery line in PLAN.md. Say that the brush is a developer tool.
- Non-goals: any limit on what the brush paints or on painted gold; removing or gating the
  brush (`run-free-brush-gate`); the scan's cost (`discovery-scan-cost`).

## Acceptance
- [ ] At the start of a Cave Run and of a Streamed Run, before anything is discovered, the
      picker lists every drawable material, and each can be selected by picker and by
      cycling; the first ten also by `1`-`9` and `0`.
- [ ] A test loops over `MaterialBrush.drawable` and paints each material, gold included,
      through the host's brush input in both run kinds.
- [ ] The picker with the full list is drawn on the smallest canvases the layout tests
      cover, without overlapping the touch buttons.
- [ ] Discovery itself still records only what the scan finds.
- [ ] Erase, Explosion and sandbox playback behave as before. No save, digest or scenario
      fingerprint changes.
- [ ] The documents above no longer say that the brush needs a discovered material.

## Result
Written at delivery.
