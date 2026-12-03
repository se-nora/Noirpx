---
id: run-modifiers-save
title: Persist run modifiers in save state
status: inprogress
priority: 3
track: noita
depends: [run-modifiers-core, save-v4-full-roundtrip]
blocked-by: []
areas: [persistence-core]
group: seed-entry-run-customization
---

## Why

A saved run must restore its modifiers so resuming preserves the same challenge conditions. Modifiers are part of run state alongside seed, tick, and progression. Hardcore runs cannot be saved (enforced by run-modifiers-core).

## Scope

**Changes:**
- `RunSaveState`: add `modifiers: RunModifiers` field (Codable).
- `CaveRun.makeSaveState(wandRuntime:)`: include active modifiers; return nil when `.hardcore` is set.
- `CaveRun.restore(from:)`: restore modifiers from saved state.
- `SaveCodec` v4: modifiers round-trip in the encoded payload.

**Non-goals:**
- Hardcore save policy enforcement at UI level (handled by run-modifiers-core gate)

## Acceptance

- [ ] `RunSaveState` includes `modifiers`
- [ ] `makeSaveState` / `restore` round-trip modifiers
- [ ] `makeSaveState` returns nil when `.hardcore` is set
- [ ] Same seed + modifiers + save/resume = identical continuation
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds
