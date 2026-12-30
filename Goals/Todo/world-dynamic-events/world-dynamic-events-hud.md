---
id: world-dynamic-events-hud
title: HUD event banner for world events
status: todo
priority: 47
complexity: 4
track: noita
depends: [world-dynamic-events-scheduler, run-readout]
blocked-by: []
areas: [hud]
group: world-dynamic-events
runner: claude
---

## Why

Surface world events to the player. When a `caveIn` or `floodPulse` fires, show a temporary HUD banner (e.g., "⚠ CAVE-IN ⚠" or "🌊 FLOOD PULSE 🌊") for ≥5 seconds (300 ticks) so the player notices the world event. Matches the "world feels alive" feedback — visible feedback when events happen.

## Scope

### Files to create
- `Sources/GamePresentation/EventBanner.swift` — `EventBanner` struct (name, remainingTicks, intensity)

### Files to edit
- `Sources/GamePresentation/RunReadout.swift` — add `eventBanner: EventBanner?`, a run fact built from the `CaveRun`
- `Sources/GamePresentation/HUDLayout.swift` — render banner when `state.run?.eventBanner != nil` (top-center, large text, fade-out over last 60 ticks)
- `Sources/SimulationCore/Session/CaveRun.swift` — add `eventBannerTicksRemaining: Int = 0`; in `advance`, after `advanceWorldEvents`, if `result.banner != nil` set `eventBannerTicksRemaining = 300` and `lastFiredEvent`; each tick decrement `eventBannerTicksRemaining`; when building `RunReadout`, map to `EventBanner(name: firedEvent.kind.displayName, remainingTicks: eventBannerTicksRemaining, intensity: 2)`
- `Tests/EventHUDTests.swift` — new test file for HUD banner rendering

### `EventBanner` struct
```swift
public struct EventBanner: Equatable, Sendable {
    public let name: String          // "CAVE-IN", "FLOOD PULSE", "GAS SWEEP", "DEBRIS SHOWER"
    public let remainingTicks: Int   // 300 → 0
    public let intensity: Int        // 1–3 for visual scaling (pulse, color)
}
```

### `WorldEventKind.displayName` (added in scheduler slice, used here)
```swift
extension WorldEventKind {
    public var displayName: String {
        switch self {
        case .caveIn: return "CAVE-IN"
        case .floodPulse: return "FLOOD PULSE"
        case .gasIgnitionSweep: return "GAS SWEEP"
        case .debrisShower: return "DEBRIS SHOWER"
        }
    }
}
```

### Integration point
`CaveRun.advance` already calls `advanceWorldEvents` and gets `WorldEventTickResult` with optional `banner: EventBanner?`. This slice wires that through to `RunReadout`.

## Acceptance

All criteria in default fast tier (Release):

1. **Banner appears**: Scripted 600-tick fixture with seed 42 at 256×128 → when `caveIn` fires, `RunReadout.eventBanner` is non-nil for exactly 300 ticks (5 s at 60 Hz), then nil.
2. **Banner content**: `eventBanner.name` matches fired event kind (`"CAVE-IN"` or `"FLOOD PULSE"`), `remainingTicks` counts down 300→0, `intensity` is 2.
3. **Multiple events**: If a second event fires while first banner is still visible, the new event replaces the banner (reset to 300 ticks, new name).
4. **No banner when no events**: Seed with no events in 600 ticks → `eventBanner` always nil.
5. **Render test**: `EventHUDTests` captures a frame with active banner → bitmap matches golden file (or structural assertion: `HUDLayout` produces a `DisplayListItem` with tag `.eventBanner` and correct text).
6. **Performance**: No measurable tick cost (banner is O(1) state copy); default tier remains ≤60 s wall, 0 tests > 3 s.

## Non-Goals

- Audio cue for events (separate audio goal)
- Screen shake / camera trauma for events (camera trauma system exists but is separate)
- Biome-styled banner visuals (polish, later)
- Event history log (out of scope)

## Result