# Architecture Spec: host-sim-thread-infra

## GOAL
Simulation worker thread with double-buffered snapshot handoff.

## WHY
Moving the authoritative simulation off the main thread serializes simulation only against itself, lets rendering and SwiftUI use a second core, and is the prerequisite for `sim-parallel-chunks` to add workers. Current Release p50 26.6 ms / p95 32.9 ms per frame (sim = 98.6%), app caps at ~37 FPS on one core. This sub-goal establishes the thread boundary, immutable snapshot handoff, and main-thread read path without changing input or telemetry.

## SCOPE
Host-side in `AppleHost` (no `SimulationCore` changes; `SimulationSnapshot` already `Sendable`):
- **Worker thread**: One dedicated thread owns `CaveRun` and ticks it at fixed 60 Hz from `ProcessInfo.processInfo.systemUptime` (monotonic), independent of display callbacks. Uses existing `FixedTickScheduler` logic ported to the worker.
- **Double buffer**: Two `SimulationSnapshot` slots (front/back) protected by `NSLock` or `os_unfair_lock`. Worker writes to back, atomically swaps pointer on tick completion. Main thread reads front without blocking; never sees a half-updated world.
- **Snapshot content**: Full `SimulationSnapshot` (chunks, blastFlash, projectiles, debris) plus character presentation state (`position`, `grounded`, `verticalVelocity`, `verticalRemainder`, `health`, `runGold`, `runKills`, `level`, `biomeName`, `sanctuaryState`, `activePerks`, `wands[0]` for HUD). `Creature` and `Flask` state are session-only and not in snapshot — main thread reads latest from worker via same double buffer if needed for HUD.
- **Render path**: `MetalRenderer` reads published front buffer via `GameModel`; no contract change to renderer (still gets full snapshot every frame). Skipped revisions handled by existing full re-rasterize path.
- **No input queue yet**: This slice only establishes the thread and handoff; input remains on main thread (next slice).
- **Telemetry**: Worker records its own tick/publish times; main thread records frame/rasterize. Ring buffers stay on main thread for SwiftUI publishing.

## NON-GOALS
- Input queue / command queue to worker thread (next slice).
- Per-chunk parallel workers (`sim-parallel-chunks`).
- Active-chunk culling tied to viewport (`sim-active-chunks`).
- iOS-specific thermal handling.
- Any changes to `SimulationCore` — `SimulationSnapshot` is already `Sendable`.

## ACCEPTANCE
- `swift test --parallel -c release` passes (all replay/digest tests unchanged).
- App launches, runs Cave Run visually identical to main-thread path.
- Thread dump / `sample` shows `CaveRun.advance` and `Simulation.advance` on a thread named `com.noirpx.simulation` (not main thread).
- Main-thread frame work in idle scene p95 < 8 ms (using `host-frame-telemetry` ring buffers).
- Sim-vs-wall-clock ratio stays at 1.0 at measured tick cost (no slow motion).
- No `MARKETING_VERSION` change; macOS Release build verified.

## EVIDENCE REQUIRED
- `swift test --parallel -c release` output showing all tests pass.
- `xcodebuild` macOS Release build succeeds.
- Manual launch: app runs, Cave Run playable, visually identical.
- Thread dump / `sample` shows `CaveRun.advance` on `com.noirpx.simulation` thread.
- Diagnostics HUD shows frame p95 < 8 ms in idle scene.
- Diagnostics HUD shows sim/wall ratio ≈ 1.0.

## RISKS
1. **Snapshot copy cost**: `SimulationSnapshot` contains all chunks, projectiles, debris. Copying to back buffer each tick must not exceed the 16.67 ms frame budget. Current p50 publish time is ~1-2 ms; acceptable.
2. **Lock contention**: Worker holds lock briefly during swap; main thread reads front without lock (atomic pointer swap). Use `os_unfair_lock` for minimal overhead.
3. **MainActor isolation**: `GameModel` is `@MainActor` with `@Published` properties. Worker must not touch MainActor state. Snapshot is `Sendable` — safe to pass.
4. **Creature/Flask access**: Main thread HUD reads `creatures` and `flask` from `CaveRun`. These are session-only, not in snapshot. Worker must expose them via the same double buffer (separate struct or extended snapshot) or main thread reads stale values (acceptable for HUD).
5. **Determinism**: `SimulationSnapshot.digest` must remain identical for same seed. No changes to `SimulationCore`; worker uses same `CaveRun.advance()` logic.
6. **Telemetry split**: Worker records tick/publish µs; main thread records frame/rasterize. Ring buffers stay on main thread. Worker writes its timings to a thread-safe buffer or passes via snapshot extension.

## BLOCKED ITEMS
None. All dependencies (`host-frame-telemetry`, `host-discovery-scan-fix`) are merged.

## FILE SCOPE

### Create
1. `AppleHost/SimulationWorker.swift` — new type: owns `CaveRun`, `FixedTickScheduler`, double buffer, runs on `com.noirpx.simulation` thread.
2. `AppleHost/SimulationSnapshotExtended.swift` — `struct SnapshotBundle: Sendable` containing `snapshot: SimulationSnapshot`, `character: FixtureCharacter`, `creatures: [Creature]`, `flask: Flask`, `health: Int`, `runGold: Int`, `runKills: Int`, `level: Int`, `biomeName: String`, `sanctuaryState: SanctuaryState`, `activePerks: Set<PerkType>`, `activeWand: Wand`, `tickTimeUs: UInt64`, `publishTimeUs: UInt64`.
3. `AppleHost/DoubleBuffer.swift` — generic double-buffer with `os_unfair_lock` (or `NSLock`), `write(_:)` and `read() -> T` methods.

