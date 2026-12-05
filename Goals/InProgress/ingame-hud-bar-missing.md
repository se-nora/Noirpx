---
id: ingame-hud-bar-missing
title: Show the Metal HUD bar (health, energy, flask) in game
status: inprogress
priority: 3
complexity: 3
track: noita
depends: [fix-title-screen-resolution]
blocked-by: []
areas: [app-host, ui]
---

## Why

In a running game on macOS the Metal HUD bar (`HudBar`: HP bar, energy
bar, flask slots, anchored at the HUD canvas top-left) is not visible, even
with the SwiftUI debug panel hidden (Tab). Observed in Release builds of
both `main` 0.192.0 and `agent/fix-title-screen-resolution`, so it predates
that branch.

Rendering the same component tree headlessly works: `GameUI` with
`HudBar` and a state with health 3/3 and energy 5/10 rasterizes about 1,500
opaque pixels in the bar area. The data reaches the display list, so the
cause is in the host: the world draw path in
`AppleHost/MetalRenderer.swift` (HUD texture upload or composite), the
`displayState` passed while playing (`AppleHost/GameModel.swift`), or
something drawn over the HUD.

## Scope

- Find where the in-game HUD bar is lost between `GameUI.displayList` and
  the presented frame, and fix it at that layer.
- Non-goals: HUD bar visual redesign.

## Acceptance

- [ ] HP and energy bars and flask slots are visible in game on macOS
      (checked in the app with the debug panel hidden)
- [ ] A regression test covers the layer where the HUD was lost
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds and the app launches
