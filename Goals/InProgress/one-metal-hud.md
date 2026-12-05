---
id: one-metal-hud
title: One Metal HUD for the game and CaptureComparison, no SwiftUI overlays
status: inprogress
priority: 2
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [app-host, ui, hud, tooling]
---

## Why

The launched game and `CaptureComparison --hud` show different HUDs because
they are built by two different code paths:

- The app (`AppleHost/MetalRenderer.swift` `prepareHUD`) builds a `GameUI`
  tree with `HudBar` plus the title, seed entry, pause, settings, and death
  screens. On top of the Metal view, `AppleHost/HostView.swift` still draws
  SwiftUI overlays: a debug text panel (version, seed, size, position, tick,
  depth, gold, key hints, FPS), `WorldMapView`, `CraftingHUD`,
  `WandEditHUD`, the hovered material label, the iOS touch buttons, and the
  Diagnostics and Help sheets.
- `CaptureComparison` (and `HUDRender`) composite the legacy monolithic
  `HUDLayout.gameUI` instead: a debug panel, a material picker palette bar,
  Restart/New Run/Stats/Help/Craft buttons, a material pill, and overlays the
  game does not show. It also hides the HUD after 30 frames in cave runs.

`custom-ingame-ui` (0.151.0) was meant to remove the in-window SwiftUI UI;
these parts were left behind. Nora wants no SwiftUI in the window, and the
captured video and the launched game showing the same HUD and overlays.

## Scope

- One shared factory in `GamePresentation` builds the HUD component tree;
  the app renderer, `CaptureComparison`, and `HUDRender` all use it.
- `CaptureComparison` renders the HUD the way the app does: a `HUDCanvas` for
  the output size, a `DisplayListState` with that canvas as viewport, the
  shared tree, the HUD shown for the whole capture.
- Remove every SwiftUI view drawn inside the window (`HostView` overlays and
  sheets, the SwiftUI HUD files in `GamePresentation`) and the legacy
  `HUDLayout.gameUI` / `hudPanel` builder with its material picker, buttons,
  and debug panel. The window itself stays a SwiftUI `WindowGroup` hosting
  the Metal view.
- Game features the SwiftUI overlays provided move into Metal components
  of the shared tree, reusing the existing display-list layouts: world map
  (`WorldMapOverlay`), crafting panel (`CraftingLayout`), wand edit panel
  (`WandEditLayout`), hovered material label, and the iOS touch controls
  (move left/right and jump while held, cycle material, map, pause).
- The SwiftUI debug panel and Diagnostics/Help sheets are dropped, not ported.
- Non-goals: HUD visual redesign; a material picker in the game.

## Acceptance

- [ ] No SwiftUI view is drawn inside the window on macOS or iOS
      (`import SwiftUI` only in the app shell and the view that hosts the
      Metal view)
- [ ] The app and `CaptureComparison --hud` build the HUD through the same
      factory; a test pins the component list
- [ ] A `CaptureComparison --hud` frame and a macOS Release screenshot at
      the same seed show the same HUD elements (HP/energy bar, flasks), and
      no material picker or debug panel in either
- [ ] World map, crafting panel, wand edit panel, and hover label render as
      Metal components; HUD clicks never reach world painting
- [ ] iOS Simulator build succeeds and the Metal touch controls move, jump,
      and open the map
- [ ] `swift test` passes; macOS Release build launches

## Result

The app, `CaptureComparison --hud`, and `HUDRender` draw the HUD through one
factory, `GameUI.standard(canvas:)`, and headless renderers composite it like
the Metal shader (`HeadlessHUD`). `HostView` hosts only the Metal view; the
SwiftUI debug panel, world map, crafting and wand-edit panels, hover label,
iOS buttons, and sheets are gone, as are the SwiftUI HUD files and the legacy
`HUDLayout.gameUI` with its material picker. World map, crafting panel, wand
edit panel, hover label, and iOS touch controls are Metal components; HUD
presses never reach world painting. Dead display-state fields and unused
action tags were removed. Checked: `swift test` and AppleHostTests pass;
macOS Release and iOS Simulator builds; macOS Release in-game HUD and a
`CaptureComparison --hud` frame show the same HP/MP/FL bar with no picker or
debug panel; M map and Tab toggle; iOS Simulator touch controls (held move,
map, pause, death screen hides them).

Unverified: held jump and a finger sliding off a held button on a real touch
screen (unit-tested only); wand edit and the sanctuary shop cannot be reached
in the app (no entry point, as before); the in-game HUD no longer shows the
selected material or brush radius.
`AppleHostTests` compile and run on this branch (166 tests); one fails,
`MetalRendererTests.testRendererDrawsLitFrameWithoutErrors` ("The frame did
not reach the lighting pass"), and it fails identically on `main` at
055046e5, so it predates this change.
