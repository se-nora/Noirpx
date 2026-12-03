---
id: seed-entry-run-customization
title: Manual seed entry, daily seeds, and run modifiers
status: planning
priority: 4
track: noita
depends: [main-menu-title-screen]
blocked-by: []
areas: [app-host, gameplay]
---

## Why

PLAN.md vision: "seeded, replayable cave session". Currently `newRun()` only generates a random seed. Players cannot replay a specific world, share seeds, or play daily challenge seeds. Run modifiers (hardcore, no sanctuaries, etc.) add replay variety.

## Scope

**Seed entry (integrated in main-menu-title-screen New Run):**
- Text field accepts 64-bit unsigned integer (1-18446744073709551615)
- "Random" button generates fresh seed
- Seed persists in UI for quick replay
- Validates: seed 0 reserved for "truly random"; show last played seed

**Daily seed:**
- Deterministic daily seed from date: `SplitMix64(dateHash).next()` where `dateHash = year*10000 + month*100 + day`
- "Daily Run" button on title screen; locks seed for 24h
- Daily leaderboard stub (local best only, no network)

**Run modifiers (checkboxes on New Run screen):**
- `hardcore`: health = 1, no sanctuary, no save
- `noSanctuary`: skip sanctuary between levels
- `noGold`: gold pickups disabled, no goldMagnet perk
- `pacifist`: creatures don't spawn
- `blind`: limited visibility radius (fog of war)
- Modifiers applied in `CaveRun` init; saved with run; displayed in run summary

## Acceptance (first cut)

- [ ] Seed field accepts 64-bit integer; "Random" works; seed shown in HUD
- [ ] Daily seed computed from UTC date; same seed all day globally
- [ ] 5 run modifiers with checkboxes; each has observable gameplay effect
- [ ] Modifiers persist in save (run-save-resume) and display in death summary
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds