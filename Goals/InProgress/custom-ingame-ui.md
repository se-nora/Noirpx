---
id: custom-ingame-ui
title: Noita-style custom in-game UI — component tree, no SwiftUI in window
status: inprogress
priority: 8
track: noita
depends: [loading-screen-ingame]
blocked-by: []
areas: [rendering, ui, input]
group: custom-ingame-ui
---

## Why

All in-window UI is currently native SwiftUI (`HUDControls`, `CraftingHUD`, `WandEditHUD`,
`WorldMapView`, diagnostics/help sheets, iOS touch buttons, hover material label).
Replace it with a pure DisplayList component tree rendered through Metal, so the UI is
Noita-styled, resolution-independent (scaled by output height), and pixel-identical on
macOS/iOS.

## Scope

1. **`UIComponent` protocol + `ComponentFrame` + hit-rect registry** in `GamePresentation`.
   Root `GameUI` owns the `DisplayList`, the scale factor (derived from output height),
   and the interactive-rect table.
2. **Child components** — fixed-anchored to the HUD cluster, not draggable, not modals:
   - `HudBar` (health / mana / flasks — Noita-style floating bars)
   - `WandBar` (wand slots + mana pips, anchored to HudBar)
   - `PaletteBar` (brush swatches)
   - `CraftingPanel` (own component, shown only when crafting is open)
   - `WandEditPanel` (own component, sanctuary only)
   - `WorldMapOverlay` (fullscreen overlay child)
   - `TouchControls` (iOS only, corner-anchored)
   - `HoverLabel` (hovered material name, bottom-center)
   - Global dark translucent dim layer behind any open panel. No big opaque panel background.
3. **`DisplayListState` extended**: `craftingOpen`, `wandEditOpen`, `worldMapOpen`,
   `hoverLabel`, `touchControls`. `UIPass` renders the full tree.
4. **`MetalRenderer`**: rasterized HUD uploaded as an RGBA texture, drawn as a fullscreen
   alpha-blended quad in the existing composite shader (add a third texture input `hud`).
5. **Hit-test dispatch**: `InputMetalView_macOS` / `InputMetalView_iOS` check HUD rects
   first (walk the tree top-down), fall through to world paint/aim.
6. **`HostView.swift`** reduced to a bare `MTKView`; delete the SwiftUI views
   (`HUDControls`, `CraftingHUD`, `WandEditHUD`, `WorldMapView`), the sheets, and the
   iOS `Button`s.
7. Window chrome (title bar, traffic lights) stays — only in-window UI is converted.

## Acceptance

- [ ] No `import SwiftUI` UI components remain inside the window on macOS or iOS
- [ ] Layout-invariant tests at 800×450 and 3840×2160: children stay anchored to parents,
  scale uniformly with output height
- [ ] Hit-rect dispatch tests: HUD clicks never reach world painting
- [ ] `CaptureComparison --hud` visual parity with the app HUD
- [ ] Manual click-through on macOS: palette, wand slots, crafting, wand edit, map, hover label
- [ ] `scripts/checks.sh --full` passes (includes Release launch check)

## Implementation Notes

- Reuse `HUDLayout`, `DisplayList`, `DisplayListRaster`, `BitmapFont`, `HostLayout`,
  `CraftingLayout`, `WandEditLayout`, `StatsLayout`, `GuideLayout`, `WorldMapOverlay`
- Metal is allowed and expected for the HUD composite path
- Keep the simulation core free of UI dependencies; rendering consumes published state only
