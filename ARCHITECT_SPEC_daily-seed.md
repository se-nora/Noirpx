# Architecture Spec: daily-seed

## Design and Data Flow

### DailySeed struct (Sources/SimulationCore/DailySeed.swift)
- Pure, platform-independent value type in SimulationCore
- Static method: `public static func seed(for utcDate: Date) -> UInt64`
- Algorithm:
  1. Extract UTC calendar components: `year`, `month`, `day` from `utcDate` using `Calendar(identifier: .gregorian)` with `timeZone = TimeZone(secondsFromGMT: 0)!`
  2. Compute `dateHash = year * 10000 + month * 100 + day` (e.g., 2026-12-03 → 20261203)
  3. Return `SplitMix64(dateHash).next()`
- Deterministic: same UTC date → same UInt64
- Changes at UTC midnight (dateHash changes)
- No wall-clock reads; takes Date as parameter for testability

### GameModel.dailyRun() (AppleHost/GameModel.swift)
- New method next to `newRun(seed:modifiers:)` (line ~566)
- Implementation:
  ```swift
  func dailyRun() {
      let dailySeed = SimulationCore.DailySeed.seed(for: Date())
      newRun(seed: dailySeed, modifiers: .none)
  }
  ```
- Reuses existing `newRun` logic: resets brushRadius, heldInput, gameplayInput, loadingProgress, isPaused, sets appScreen = .playing, enqueues .newRun(seed: dailySeed, modifiers: .none) with targetTick: 0

### Daily Best Storage (AppleHost/GameModel.swift)
- Key format: `noirpx.dailyBest.<dateHash>` where `dateHash = year*10000 + month*100 + day` (same as DailySeed)
- Value: `Int` (best depth/score for the day — depth for now; can store both later)
- Storage: `UserDefaults.standard` (via existing `SettingsStore` pattern)
- Write: when a daily run ends (died or completed), compare current depth with stored value, update if higher
- Read: `dailyBest(for dateHash: Int) -> Int?` getter
- Survives app restart (UserDefaults persists)

### Integration Points
- `DailySeed` in SimulationCore: uses `SplitMix64` (already exists), `Foundation` (Date, Calendar) — acceptable
- `GameModel.dailyRun()` in AppleHost: calls `DailySeed.seed(for: Date())`, uses existing `newRun`
- Daily best in `GameModel`: writes to `UserDefaults` (platform-bound, correct layer)

## Contract Impact

- **No changes** to `RunControlRequest`, `SimulationWorker`, `SimulationCommand`, or `InputSlot`
- `DailySeed` is additive only; no existing APIs modified
- `GameModel.dailyRun()` is a new public method; does not affect existing `newRun(seed:)` or `restart()`
- Daily best storage is internal to GameModel; no new public settings

## File Map

### New file
- `Sources/SimulationCore/DailySeed.swift` (new)

### Modified files
- `AppleHost/GameModel.swift` — add `dailyRun()` method + daily best storage methods
- `Tests/SimulationCoreTests/DailySeedTests.swift` (new test file)
- `Tests/GamePresentationTests/DailyRunTests.swift` (new test file, macOS-only)

## Boundary Behavior

- **UTC midnight rollover**: `Calendar` with UTC timezone ensures dateHash changes exactly at 00:00:00Z. No DST issues.
- **Same-day determinism**: Any `Date` within the same UTC calendar day yields identical `dateHash` → identical seed.
- **Leap years / month boundaries**: Handled by Calendar components; `year*10000 + month*100 + day` is unique per day.
- **Year rollover**: Works naturally (e.g., 20261231 → 20270101).

## Determinism / Performance Risk

- **Risk**: None. `DailySeed` is a pure function of UTC date. No RNG state shared with simulation. `SplitMix64` is already deterministic.
- **Performance**: Negligible. One SplitMix64 step per daily run start. No hot path impact.
- **Platform independence**: `DailySeed` uses only Foundation (Date, Calendar) which is cross-platform. No Apple-platform frameworks.

## Verification Plan

### Unit tests (SimulationCoreTests)
- `testDailySeedSameDay`: multiple `Date` instances within same UTC day → same seed
- `testDailySeedMidnightRollover`: `Date` at 2026-12-03 23:59:59Z vs 2026-12-04 00:00:00Z → different seeds matching `SplitMix64(dateHash).next()`
- `testDailySeedKnownValues`: spot-check against manually computed `SplitMix64(20261203).next()` etc.

### Integration tests (GamePresentationTests, macOS)
- `testDailyRunEnqueuesCorrectSeed`: create GameModel with in-memory settings storage, call `dailyRun()`, observe enqueued `RunControlRequest` via testable InputSlot wrapper → matches `DailySeed.seed(for: Date())`
- `testDailyBestPersistsAcrossRestart`: write daily best via GameModel with real UserDefaultsSettingsStorage (or test double), create fresh storage instance, read back → value matches

### Build checks
- `swift test --parallel -c release` (full default tier)
- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac build`

## Rollback Plan

- Delete `Sources/SimulationCore/DailySeed.swift`
- Remove `dailyRun()` and daily best methods from `AppleHost/GameModel.swift`
- Remove test files
- No migration needed (no persistent schema change; UserDefaults key is new and isolated)

## Blocking Questions

None. All dependencies satisfied (`newrun-seed-command` merged), all types available (`SplitMix64`, `RunControlRequest`, `UserDefaultsSettingsStorage`), no platform or credential decisions needed.
