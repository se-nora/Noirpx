---
id: touch-wand-casting
title: Touch controls for wand casting (iOS platform parity)
status: planning
priority: 35
track: platform
depends: [touch-adapter, input-snapshot-contract, replay-recorder]
blocked-by: []
areas: [input-adapters-ios, app-host, ui]
---

## Why

PLAN.md's open decisions explicitly note "iOS currently lacks wand casting in Cave Run" — platform parity is a stated architectural goal (macOS + iOS from the start). Touch adapter goals exist but none deliver casting.

## Scope

In AppleHost/GamePresentation, a touch control scheme: left-half virtual stick = move/jump, right-half drag = aim direction, dedicated cast button (or double-tap) = hold-to-cast toward aim; maps into InputSnapshot cast fields so the core path is unchanged. Include a settings toggle for button layout. Out of scope: full remapping UI (binding-store), gamepad.

## Acceptance

- InputAdapters touch test: synthetic UITouch sequence produces an InputSnapshot with castHeld + aim vector in the expected quadrant mapping.
- Simulator/manual check recorded: on iOS simulator, holding cast spawns a projectile toward the aim direction (screenshot or replay recording via replay-recorder).
- No change to deterministic core: CaveRunTests replay unchanged.

## Evidence Required

Unit test on adapter mapping + recorded iOS-simulator run (or replay file) referenced in the goal Result.