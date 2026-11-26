---
id: binding-store
title: Per-platform JSON bindings in ApplicationSupport/Noirpx/
status: todo
priority: 30
track: feature
depends: [input-snapshot-contract]
blocked-by: []
areas: [input-adapters]
group: input-controls-core
---

## Why

Configurable key/gamepad/touch bindings must be persisted per platform. This slice implements loading/saving bindings from JSON in `ApplicationSupport/Noirpx/bindings.<platform>.json`.

## Scope

Create `Sources/InputAdapters/BindingStore.swift`:

1. **Binding configuration**:
   - `InputBinding` struct (from `input-snapshot-contract`):
     ```swift
     public struct InputBinding: Sendable, Equatable, Codable {
         public var action: InputAction
         public var keyboardKey: KeyCode?        // macOS
         public var gamepadButton: GamepadButton? // future
         public var touchRegion: TouchRegion?    // iOS on-screen
     }
     ```
   - `InputAction` enum: 18 digital buttons + `aimX`, `aimY` analog

2. **File format** (per platform):
   - `~/Library/Application Support/Noirpx/bindings.macos.json`
   - `~/Library/Application Support/Noirpx/bindings.ios.json`
   - JSON array of `InputBinding` objects

3. **Store API**:
   ```swift
   public final class BindingStore {
       public static let shared = BindingStore()
       public func load(platform: Platform) -> [InputBinding]
       public func save(_ bindings: [InputBinding], platform: Platform)
       public func resetToDefaults(platform: Platform) -> [InputBinding]
   }
   ```

4. **Default bindings** (hardcoded, used when file missing):
   - macOS: WASD/Arrows → move, Space → jump, Left Click → paint, Right Click → cast, etc.
   - iOS: L/R/J button regions → move/jump, drag → paint, long-press → cast

5. **Integration**:
   - `KeyboardMouseAdapter` and `TouchAdapter` read bindings from `BindingStore` on init
   - Bindings applied in `poll()` to map raw input → `InputSnapshot`
   - Settings UI (deferred) would call `BindingStore.shared.save()`

## Acceptance

- `BindingStore` compiles and loads/saves JSON correctly
- Default bindings used when file missing
- File written to correct Application Support directory per platform
- Unit test: `testBindingStore_loadSave` — JSON loads, modifies, saves
- Unit test: `testBindingStore_defaults` — missing file returns hardcoded defaults
- Manual: macOS app launches with default keyboard bindings working
- Manual: iOS Simulator app launches with default touch regions working
- No `UserDefaults` used (explicit JSON files per platform)