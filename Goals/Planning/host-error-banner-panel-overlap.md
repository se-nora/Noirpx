---
id: host-error-banner-panel-overlap
title: The host error banner does not hide panel content
status: planning
priority: 45
track: infra
depends: [host-error-visible]
blocked-by: []
areas: [hud]
runner: claude
complexity: 4
---

## Why
PLAN.md pillar 4: a failure is reported explicitly, and the player still needs
the panel they are using. `HostErrorBannerComponent` draws over open panels: it
can cover the first rows of the inventory and, on a portrait canvas, the header
of the sanctuary perk panel.

## Scope
`Sources/GamePresentation`: placement of the host error banner against the
inventory, sanctuary, perk and wand assembly panels.
Out of scope: message wording, a dismiss button or timeout, the title, settings
and death screens.

## Acceptance
- With `errorMessage` set and any of those panels open, the banner is visible and
  covers neither the panel's header nor its first rows.
- `GamePresentationTests` cover landscape, phone and portrait canvases,
  including a non-zero top safe-area inset.
- `HUDRender` pictures show the banner over the open panels.

## Result
Written at delivery.
