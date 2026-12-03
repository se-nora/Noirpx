---
id: daily-seed
title: Daily seed from UTC date + Daily Run button
status: inprogress
priority: 3
track: noita
depends: [newrun-seed-command]
blocked-by: []
areas: [app-host, gameplay]
group: seed-entry-run-customization
---

## Why

Players want a daily challenge seed: one deterministic seed per day that everyone plays on the same day. This gives a shared, replayable daily run without network.

## Scope

**Changes:**
- New Swift file (e.g. `Sources/SimulationCore/DailySeed.swift`): `DailySeed` struct with static `seed(for utcDate: Date) -> UInt64` using `SplitMix64(dateHash).next()` where `dateHash = year*10000 + month*100 + day`.
- `GameModel`: add `dailyRun()` that computes today's daily seed and enqueues `.newRun(seed: dailySeed)`.
- Title screen (in `title-seed-entry` / `main-menu-title-screen`): add "Daily Run" button next to "New Run". UI wiring lives in the title-screen sub-goals; this goal provides the seed computation and GameModel command.
- Local best leaderboard stub: store the player's best depth/score for today's daily seed in `UserDefaults` keyed by `dateHash`. One entry per day. No network, no sync.

**Non-goals:**
- Network leaderboard
- Daily seed UI beyond a button label (UI handled by title-seed-entry)

## Acceptance

- [ ] `DailySeed.seed(for:)` returns the same UInt64 for all calls on the same UTC date
- [ ] `DailySeed.seed(for:)` changes at UTC midnight
- [ ] `GameModel.dailyRun()` enqueues `.newRun(seed: <today's daily seed>)`
- [ ] Daily best stored in UserDefaults keyed by dateHash and survives app restart
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds
