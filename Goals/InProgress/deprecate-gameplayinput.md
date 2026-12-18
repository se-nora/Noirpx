---
id: deprecate-gameplayinput
title: Mark GameplayInput, HeldInput deprecated in GamePresentation
status: inprogress
priority: 25
complexity: 2
track: cleanup
depends: [gamemodel-adapter]
blocked-by: []
areas: [game-presentation]
group: input-controls-core
---

## Why

`GameplayInput` and `HeldInput` in `GamePresentation` are now replaced by the `InputAdapters` module. They should be marked deprecated to prevent new usage and allow removal in a future slice.

## Scope

Modify `Sources/GamePresentation/GameplayInput.swift` and `Sources/GamePresentation/HeldInput.swift`:

1. **Add deprecation attributes**:
   ```swift
   @available(*, deprecated, message: "Use InputAdapters.InputSnapshot and InputAdapter instead")
   public struct GameplayInput { ... }
   
   @available(*, deprecated, message: "Use InputAdapters.InputSnapshot and InputAdapter instead")
   public struct GameplayInputResult { ... }
   
   @available(*, deprecated, message: "Use InputAdapters.InputSnapshot and InputAdapter instead")
   public struct HeldInput { ... }
   ```

2. **Keep implementation for backward compatibility**:
   - Existing tests using them still compile
   - No behavior changes

3. **Update `InputMetalView_macOS.swift` and `InputMetalView_iOS.swift`**:
   - Remove `GameplayControls` callback protocol (was used by old input system)
   - They now forward raw events to `KeyboardMouseAdapter` / `TouchAdapter` via `GameModel`

## Acceptance

- `GameplayInput`, `GameplayInputResult`, `HeldInput` marked `@available(*, deprecated, ...)`
- Code using them compiles with deprecation warnings
- `GameModel` no longer uses `GameplayInput` / `HeldInput` (verified in `gamemodel-adapter`)
- `InputMetalView_macOS` / `InputMetalView_iOS` no longer reference `GameplayControls`
- All existing tests still pass (they may show deprecation warnings)
- No new code imports `GameplayInput` or `HeldInput` (enforced by review)