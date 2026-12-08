---
id: wand-slot-strip-in-app
title: Show the wand slot strip during normal play in the app
status: inprogress
priority: 4
track: feature
depends: []
blocked-by: []
areas: [app-host, ui]
runner: claude
complexity: 4
---

## Why

`WandSlotStrip.renderScaled` draws only when the display state's `outcome`
is `.playing`, but `GameModel.displayState` maps the `.playing` run outcome
to `nil`, so the strip never draws in the app on main. Found during
sandbox-in-app-mode, which added a separate guard that hides the strip in
scenario playback.

## Scope

Pass the run outcome and the wand data the strip needs into `displayState`
during normal play so the strip draws. Keep it hidden in sandbox playback
and on menu screens. Check that every other component that keys on
`outcome == .playing` still behaves as intended once the outcome is passed
through (death summary, crafting panel, touch controls).

## Acceptance

- A GameModel or display-state test: a `.playing` run with wand capacity > 0
  produces a non-empty wand strip; the same state on a menu screen or in
  sandbox playback produces none
  (`testNoStandardComponentOtherThanPlaybackDrawsDuringPlayback` still
  passes).
- A Release screenctl capture of a normal run shows the strip.
- Existing StandardHUDTests and GameModel tests pass.

## Result

An active run now reaches the HUD as `.playing`, so the wand slot strip draws
during normal play; menus and sandbox playback stay without it.
`GameModelDisplayStateTests` covers this and is part of `checks.sh --full`.
No showcase scenario: scenarios play without the in-run HUD, so none can show
the strip; the visual check captures are the evidence.
Not verified: iOS device or simulator layout.
