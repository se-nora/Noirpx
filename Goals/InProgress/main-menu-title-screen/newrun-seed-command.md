---
id: newrun-seed-command
title: newRun(seed:) command path through worker
status: inprogress
priority: 1
track: noita
depends: []
blocked-by: []
areas: [app-host]
group: main-menu-title-screen
---

## Why

The current `newRun()` auto-generates a random seed. Title screen seed entry requires an explicit seed parameter passed through `RunControlRequest` → `SimulationWorker` → simulation core. This isolates the command path change from UI work.

## Scope

**Changes:**
- `AppleHost/InputSlot.swift`: Add `case newRun(seed: UInt64)` to `RunControlRequest` enum
- `AppleHost/SimulationWorker.swift`: Handle seeded `newRun` command — pass seed to simulation core's new run command
- `AppleHost/GameModel.swift`: `newRun(seed: UInt64)` enqueues the seeded request via `inputSlot.send()`
- `AppleHost/InputSlot.swift`: Ensure `RunControlRequest` codable/serialization supports the seed parameter

**Non-goals:**
- Seed entry UI (title-seed-entry)
- Host wiring (title-screen-host-integration)

## Acceptance

- [ ] `RunControlRequest.newRun(seed: UInt64)` case exists
- [ ] `SimulationWorker` handles seeded newRun and passes seed to simulation
- [ ] `GameModel.newRun(seed:)` enqueues the seeded request
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds