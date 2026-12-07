---
id: ios-wand-casting
title: Wand casting on iOS via touch aim and cast button
status: planning
priority: 28
track: noita
depends: [wand-part-types-and-stats, touch-aim-drag, touch-cast-button]
blocked-by: []
areas: [app-host, ui, sim-rules, touch]
---

## Why

PLAN.md open risk: "iOS currently lacks wand casting in Cave Run." The macOS build casts wands toward the cursor (hold right mouse). On iOS there is no equivalent touch input — players can move and jump but cannot cast spells. This is a visible platform parity gap that blocks iOS from being a playable platform.

## Scope

**Host/UI (AppleHost/GamePresentation):**
- `TouchAimDrag` gesture — drag from wand/cursor origin to aim cell, released to cast
- `TouchCastButton` — on-screen cast button, held to charge/repeat, tapped for single cast
- `TouchVirtualStick` may already exist for movement; aim and cast are separate regions
- HUD hit regions take priority over world input (existing pattern)
- iOS-safe areas, rotation, interruption handling

**Simulation (SimulationCore/Session):**
- No core changes: `WandController.tryStartCast()` and `tick()` are input-agnostic
- Input mapping layer converts touch aim direction → `CastToward` command
- Cooldown, mana, and cast state machine unchanged

**Integration:**
- `InputSlot` / `TickCommandQueue` carry touch-derived cast commands
- `GameUI.standard` includes cast button region on iOS only (macOS uses mouse)
- `#if os(iOS)` or runtime platform check gates touch-only UI

**Tests:**
- Unit test: touch aim drag produces correct aim cell and cast command
- Unit test: cast button tap produces single cast, hold produces repeat
- iOS host test: cast button hit region receives touches before world input

## Acceptance

- iOS build shows a cast button overlay and responds to touch aim drag
- Touch aim + cast fires a spell projectile toward the aim cell (verified via sandbox scenario on iOS headless renderer)
- Cast cooldown, mana cost, and recharge behave identically to macOS
- `swift test --parallel -c release` passes
- Xcode macOS Debug build succeeds (iOS code is `#if os(iOS)`-gated, compiles on macOS as stub)

## Result

Written at delivery.
