---
id: wand-slot-strip-hidden-in-play
title: Show the wand slot strip during play in the app
status: todo
priority: 23
track: noita
depends: []
blocked-by: []
areas: [hud, ui]
complexity: 2
---

## Why

By code reading (not yet observed in the running app), the wand slot strip
never draws during play.

`WandSlotStrip` (`Sources/GamePresentation/InGameComponents.swift`) renders only
when `state.outcome == .playing`. `GameModel.displayState`
(`AppleHost/GameModel.swift`) maps a playing run to `outcome: nil`.

The tools and tests build the state with `.playing` (`HUDRender`,
`CaptureComparison`, `StandardHUDTests`), so their pictures and assertions show
a strip the app does not.

## Scope

- Give "playing" one representation: `.playing` means a run is being played,
  `nil` means there is no run. `GameModel.displayState` passes `.playing` for a
  playing run. This matches `CraftingGating`, which already reads `nil` as "no
  run".
- Do not make the strip accept `nil`: title and settings states carry `nil`,
  and the strip must not draw there.
- Check every reader of `DisplayListState.outcome` against that meaning, and
  correct the `nil means "playing"` comment.
- Check the states the app builds outside play (title, seed entry, settings,
  slot picker), including after a run has been played: none draws the strip.
  Seed entry takes the same `displayState` branch as play.
- A test that fails on today's app mapping. A test that builds
  `DisplayListState` by hand with `.playing` does not count: it already passes.
  Move the outcome mapping somewhere testable if `AppleHost` cannot be tested.

## Acceptance

- Release macOS build: a screenshot during play shows the strip below the
  vitals bars, with the active wand's slots, overlapping no other HUD element.
- Screenshots of title, seed entry, settings and the death summary show no
  strip.
- The new test fails without the fix and passes with it.
- Showcase: scenarios build their own display state, so they cannot prove the
  app's mapping; state that in `## Result` and give the screenshot paths as QA
  evidence.
