---
id: settings-panel-fit
title: Fit the Settings panel and its controls inside the safe area
status: inprogress
priority: 24
track: noita
depends: []
blocked-by: []
areas: [app-host, ui]
complexity: 4
---

## Why

Seen at 0.231.0 (window capture 2686x1534, macOS), title > Settings and
pause > Settings:

- the panel's top edge and border run under the window title bar;
- the `Accessibility` tab sticks out past the panel's right edge;
- on the Accessibility tab the `Tritanopia` and `Achromatopsia` buttons are
  partly or wholly outside the panel;
- tab labels sit at the top of their buttons, and the Audio slider tracks
  start at different x positions.

Root cause: `HUDLayout.settingsScreen` and its tab content
(`Sources/GamePresentation/HUDLayout.swift`) size things from constants, not
from the space and content they have. The panel is `min(420, width - 2 * op)`
wide while four tabs need at least 504; the colorblind choices are one
unwrapped row; the panel ignores `DisplayListState.safeAreaInsets` (which
`HudBar` and the in-game components honor); each slider row starts its track
after its own label width.

## Scope

- Lay the panel out inside the safe-area rect.
- Every tab button and every control of all four tabs stays inside the panel:
  widen to fit content, and wrap or shrink rows when the canvas is narrow
  (iPhone portrait and landscape, text scale at its maximum).
- Center tab labels vertically; give slider rows one shared track x.
- Layout tests that loop over all `SettingsTab` cases and several canvas
  sizes, insets and text scales, asserting every rect and hit region lies
  inside the panel and the panel inside the safe area.

Out of scope: closing Settings (`settings-dismiss`), the stray `MP` bar
(`menu-vitals-hidden`).

## Acceptance

- Release macOS build, default window: screenshots of all four tabs, opened
  from the title and from pause, show the whole panel border below the title
  bar and no control crossing the border.
- The same four screenshots at text scale maximum.
- Tab labels are vertically centered and the Audio slider tracks start at one
  x, visible in the screenshots.
- Layout tests above pass.
- Showcase: scenarios render the world, not app menus; unless one can show
  menus, state that in `## Result` and give the screenshot paths as QA
  evidence.
