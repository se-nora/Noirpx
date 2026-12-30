---
id: host-error-banner-panel-overlap
title: The host error banner does not hide panel content
status: todo
priority: 45
epic: interface
depends: [host-error-visible]
blocked-by: []
areas: [hud]
runner: claude
complexity: 4
refinement-costs: 2.14
refinement-costs-architect: 1.05
refinement-costs-manager: 1.09
---

## Why
PLAN.md pillar 4: a failure is reported explicitly, and the player still needs
the panel they are using. `HostErrorBannerComponent` places itself against the
HUD cluster, boss bar and touch buttons, but knows no panel. By reading the
layout code (not observed on screen) it covers the first rows of the inventory
on Mac and portrait canvases with a long message, the perk panel header on
375x667, the shop and wand assembly headers on 235x511, and wand edit slots in
portrait. The crafting panel is drawn after it and can hide it. On
landscape-phone canvases it clears the inventory, shop, perk and assembly
panels already.

## Scope
`Sources/GamePresentation`: the banner avoids whatever is already drawn, so no
panel needs to know about it.
- Every item earlier in the `DisplayList` except `.clip` and `.hitRegion` is an
  obstacle (not component `frame`s: the touch controls' frame spans almost the
  whole canvas). The hover label is not one: it must never move the banner.
- Keep today's position when it is free. Otherwise move down to the first free
  row (gap 8, down to 0 when only that fits; the free band under some portrait
  panels is exactly one banner high), else up, else stay at today's position on
  top: a visible error matters more than a covered row. While moving, the
  player's screen rect (`SanctuaryPanelComponent.playerScreenRect`) is also an
  obstacle. x and width do not change.
- Draw the banner after `CraftingPanelComponent` in `GameUI.standard`, with a
  comment there that panels must be added before it.
- Add catalog entries in `Sources/HUDRender/UICatalog.swift` and update the
  `HostErrorBanner` entry in `docs/interfaces/hud.md`.

Out of scope: message wording, a dismiss button or timeout, the title, settings
and death screens, panel layouts.

## Acceptance
- A whole-`GameUI` test covers canvases 895x511, 1343x767, 852x393, 1278x589,
  375x667 and 235x511 (top and bottom safe insets 36 and 21), with a short and
  a long message, opening in turn the inventory, material picker, wand edit,
  crafting, sanctuary shop, perk choice and wand assembly panels.
- In each case the banner is drawn, lies inside the safe area and overlaps no
  other visible item. A case is excepted only when no free band one banner high
  exists; the test lists each such case by name, and there the banner is at
  today's position, topmost.
- With the world map open the banner is at today's position and topmost.
- With no panel open its position is unchanged, a hover label does not move
  it, and the existing banner tests pass unmodified.
- `HUDRender` catalog entries `host-error-inventory` (Mac, long message),
  `host-error-perk-portrait` (375x667) and `host-error-assembly-portrait`
  (235x511) show the banner beside the open panel. `host-error` and
  `host-error-phone` render as before. Headless has no command that raises a
  host error, so these pictures are the visual evidence.

## Result
Written at delivery.
