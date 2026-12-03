# Architecture Spec: AppScreen State Machine

Goal: app-screen-state-machine
Branch: agent/app-screen-state-machine
Worktree: /Users/nora/Noirpx-worktrees/app-screen-state-machine
Status: Draft (pending architecture review)

## 1. Design

### State machine
```
enum AppScreen: Equatable, Sendable {
    case title        // App launched, no simulation running
    case playing      // Cave run active, simulation ticks
    case paused       // Cave run paused, simulation frozen
    case settings     // Settings menu open, simulation frozen
    case died         // Run ended (character died), simulation frozen, show summary
}
```

### Defaults and transitions
- `appScreen` defaults to `.title` on `GameModel.init()`.
- `restart()` / `newRun()` set `.playing`.
- `openSettings()` sets `.settings`.
- `returnToTitle()` sets `.title`.
- `quit()` terminates the app (or sets a terminal state; placeholder OK).
- `startTitleRun(seed:)` starts a run with a given seed → `.playing`.
- `setTitleSeed(_:)` stores the title-screen seed for later use.

### Simulation ticking rule
`GameModel.update(at:)` writes input to the worker and reads the front buffer only when `appScreen == .playing`. In all other screen states, `update(at:)` returns early after recording frame work (so HUD/fps telemetry still works) but does not consume tick-based input or advance the simulation.

### Thread boundary
`GameModel` is `@MainActor`. `SimulationWorker` runs on its own thread (`com.noirpx.simulation`). The worker reads input via `InputSlot` (latest-value + command queue) and publishes via `DoubleBuffer`. The `appScreen` gate lives entirely on the main thread inside `GameModel.update(at:)` — the worker itself does not need to know about `AppScreen`. The gate is: if not playing, do not call `writeInput` or `readFront` for tick purposes.

## 2. File Map

### AppleHost/GameModel.swift
- Add `enum AppScreen` before the class (or nested; nested in GameModel keeps namespace clean).
- Add `@Published var appScreen: AppScreen = .title`.
- In `init()`: do NOT call `restart()` at the end — or call it but then reset `appScreen = .title`. Simplest: remove `restart()` call from `init()`, set `appScreen = .title`, and let HostView/title screen trigger `startTitleRun` when the player starts.
  - Actually the acceptance criteria say `restart()` and `newRun()` set `.playing`. The `init()` should leave it at `.title`.
  - Current `init()` calls `restart()` at line 424. Change to not call `restart()`, or call `restart()` then set `appScreen = .title`.
  - Decision: In `init()`, keep `restart()` call for worker startup but override `appScreen = .title` after it. OR simpler: don't call restart in init; instead start worker and leave screen at title. But restart() also sets up input/heldInput state needed. Let's keep restart() call but set appScreen = .title explicitly after.
  - Actually, cleanest: `init()` calls `restart()` which sets `.playing`, then immediately `appScreen = .title`. But restart() calls `enqueueCommand(.restart)` which the worker processes. The screen stays at title.
- In `restart()`: set `appScreen = .playing`.
- In `newRun()`: set `appScreen = .playing`.
- In `update(at:)`: add `guard appScreen == .playing else { record frame work; return }` early after the existing empty-bundle check, before consuming tick input.
- Add methods: `openSettings()`, `quit()`, `setTitleSeed(_:)`, `startTitleRun(seed:)`, `returnToTitle()`.
- Add `private var titleSeed: UInt64 = 42`.

### AppleHost/HostView.swift
- `var body` currently renders `MetalSurface` when `model.currentBundle != nil`, else a solid color.
- Replace with `switch model.appScreen`:
  - `.title`: TitleScreenPlaceholder() view (SwiftUI text "NOIRPX — Title Screen", button to start run).
  - `.playing`: existing MetalSurface + HUD block.
  - `.paused`: MetalSurface + pause overlay (placeholder Text).
  - `.settings`: SettingsScreenPlaceholder() view.
  - `.died`: MetalSurface + death summary overlay with "Return to Title" button calling `model.returnToTitle()`.
- Title screen button calls `model.startTitleRun(seed: model.titleSeed)`.
- Death summary "Return to Title" calls `model.returnToTitle()`.

### AppleHost/SimulationWorker.swift
- No changes strictly required if the gate is in GameModel.update(at:) — the worker simply won't receive input when not playing, so `advanceRun()` will still tick but with empty/zero input. The character won't move, but the simulation still advances ticks.
- Acceptance criterion 4 says "Simulation worker does not tick when screen is .title, .paused, .settings, or .died". This means the worker itself must not call `advanceRun()` when not playing.
- How to communicate appScreen to the worker? Add a method `setPaused(_:)` or `setAppScreen(_:)` on SimulationWorker that the main thread calls. The worker stores a flag `isPaused` and skips `advanceRun()` when paused (but still drains commands so run-control works).
- Add `func setSimulationPaused(_ paused: Bool)` to SimulationWorker. GameModel calls it when appScreen changes away from/to `.playing`.
- In `runLoop()`: when paused, skip `advanceRun()` but still drain commands (so restart/newRun work from title).

## 3. Contract Impact
- `GameModel.update(at:)` is called from MetalSurface's `onUpdate` callback each render frame. The early return when not playing means no input is written and no bundle is read — existing code paths that depend on bundle data (snapshot, renderFrame, etc.) will see stale values, which is correct for menu screens.
- `HostView.body` switch replaces the current `if let device, model.currentBundle != nil` check. The MetalSurface is no longer created when at title — this avoids Metal initialization at launch (addresses the blank-screen-on-launch shader issue indirectly, since MetalSurface won't be created until playing).
- `SimulationWorker` gains a new public method `setSimulationPaused(_:)`. Existing callers are unaffected.

## 4. Boundary Behavior
- At app launch: appScreen = .title, HostView shows title placeholder, worker runs but is paused (no ticks), no MetalSurface created.
- User clicks "Start": startTitleRun(seed:) → appScreen = .playing, worker unpaused, MetalSurface created, simulation ticks.
- Pause: appScreen = .paused, worker paused, MetalSurface still rendered (frozen frame), pause overlay shown.
- Settings: appScreen = .settings, worker paused, settings placeholder shown.
- Death: bundle.outcome == .died → GameModel sets appScreen = .died, worker paused, death summary overlay shown with return-to-title button.
- Return to title: appScreen = .title, worker paused, MetalSurface removed, title placeholder shown.

## 5. Determinism / Performance Risk
- The simulation worker's fixed-tick loop is unchanged; only the gate on whether `advanceRun()` is called is added. No impact on seeded replayability.
- Reading `appScreen` from the worker thread: we avoid this entirely — the gate is on the main thread (GameModel.update) plus a paused flag set via `setSimulationPaused` called from main thread. The worker reads its own `isPaused` flag on its thread; since it's only written from main and read on worker, we need atomicity. Use `OSAllocatedUnfairLock` or `DispatchQueue` sync. Simplest: add the flag under the existing `condition` lock or a dedicated lock.
- Actually, looking at the worker code, `runLoop()` already uses `condition` (NSCondition) for synchronization. We can add `isPaused` under that same lock.

## 6. Verification Plan
- `swift test --parallel -c release` — must pass.
- `xcodebuild -project Noirpx.xcodeproj -scheme Noirpx -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData/mac-debug build` — must succeed.
- Manual launch check: app launches to title screen placeholder, no error text, FPS 0 at title, clicking start shows world.

## 7. Rollback
- Revert the three files (GameModel.swift, HostView.swift, SimulationWorker.swift) to main. No database or persistent state changes.

## 8. Blocking Questions
- None. The goal is self-contained.
