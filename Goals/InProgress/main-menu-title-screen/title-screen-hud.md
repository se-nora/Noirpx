---
id: title-screen-hud
title: Title screen Metal HUD component
status: inprogress
priority: 2
track: noita
depends: []
blocked-by: []
areas: [ui]
group: main-menu-title-screen
---

## Why

The title screen needs a Metal-rendered UI (logo, buttons, version) built with the existing `GameUI`/`HUDLayout`/`DisplayList` component tree, consistent with the in-game HUD and pause overlay. Uses `BitmapFont` for procedural text rendering. Serves PLAN.md Noita pillar of readable, atmospheric presentation.

## Scope

**Changes:**
- `Sources/GamePresentation/DisplayList.swift`: Add title screen action tags to `DisplayActionTag`:
  - `.titleNewRun`, `.titleContinue`, `.titleSettings`, `.titleQuit`, `.titleSeedEntry`
- `Sources/GamePresentation/DisplayListState.swift`: Add fields for title screen state:
  - `titleScreen: Bool` (or reuse a screen enum)
  - `continueEnabled: Bool` (based on save existence)
  - `versionString: String`
- `Sources/GamePresentation/HUDLayout.swift`: Add `titleScreen(width:height:state:)` builder:
  - Full-screen background: `BitmapFont` rendered "NOIRPX" logo (large, centered)
  - Version string below logo (from `state.versionString`)
  - Button panel (centered): New Run, Continue (disabled if `!continueEnabled`), Settings, Quit (macOS only)
  - Buttons use `roundRect` + `text` + `hitRegion` pattern from `gameUI()`
  - Disabled buttons: grayed out, no hit region
  - Returns `DisplayList` appended to main list when `state.titleScreen == true`
- `Sources/GamePresentation/BitmapFont.swift`: Ensure it can render large title text (may need scale factor or multi-line)
- `Tests/GamePresentationTests/TitleScreenHUDTests.swift`: Display list contains logo text, 4 buttons with correct action tags, Continue disabled when `continueEnabled=false`, Quit absent on iOS (conditional compile or state flag)

**Non-goals:**
- AppScreen state machine (app-screen-state-machine)
- Button action handling (title-screen-host-integration)
- Seed entry screen (title-seed-entry)
- Settings screen content (pause-settings-menu/settings-screen-ui)
- Animated background vignette (follow-up goal)

**Platform notes:**
- iOS: omit Quit button entirely (per PO decision)
- Use `#if os(macOS)` for Quit button in HUDLayout

## Acceptance

- [ ] `titleScreen()` returns `DisplayList` with logo, version, 4 buttons (3 on iOS)
- [ ] Hit regions carry correct action tags at button centers
- [ ] Continue button disabled (no hit region, gray text) when `continueEnabled=false`
- [ ] Quit button only present on macOS
- [ ] Version string rendered from state
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds