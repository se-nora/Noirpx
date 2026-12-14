---
id: binding-store
title: Unified JSON bindings in ApplicationSupport/Noirpx/bindings.json
status: inprogress
priority: 30
complexity: 4
track: feature
depends: [input-snapshot-contract]
blocked-by: []
areas: [input-adapters]
runner: claude
group: input-controls-core
---

## Why

Configurable key/gamepad/touch bindings must be persisted in a unified JSON file. This slice implements loading/saving bindings from `ApplicationSupport/Noirpx/bindings.json` with platform-specific sections.

## Scope

Create `Sources/InputAdapters/BindingStore.swift`:

1. **Binding configuration**:
   - `InputAction` enum (from `input-snapshot-contract`): 18 digital actions + analog axes
   - `Platform` enum: `.macOS`, `.iOS`, `.gamepad`
   - `BindingStore` struct (Sendable, Equatable, Codable):
     ```swift
     public struct BindingStore: Sendable, Equatable, Codable {
         public var bindings: [InputAction: [String]]  // action → [platform-specific key strings]
         public init(bindings: [InputAction: [String]] = [:])
         public func keys(for action: InputAction, platform: Platform) -> [String]
     }
     ```
   - Key string format: `"key:15"` (macOS), `"touch:left"` (iOS), `"button:A"` (gamepad)

2. **File format** (unified):
   - `~/Library/Application Support/Noirpx/bindings.json`
   - JSON object with per-platform sections:
     ```json
     {
       "keyboard": { "moveLeft": ["key:0"], "jump": ["key:49"], ... },
       "gamepad": { "moveLeft": ["button:leftStickX<0"], ... },
       "touch": { "moveLeft": ["touch:leftThird"], "jump": ["touch:centerBottom"], ... }
     }
     ```

3. **Store API** (value type, no singleton):
   ```swift
   public struct BindingStore: Sendable, Equatable, Codable {
       public var bindings: [InputAction: [String]]
       public init(bindings: [InputAction: [String]] = [:])
       public func keys(for action: InputAction, platform: Platform) -> [String]
   }
   ```
   - `BindingStore.load(from url: URL) throws -> BindingStore`
   - `func save(to url: URL) throws`

4. **Default bindings** (hardcoded, used when file missing):
   - macOS: WASD/Arrows → move, Space → jump, Left Click → paint, Right Click → cast, etc.
   - iOS: L/R/J button regions → move/jump, drag → paint, long-press → cast
   - Gamepad: Left stick X → move, A → jump, X → paint, Y → cast, etc.

5. **Integration**:
   - Adapters receive `BindingStore` in `init(bindings:)`
   - `InputAdapterFactory.make(_:bindings:)` passes store to adapters
   - Settings UI (deferred) would load/modify/save `BindingStore`

## Acceptance

- `BindingStore` compiles as value type (`struct`), loads/saves JSON correctly
- Default bindings used when file missing
- File written to correct Application Support directory (`~/Library/Application Support/Noirpx/bindings.json`)
- Unit test: `testBindingStore_loadSave` — JSON loads, modifies, saves
- Unit test: `testBindingStore_defaults` — missing file returns hardcoded defaults
- Unit test: `testBindingStore_platformKeys` — macOS/iOS/gamepad sections filtered correctly
- Manual: macOS app launches with default keyboard bindings working
- Manual: iOS Simulator app launches with default touch regions working
- No `UserDefaults` used (explicit JSON file)