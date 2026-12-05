---
id: seed-entry-run-customization
title: Manual seed entry, daily seeds, and run modifiers
status: inprogress
priority: 4
complexity: 2
track: noita
depends: [main-menu-title-screen, daily-seed, run-modifiers-core, run-modifiers-ui, run-modifiers-save, run-modifiers-summary]
blocked-by: []
areas: [app-host, gameplay]
group: seed-entry-run-customization
---

## Why

PLAN.md vision: "seeded, replayable cave session". Currently `newRun()` only generates a random seed. Players cannot replay a specific world, share seeds, or play daily challenge seeds. Run modifiers (hardcore, no sanctuaries, pacifist) add replay variety.

Seed entry itself is delivered by `main-menu-title-screen`'s `title-seed-entry` (Metal HUD keypad) and `newrun-seed-command` (`newRun(seed:)` command path); this parent groups everything beyond those two.

## Scope

This is a parent/index goal. The actual work is in its sub-goals under `Goals/Todo/seed-entry-run-customization/`:

- **daily-seed**: deterministic daily seed from UTC date (`SplitMix64(dateHash).next()`), "Daily Run" button, local `UserDefaults` best-per-day leaderboard stub.
- **run-modifiers-core**: `RunModifiers` OptionSet (`hardcore`, `noSanctuary`, `pacifist`) applied in `CaveRun.init`; threaded through `newRun(seed:, modifiers:)`. Hardcore save gate (`makeSaveState` refuses hardcore runs).
- **run-modifiers-ui**: checkboxes for hardcore/noSanctuary/pacifist on the New Run / seed entry screen.
- **run-modifiers-save**: persist modifiers in `RunSaveState` (v4 codec), coordinated with `run-save-resolve`'s `save-v4-run-state`.
- **run-modifiers-summary**: display active modifiers in the death summary overlay.

Explicit non-goals (deferred to separate goals):
- `noGold` — requires the `gold-pickups` system (not yet queued).
- `blind` — requires renderer fog-of-war / limited visibility radius.
- Seed entry UI — covered by `main-menu-title-screen`.
- Network leaderboard / cloud sync.

## Acceptance

- [ ] Daily seed computed from UTC date; same seed all day globally
- [ ] 3 run modifiers (hardcore, noSanctuary, pacifist) with observable gameplay effect
- [ ] Hardcore runs cannot be saved/resumed
- [ ] Modifiers persist in save (run-save-resolve) and display in death summary
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds
