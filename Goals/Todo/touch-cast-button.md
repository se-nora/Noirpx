---
id: touch-cast-button
title: Touch cast button + paint toggle + layout mirror (iOS)
status: todo
priority: 44
complexity: 6
track: platform
depends: [touch-aim-drag, touch-virtual-stick, binding-store]
blocked-by: [touch-sibling-goals-reconcile]
areas: [input-adapters-ios, ui]
group: touch-wand-casting
runner: claude
---

## Owner decision (2026-12-23)

Nora: firing on iPhone is a button. Touching the game world does not fire, and
holding a finger still does not fire.

Assumed until she says otherwise: the fire button is held to fire, the existing
movement buttons stay, a world touch sets the aim, and a paint switch turns
world touch back into placing material. No virtual stick.

This overrides conflicting text below until touch-sibling-goals-reconcile
rewrites it.

## Why

iOS needs a dedicated cast trigger equivalent to macOS right-mouse hold, plus a paint mode toggle and a layout mirror setting for left-handed players. This completes the touch control scheme: stick (left) + aim (right) + cast button (hold) + paint toggle.

## Scope

Create `Sources/InputAdapters/TouchCastButton.swift`:

1. **Cast button** — on-screen button region; while pressed → `castHeld = true`; on release → `castHeld = false`; aim uses last `castAim` from `touch-aim-drag`
2. **Paint mode toggle** — tap to enter/exit paint mode; in paint mode, single touch anywhere paints at that world position; move/aim/cast disabled while in paint mode
3. **Layout mirror** — settings toggle: right-handed (default: stick left, aim right, cast button right) vs left-handed (mirror: stick right, aim left, cast button left); stored in `BindingStore`
4. **InputSnapshot fields** — populate `castHeld` and `paintHeld`/`paintCell` (in paint mode); leave other fields unchanged
5. **Edge tracking** — `tick(previous:)` pattern; `castHeld` is level-based (held while pressed), paint mode is edge-based (tap toggles)
6. **reset()** — clears cast state, paint mode, touch state
7. **No UIKit in GamePresentation/SimulationCore** — touch types inside `#if os(iOS)` boundary

Create visual button overlays in `AppleHost/InputMetalView_iOS.swift` (or dedicated SwiftUI view): cast button and paint toggle button, positioned per layout setting.

Wire into `GameModel`:
- `setCastHeld(_:)` — existing path, called on cast button press/release
- `setCastAim(_:)` — already wired from `touch-aim-drag`
- `paint(_:)` — existing path, called in paint mode on touch

## Acceptance

- `TouchCastButton` compiles for iOS only (`#if os(iOS)`)
- `tick(previous:)` returns valid `InputSnapshot` with `castHeld`/`paintHeld`/`paintCell` populated
- Unit test: `testTouchCastButton_holdCast` — button pressed → `castHeld = true`; released → `castHeld = false`
- Unit test: `testTouchCastButton_paintToggle` — tap → paint mode on; tap again → paint mode off; in paint mode, touch → `paintHeld = true`, `paintCell` set
- Unit test: `testTouchCastButton_layoutMirror` — left-handed layout swaps stick/aim/cast sides
- Visual: iOS Simulator shows cast button and paint toggle button; holding cast spawns projectile toward aim direction
- Layout toggle persists via `BindingStore`
- No UIKit types leak into `SimulationCore` or `GamePresentation`
