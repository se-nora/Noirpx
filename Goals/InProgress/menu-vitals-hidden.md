---
id: menu-vitals-hidden
title: Hide the in-game vitals bars on menu screens
status: inprogress
priority: 34
track: noita
depends: []
blocked-by: []
areas: [hud, ui]
complexity: 2
---

## Why

Seen at 0.231.0 (macOS): a lone `MP` bar shows at the top right of Settings,
opened from the title (no run exists) and from pause (where HP, LV and FL
vanish and only MP stays).

Root cause: `HudBar` (`Sources/GamePresentation/HudBar.swift`) renders in
every screen state and relies on missing meters to skip rows.
`DisplayListState.manaPool` has a default value, so MP always draws; the title
screen merely paints over it. `HudBar`'s own comment says it is "drawn
whenever the in-game HUD is".

## Scope

- Make `HudBar` draw only when an in-game HUD is on screen, decided from the
  screen state, not from which meters happen to be nil. Check the other
  in-game components in `GameUI.standard` for the same leak.
- Pause and death summary keep the dimmed vitals they show today.
- A test that loops over the menu screen states (title, seed entry, settings,
  slot picker) and asserts no vitals items in the display list.

## Acceptance

- Release macOS build: screenshots of Settings from title and from pause show
  no `HP`/`MP`/`LV`/`FL` bar.
- Screenshots of play, pause and death summary still show the four bars.
- The display-list test passes.
- Showcase: scenarios render the world, not app menus; unless one can show
  menus, state that in `## Result` and give the screenshot paths as QA
  evidence.
