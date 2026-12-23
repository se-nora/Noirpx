---
id: sanctuary-shop-compact-layout
title: Compact sanctuary shop layout that fits the reroll on small phones
status: inprogress
priority: 23
complexity: 5
track: noita
depends: [sanctuary-shop-reroll]
blocked-by: []
areas: [ui, hud]
runner: claude
---

## Why

The shop's Reroll button sits in a 44 px header row, and the panel shows it only
where it still clears the player, the wand slot strip and the Pause and Map
buttons. A shop of five or six offers is at capacity on a small phone (the
iPhone SE in landscape and portrait, an iPhone in landscape, the 3x phone and
the iPad in portrait with insets), so the taller header row fails the clearance
tests there and the button is absent: those players cannot reroll at all. The
reroll is a core rule that every device should reach.

## Scope

Systems: `Sources/GamePresentation/SanctuaryPanel.swift`,
`Sources/HUDRender/UICatalog.swift`, `docs/interfaces/hud.md`.

1. **Layout.** A compact shop arrangement that makes room for the reroll row
   inside the safe area, for example three-column offers, a compact header, or
   both. It must clear the player, the wand slot strip and the Pause and Map
   buttons, and every control keeps a 44 pt touch target.
2. **Presence.** The Reroll button is shown on every screen the clearance tests
   cover. Where the current layout already shows it, its geometry may change
   only if a pinned rectangle in those tests is re-derived in the goal's
   `## Result`.
3. **Docs.** `docs/interfaces/hud.md` describes the compact arrangement and no
   longer lists any screen without the button.

## Acceptance

1. In `SanctuaryPanelLayoutTests`, the absent-reroll cases (`rerollAbsent` in
   `testRerollIsShownExactlyWhereItsPanelClearsThePlayer`) flip to present and
   the set is removed.
2. The existing clearance tests stay unmodified and green.
3. Catalog pictures for the iPhone SE in landscape and in portrait show the
   shop with the Reroll button; they are opened and described in the goal's
   `## Result`.
4. `scripts/checks.sh <worktree> --quick` is green with zero new warnings.
