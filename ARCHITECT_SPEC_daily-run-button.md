# Architecture Spec: Daily Run Button Wiring

## Goal

Wire the "Daily Run" button on the title screen to `GameModel.dailyRun()` and verify all integrated seed-entry/run-modifiers features end-to-end.

## Scope

**In scope:**
- Add `DisplayActionTag.titleDailyRun` with JSON round-trip
- Add "Daily Run" button to `HUDLayout.titleScreen` between "New Run" and "Continue"
- Make title button stack fit at 480×270 viewport (shrink `buttonHeight`/`buttonGap` as needed), including the Continue slot-info line when `continueEnabled && !saveSlots.isEmpty`
- Add accessibility label/hint/value for `.titleDailyRun` in `HUDAccessibility.swift`
- Route `.titleDailyRun` through `GameModel.handleActionTag` → `dailyRun()`
- Add test-injectable date provider to `dailyRun()` for deterministic testing
- Update/add tests: title-screen button rendering, hit regions, JSON round-trip, action routing, small viewport bounds (including with populated save slots)

**Out of scope (non-goals):**
- `recordDailyBest` / `dailyBestDepth` wiring (follow-up goal `daily-best-tracking`)
- Modifier gameplay-effect tests and save-roundtrip evidence (follow-up goal `run-modifiers-verification`)
- Seed-entry keypad changes, network leaderboard, cloud sync
- `noGold`/`blind` modifiers (blocked on gold-pickups / fog-of-war)
- Physical-device validation

## Contracts

### `DisplayActionTag` (DisplayList.swift)

```swift
// Add to enum (after .titleSeedEntry, before .titleSeedDigit):
case titleDailyRun

// jsonString:
case .titleDailyRun: return "titleDailyRun"

// from(json:):
case "titleDailyRun": return .titleDailyRun
```

### `HUDLayout.titleScreen` (HUDLayout.swift)

- Insert "Daily Run" button between "New Run" and "Continue"
- Button uses same `addButton` helper, `tag: .titleDailyRun`, always enabled
- Button stack must fit within viewport at 480×270:
  - Compute available height from `by` (after version string) to `height`
  - Reserve `slotInfoHeight = (state.continueEnabled && !state.saveSlots.isEmpty) ? lh + 4 : 0`
  - Button counts (with Continue enabled): 5 on macOS (New Run, Daily Run, Continue, Settings, Quit), 4 on iOS (New Run, Daily Run, Continue, Settings)
  - Button counts (Continue disabled): 4 on macOS (New Run, Daily Run, Settings, Quit), 3 on iOS (New Run, Daily Run, Settings)
  - **Deterministic fit rule (shrink-only, never stretch):**
    - `available = height - by - slotInfoHeight`
    - `minGap = 4`, `maxGap = 10` (current default; large viewports keep this)
    - `n = button count`
    - `buttonHeight = max(lh + 4, min(lh + 8, floor((available - (n - 1) * minGap) / n)))`
    - `buttonGap = n > 1 ? min(maxGap, max(minGap, floor((available - n * buttonHeight) / (n - 1)))) : 0`
    - Advance `by` by `buttonHeight + buttonGap` after each button; clamp final `by + buttonHeight ≤ height` for last button (safety net)
  - `addButton` uses captured `by` for text rect — advance `by` identically to sibling buttons after each call

### `HUDAccessibility.swift` (exhaustive switches — no `default`)

Add `.titleDailyRun` case to all three:
```swift
// label(for:)
case .titleDailyRun: return "Daily Run"

// hint(for:)
case .titleDailyRun: return "Starts today's daily challenge run"

// value(for:state:)
case .titleDailyRun: return nil  // grouped with other nil-returning title tags (line 184-188)
```

Add `.titleDailyRun` to `AccessibilityVoiceOverTests.allDisplayActionTags` array.

### `GameModel` (GameModel.swift)

**Date provider injection (internal, test-only):**
```swift
/// Test-injectable date provider. Defaults to `Date()`.
/// Internal so tests in the same module can override.
var dailyDateProvider: () -> Date = { Date() }
```

**Modify `dailyRun()`:**
```swift
func dailyRun() {
    let dailySeed = SimulationCore.DailySeed.seed(for: dailyDateProvider())
    titleSeed = dailySeed
    setAppScreen(.playing)
    newRun(seed: dailySeed, modifiers: .none)
    seedEntryOpen = false          // prevent seed-entry keypad from rendering over gameplay
    pendingRunModifiers = .none    // Daily Run is a distinct flow; start clean like startTitleRun
    seedEntryValue = ""            // clear any stale seed-entry digits
}
```

**Add case to `handleActionTag`:**
```swift
case .titleDailyRun:
    dailyRun()
```

### `TitleScreenHUDTests` updates

- `testHitRegionsHaveCorrectActionTagsInOrder`: expected order becomes platform-conditional
  - macOS (continueEnabled=true): `[.titleNewRun, .titleDailyRun, .titleContinue, .titleSettings, .titleQuit]`
  - iOS (continueEnabled=true): `[.titleNewRun, .titleDailyRun, .titleContinue, .titleSettings]`
  - macOS (continueEnabled=false): `[.titleNewRun, .titleDailyRun, .titleSettings, .titleQuit]`
  - iOS (continueEnabled=false): `[.titleNewRun, .titleDailyRun, .titleSettings]`
- `testActionTagJSONRoundTrip`: add `.titleDailyRun` to tags array
- New test: `testDailyRunButtonPresentAndHitTestable` — asserts hit region exists, non-overlapping, hitTest at center returns `.titleDailyRun`
- **New test**: `testTitleScreenFitAtLargeViewport` — at 1920×1080, asserts `buttonGap == 10` (or last-button bottom ≤ by + n*(lh+8) + (n-1)*10) so large viewports keep current layout

### `TitleScreenComponentTests` updates

- `testTitleScreenComponentRendersNonEmptyAtViewportDims`: hit region counts become 4 (macOS) / 3 (iOS) when continueEnabled=false; 5 (macOS) / 4 (iOS) when continueEnabled=true
- `testTitleScreenComponentAtVariousViewportSizes`: bounds assertions must pass for all hit regions including Daily Run and Quit at 480×270
- **New test**: `testTitleScreenComponentWithSaveSlotsAndContinueEnabled` — with `continueEnabled=true` and non-empty `saveSlots`, all hit regions (including Daily Run, Settings, Quit) are within bounds and non-overlapping at 480×270; **also assert Quit height ≥ lh+4**
- `testTitleScreenComponentWithContinueEnabled`: add explicit hit-region count assertion matching platform (5 macOS / 4 iOS)

### `DailyRunTests` updates

- New test: `testDailyRunActionTagRoutesToDailyRun`
  - Preset `model.pendingRunModifiers = .hardcore` and `model.seedEntryOpen = true` and `model.seedEntryValue = "12345"`
  - Inject fixed date via `model.dailyDateProvider = { fixedDate }`
  - Call `model.handleActionTag(.titleDailyRun)`
  - Assert `appScreen == .playing`, `titleSeed == expected`, exactly one `.newRun(seed: expected, modifiers: .none)` enqueued
  - Assert `pendingRunModifiers == .none`, `seedEntryOpen == false`, `seedEntryValue == ""` after routing (dailyRun resets all three like startTitleRun)

## Data Flow

```
Title tap → DisplayList.hitTest → DisplayActionTag.titleDailyRun
    → GameModel.handleActionTag(.titleDailyRun)
    → GameModel.dailyRun()
    → SimulationCore.DailySeed.seed(for: dailyDateProvider())
    → titleSeed = dailySeed
    → setAppScreen(.playing)
    → newRun(seed: dailySeed, modifiers: .none)
    → seedEntryOpen = false
    → pendingRunModifiers = .none
    → seedEntryValue = ""
    → SimulationWorker enqueues .newRun command
```

## File Impact

| File | Change | Reason |
|------|--------|--------|
| `Sources/GamePresentation/DisplayList.swift` | Add `.titleDailyRun` case, jsonString, from(json:) | New action tag for button wiring |
| `Sources/GamePresentation/HUDLayout.swift` | Add Daily Run button in titleScreen; fit logic for 480×270 (incl. slot-info reserve) | UI entry point |
| `Sources/GamePresentation/HUDAccessibility.swift` | Add label/hint/value cases for `.titleDailyRun`; update VoiceOver test array | Accessibility compliance (exhaustive switches) |
| `AppleHost/GameModel.swift` | Add `dailyDateProvider`; modify `dailyRun()`; add `handleActionTag` case | Routing + deterministic testing |
| `Tests/GamePresentationTests/TitleScreenHUDTests.swift` | Update expected tag order (platform-conditional); add JSON round-trip; add hit test test; add large-viewport gap test | Verify rendering + tags + fit |
| `Tests/GamePresentationTests/TitleScreenComponentTests.swift` | Update hit region counts; verify bounds at 480×270 (incl. with saveSlots + Quit height) | Component rendering + viewport fit |
| `AppleHostTests/DailyRunTests.swift` | Add action tag routing test with injected date + state assertions | Verify end-to-end routing deterministically |

## Risks & Mitigations

| Risk | Mitigation |
|------|------------|
| Button stack overflows at 480×270 (with save slots) | Reserve `slotInfoHeight`; shrink `buttonHeight`/`buttonGap` deterministically with maxGap cap; clamp last button bottom ≤ height; test explicitly at 480×270 with and without save slots |
| UTC midnight flakiness in tests | `dailyDateProvider` injection; test uses fixed date, not `Date()` |
| Exhaustive switch compilation errors | Add cases to all three `HUDAccessibility` switches + VoiceOver test array in same change |
| Platform parity (Quit macOS-only) | Expected tag order computed per platform in test; Daily Run present on both |
| Seed-entry keypad leaks into gameplay | `dailyRun()` sets `seedEntryOpen = false`; test presets `true` and asserts `false` after |
| Large viewports stretch gap instead of keeping default | `maxGap = 10` caps gap; `testTitleScreenFitAtLargeViewport` asserts it |

## Verification Plan

1. **Build**: `swift build -c release` succeeds
2. **Tests**: `swift test --parallel -c release` passes (full suite)
3. **Xcode**: `xcodebuild -scheme Noirpx -configuration Debug` build succeeds
4. **New test evidence**:
   - `TitleScreenHUDTests.testHitRegionsHaveCorrectActionTagsInOrder` — platform-conditional order includes `.titleDailyRun`
   - `TitleScreenHUDTests.testActionTagJSONRoundTrip` — includes `.titleDailyRun`
   - `TitleScreenHUDTests.testDailyRunButtonPresentAndHitTestable` — hit region exists, non-overlapping, hitTest works
   - `TitleScreenHUDTests.testTitleScreenFitAtLargeViewport` — at 1920×1080, buttonGap == 10 (no stretch)
   - `TitleScreenComponentTests.testTitleScreenComponentRendersNonEmptyAtViewportDims` — counts 4/5 macOS, 3/4 iOS
   - `TitleScreenComponentTests.testTitleScreenComponentAtVariousViewportSizes` — all hit regions in bounds at 480×270
   - `TitleScreenComponentTests.testTitleScreenComponentWithSaveSlotsAndContinueEnabled` — all hit regions in bounds, non-overlapping, Quit height ≥ lh+4 at 480×270 with save slots
   - `TitleScreenComponentTests.testTitleScreenComponentWithContinueEnabled` — explicit count assertion 5 macOS / 4 iOS
   - `DailyRunTests.testDailyRunActionTagRoutesToDailyRun` — fixed date, presets hardcore+seedEntryOpen+seedEntryValue, asserts exact command enqueued + all three reset to clean state
5. **Greps**:
   - No other title buttons changed (only Daily Run added)
   - `DisplayActionTag.titleDailyRun` appears in DisplayList, HUDLayout, HUDAccessibility, GameModel, tests only

## Acceptance Criteria (from PO brief)

1. `HUDLayout.titleScreen` output contains a "Daily Run" button whose hit region carries `.titleDailyRun` and does not overlap other hit regions
2. `DisplayActionTag.titleDailyRun` string round-trips through the tag codec identically to sibling tags
3. `GameModel.handleActionTag(.titleDailyRun)` results in a `.newRun(seed:modifiers:)` enqueue whose seed equals `SimulationCore.DailySeed.seed(for: Date())` and app screen `.playing`
4. `swift test --parallel -c release` passes (full suite)
5. Xcode macOS Debug build succeeds
