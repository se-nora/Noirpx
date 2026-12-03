---
id: run-modifiers-core
title: Run modifier simulation core (hardcore, noSanctuary, pacifist)
status: inprogress
priority: 2
track: noita
depends: [newrun-seed-command]
blocked-by: []
areas: [gameplay, sim-engine]
group: seed-entry-run-customization
---

## Why

Run modifiers add replay variety: harder rules, no safe zone, no creatures. Modifiers must be applied deterministically in the simulation core so the same seed + modifiers always produces the same run. The first slice covers `hardcore`, `noSanctuary`, and `pacifist` — pure simulation flags needing no renderer or content-system changes.

## Scope

**Changes (Sources/SimulationCore/Session/):**
- New `RunModifiers` OptionSet (UInt16 raw value): `.hardcore`, `.noSanctuary`, `.pacifist`. Equatable, Sendable, Codable. `static let none: RunModifiers`.
- `CaveRun.init(seed:width:height:level:biomeConfig:modifiers:progressCallback:)` — accept `modifiers` (default `.none`).
- Apply modifiers in CaveRun init:
  - `hardcore`: `health = 1`, sanctuary skipped
  - `noSanctuary`: sanctuary entry skipped between levels
  - `pacifist`: creatures don't spawn
- `RunControlRequest`: `newRun(seed:modifiers:)` carries modifiers through the command path.
- `CaveRunSession.newRun(seed:modifiers:)` passes modifiers to CaveRun init.
- Hardcore save gate: `CaveRun.makeSaveState()` returns `nil` (or throws) when `.hardcore` is set, so hardcore runs cannot be saved/resumed.

**Non-goals:**
- Modifier UI checkboxes (run-modifiers-ui)
- `noGold` modifier (deferred — needs `gold-pickups` system)
- `blind` modifier (deferred — needs renderer fog-of-war)
- Death summary display (run-modifiers-summary)

## Acceptance

- [ ] `RunModifiers.none` produces default behavior identical to current
- [ ] `hardcore`: health starts at 1, no sanctuary
- [ ] `noSanctuary`: sanctuary not entered between levels
- [ ] `pacifist`: no creatures spawn
- [ ] `makeSaveState()` refuses (returns nil / throws) when `.hardcore` is set
- [ ] Same seed + modifiers = deterministic identical run
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds
