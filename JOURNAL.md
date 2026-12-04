## 2026-12-01: creature-sprite-rendering merged (0.122.0)

Delivered procedural creature sprite atlas + animation state machine + facing + hit flash (priority 11, track noita, depends render-graph-infrastructure).

**Changes:**
- **CreatureSpriteAtlas** (Sources/GamePresentation/CreatureSpriteAtlas.swift): Procedural 128×128 atlas per creature kind (20 kinds × 8×8 frames at 16×16). Rows 0–4 = idle/walk/attack/hurt/death; rows 5–7 reserved. Deterministic generation with kind-specific palettes and per-frame variation.
- **RenderFrame** (Sources/GamePresentation/RenderFrame.swift): `RenderCreature` now publishes `velocity: SIMD2<Int32>`, `animationState: CreatureAnimationState`, `facing: Int`, `hitFlashTicks: UInt8`; removed legacy `state`, `animationPhase`, `hitFlashTicksRemaining`. Added `CreatureAnimationState` enum (idle/walk/attack/hurt/death).
- **Creature** (Sources/SimulationCore/Session/Creature.swift): Added `velocity: SIMD2<Int32>` computed each tick from position delta.
- **RenderFrameBuilder** (Sources/GamePresentation/RenderFrameBuilder.swift): `computeRenderCreatures` derives animation state, facing, hit flash from sim state; tracks recently dead creatures for 6-tick death animation via `deadCreatureTracking: inout [UInt64: UInt64]` parameter.
- **CreaturePass** (Sources/GamePresentation/CreaturePass.swift): Renders sprites from atlas with state machine (idle when velocity≈0, walk speed-synced, attack from sim state, hurt when hitFlash>0, death when tracked), facing flip (UV mirroring for negative facing), hit flash white additive overlay (alpha = ticks/4).
- **AppleHost/SnapshotBundle.swift**: Added `deadCreatureTracking` to `RenderFrameBuilder.make` calls.
- **MetalRenderer** (AppleHost/MetalRenderer.swift): Fixed `constexpr sampler` → `sampler` for Release build compatibility in both `fragmentMain` and `materialFragment`.
- **Tests**: `CreatureRenderingTests` (11 tests: state transitions idle↔walk, attack/windingUp, hurt priority, death expiration, facing from velocity, attack facing, hit flash duration, determinism). All 1100+ tests pass (`swift test --parallel -c release` exit 0). Xcode Debug + Release builds succeed.

**Deferred follow-up goals:**
- `creature-sprite-gpu-path`: GPU sprite pass for CreaturePass (currently CPU-only RenderGraph)
- `creature-sprite-art`: Replace procedural placeholders with authored sprite sheets
- `creature-hit-particles`: Particle effects on hurt/death

## 2026-12-04: version-display merged (0.183.0)

Delivered app version display on the real (SwiftUI) title screen and in the in-game HUD via a single shared `GameModel.versionString` property (priority 5, track noita, depends main-menu-title-screen).

**Changes:**
- **GameModel** (AppleHost/GameModel.swift): Added stored `let versionString: String` read once at init from `Bundle.main.infoDictionary["CFBundleShortVersionString"]` (fallback `"unknown"`). Active-run `displayState` branch: replaced hardcoded `"0.144.0"` with `versionString`; added `versionString: versionString` (was omitted → defaulted `""`). Title/settings branch: removed duplicate local bundle read (`versionStr` with `"0.0.0"` fallback); now uses stored `versionString` (`"unknown"` fallback).
- **HostView** (AppleHost/HostView.swift): Deleted private computed `version` (duplicate bundle read). `TitleScreenPlaceholder` receives `versionString: model.versionString` and renders it below "Cave Run" as `.caption`/`.secondary`. In-game HUD line now reads `model.versionString`.

**Verification:**
- `swift test --parallel -c release`: PASS (all 24 GamePresentation tests green, SimulationCore tests green).
- `xcodebuild -scheme Noirpx -configuration Debug`: BUILD SUCCEEDED.
- `grep` gate: exactly one `CFBundleShortVersionString` read (GameModel init), no `0.144.0`, nothing in HostView.
- Manual launch: macOS app on title screen shows `0.182.6` (pre-merge `MARKETING_VERSION`) below "NOIRPX"/"Cave Run" logo; start run → in-game HUD shows `NOIRPX  v0.182.6`.

**Notes:**
- `DisplayListState.versionString` and `HUDLayout.titleScreen()` already existed (merged via `title-screen-hud`); this goal wired the host to feed them.
- Fallback in title/settings Metal-HUD branch changed from `"0.0.0"` → `"unknown"` (harmless; only visible if bundle key missing).
- No `MARKETING_VERSION`, `project.pbxproj`, `Info.plist`, or `Goals/` edits.

## 2026-12-04: save-load-game-model merged (0.186.0)

Delivered GameModel + SimulationWorker save/load/delete plumbing across the worker thread boundary (priority 7, track noita, depends save-store-io, save-slot-metadata, save-v4-full-roundtrip).

**Changes:**
- **InputSlot** (AppleHost/InputSlot.swift): Added `RunControlRequest.saveRun(slot:)`/`loadRun(slot:bytes:)` and `SimulationCommand.saveRun(slot:)`/`loadRun(slot:bytes:)` cases so run-control commands reach `SimulationWorker.enqueueCommand`.
- **SimulationWorker** (AppleHost/SimulationWorker.swift): Handles `saveRun(slot:)` — collects one `WandController.WandRuntimeState` per `CaveRun.wands` entry (active wand live, secondary zeroed), calls `CaveRun.makeSaveState(wandRuntime:)`, encodes via `SaveCodec().encodeRun`, writes via `SaveStore.shared.save()`; sanctuary guard (`SaveError.sanctuaryActive` → `onSaveFailed`), hardcore silent skip (`makeSaveState` returns nil → break, no callback). Handles `loadRun(slot:bytes:)` — decodes via `SaveCodec().decodeRun`, restores via `CaveRun.restore(from:)`, rebuilds wand controller with restored runtime state, syncs `caveRunSession.seed` from loaded run, applies via `applyNewRun(_:wandController:)` publishing baseline `SnapshotBundle`; `GameModel.loadRun` transitions screen to `.playing`.
- **GameModel** (AppleHost/GameModel.swift): `@Published saveSlots: [SaveSlotMetadata]`, `@Published saveError: String?`; `refreshSaveSlots()`/`saveRun(slot:)`/`loadRun(slot:)`/`deleteSlot(slot:)`; callback wiring in `init()` refreshes slots, clears error on success, surfaces worker/store errors via `saveError`.
- **SaveSlotMetadataExtraction** (Sources/SimulationCore/Persistence/SaveSlotMetadataExtraction.swift): sidecar `formatVersion` stamped with `SaveCodec.v5FormatVersion` to match the encoded header (was `v4FormatVersion`, caused every saved slot to load as `.corrupted`).
- **Tests**: Updated `SaveSlotMetadataExtractionTests` to expect `v5FormatVersion`.

**Verification:**
- `swift test --parallel -c release`: PASS
- `xcodebuild -scheme Noirpx -configuration Debug`: BUILD SUCCEEDED
- `scripts/simcore-layout.sh`: PASS
- `scripts/edit-convention-check.sh`: PASS

**Notes:**
- AppleHost is an xcodeproj target (not SPM-testable); no dedicated AppleHost test target exists. Coverage is via SimulationCoreTests + build verification.
- Deferred follow-up goals: `save-slots-ui-pause`, `save-slots-ui-title` (slot picker UI), `save-corrupted-handling` (corrupted save badge UI).