### Modify
1. `AppleHost/GameModel.swift`:
   - Remove `caveRun`, `scheduler`, `activeChunks`, `caveRunSession`, `input`, `heldInput`, `wallStart`, `totalSteps`, `simWallStart`.
   - Add `simulationWorker: SimulationWorker`.
   - `update(at:)`: read front buffer from worker, publish `snapshot`, `character`, `creatures`, `flask`, HUD state via `@Published`.
   - Input methods (`setKeyboard`, `setTouch`, `paint`, `setCastAim`, `startCasting`, `stopCasting`, `collectFluid`, `pourFluid`, `throwFlask`, `setPaintHeld`, `setCastHeld`, `setBrushRadius`, `cycleWandMaterial`, `cycleWandSlot`, `toggleCraftingGrid`, `tryCraft`, `placeInCraftingGrid`, `clearCraftingGridSlot`) stay on MainActor — they write to a thread-safe input slot on `SimulationWorker`.
   - `restart()`, `newRun()`, `nextLevel()`, `exitSanctuary()`, `purchaseSanctuaryOffer()`: delegate to worker (async or via command slot), then read updated front buffer.
   - Telemetry: worker's `tickTimeUs`/`publishTimeUs` passed via `SnapshotBundle`; main thread records frame/rasterize.
   - `scanAndDiscover()`, `scanAllChunks()`, `updateActiveChunks()`: use front buffer's chunks.

2. `AppleHost/MetalRenderer.swift`:
   - No contract change. Still receives `snapshot`, `character`, `creatures`, `worldBounds` from `MetalSurface.makeCoordinator()`.
   - `MetalSurface` reads from `GameModel` (unchanged).

3. `AppleHost/HostView.swift`:
   - Timer still fires at 60 Hz, calls `model.update(at:)`.
   - Pass `model.simulationWorker` to `MetalSurface` if needed (not needed; renderer reads snapshot from `GameModel`).

4. `AppleHost/MetalSurface.swift`:
   - No change. `makeCoordinator()` uses `model.snapshot`, `model.caveRun?.character`, `model.caveRun?.creatures` — these now come from front buffer.

### Delete
- None.

### Data Flow
```
Main Thread (60 Hz display timer)
  └─> GameModel.update(at: time)
        └─> worker.readFront() → SnapshotBundle
        └─> publishes @Published snapshot, character, creatures, flask, HUD state
        └─> records frame/rasterize telemetry

Worker Thread (com.noirpx.simulation, 60 Hz fixed tick)
  └─> SimulationWorker.run()
        └─> loop:
              now = systemUptime
              steps = scheduler.steps(at: now)
              for _ in 0..<steps:
                  read input slot (horizontal, jump, heldJump)
                  caveRun.advance(horizontal, jump, heldJump, activeChunks)
                  tickStart = nowUs()
                  ... advance ...
                  tickTimeUs = nowUs() - tickStart
                  publishStart = nowUs()
                  build SnapshotBundle (copy snapshot + character + creatures + flask + HUD)
                  doubleBuffer.write(bundle)
                  publishTimeUs = nowUs() - publishStart
                  if outcome != .playing: handle death/level-complete
```

### Threading Model
- `SimulationWorker`: non-`@MainActor` class, `Sendable` snapshot bundle, runs on dedicated `Thread` named `com.noirpx.simulation`.
- `DoubleBuffer<T>`: `os_unfair_lock` protects two slots; `write` takes lock, writes to back, atomically swaps `frontIndex` (0/1), releases lock; `read` reads `frontIndex`, copies value (no lock needed if `T` is `Sendable` and swap is atomic — use `os_unfair_lock` for both to be safe on all architectures).
- `GameModel`: `@MainActor`, owns `SimulationWorker`, reads front buffer on `update()`.
- Input: MainActor methods write latest commands to `worker.inputSlot` (struct with `horizontal`, `jump`, `heldJump`, protected by `os_unfair_lock` or atomic `Int32`).
- Level transitions/restart: `GameModel` calls `worker.requestRestart()`, `worker.requestNewRun()`, `worker.requestNextLevel()`, `worker.requestExitSanctuary()`, `worker.requestPurchase(offerId)` — worker processes on its next tick or via condition variable. For simplicity in this slice: block main thread until worker acknowledges (semaphore) since these are rare.

### Determinism / Replay
- `SimulationCore` unchanged. `CaveRun.advance()` identical logic.
- Same seed → same `SimulationSnapshot.digest`.
- Worker uses `ProcessInfo.processInfo.systemUptime` for scheduler (same as main thread did).
- No additional RNG sources.

### Telemetry
- Worker: `tickTimeUs`, `publishTimeUs` in `SnapshotBundle`.
- Main: `frameRing`, `rasterizeRing`, `lightMapRing` unchanged.
- `TelemetrySummary` computes p50/p95/max from ring buffers; adds worker tick/publish from `SnapshotBundle`.
- Sim/wall ratio: main thread computes from `totalSteps` (worker increments and passes via bundle) and wall time.

## DELIVERABLE
1. `SimulationWorker.swift`, `DoubleBuffer.swift`, `SnapshotBundle.swift` created.
2. `GameModel.swift` refactored to delegate simulation to worker.
3. All existing tests pass (`swift test --parallel -c release`).
4. macOS Release build verified.
4. App launches, visually identical, thread dump shows `com.noirpx.simulation`.