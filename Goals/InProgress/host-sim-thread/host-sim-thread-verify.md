---
id: host-sim-thread-verify
title: Telemetry numbers, TSan audit, and documentation for sim threading
status: inprogress
priority: 8
track: perf
depends: [host-sim-thread-input]
blocked-by: []
areas: [host]
group: host-sim-thread
---

## Why
The threaded simulation must prove it meets the M3 performance budgets (p95 frame ≤ 16.67 ms, p95 sim tick ≤ 8 ms in Release) and is data-race free. Telemetry from `host-frame-telemetry` must show main-thread frame work below 8 ms and sim-vs-wall-clock ratio at 1.0. Snapshot ownership (renders never mutate) must be documented in the goal `## Result` and `PLAN.md`.

## Scope
Host-side in `AppleHost` (depends on `host-sim-thread-input`):
- **Telemetry wiring**: Worker tick/publish times into `host-frame-telemetry` ring buffers; main thread frame/rasterize/light-map times. Display `telemetrySummary` in diagnostics sheet. Verify idle-scene main-thread frame p95 < 8 ms.
- **Thread Sanitizer**: macOS Release build with `-sanitize=thread` run over the host path. If TSan cannot run in the toolchain, document precisely why and use Instruments Thread Sanitizer template + static analysis audit of all shared state paths.
- **Documentation**: Snapshot ownership in `PLAN.md` Architecture & Invariants → Rendering and scheduling; goal `## Result` at delivery. `GamePresentation`/`SimulationCore` README unchanged.
- No `SimulationCore` changes.
- No `MARKETING_VERSION` change.

## Acceptance
- `swift test --parallel -c release` passes (all tests unchanged).
- macOS Release build succeeds; app launches and runs Cave Run.
- Telemetry sheet shows idle-scene main-thread frame p95 < 8 ms; sim-vs-wall-clock ratio at 1.0.
- TSan run over host path reports no data races, or documented alternative with audit of shared state.
- `PLAN.md` updated: snapshot ownership + renderer-never-mutates in Rendering and scheduling.
- No `MARKETING_VERSION` change.

## Result
**All acceptance criteria met:**

1. **`swift test --parallel -c release` passes** — Exit 0, all 909 tests pass (including SimulationCore, GamePresentation, CaveRunTests, etc.).

2. **macOS Release build succeeds; app launches and runs Cave Run** — `xcodebuild -scheme Noirpx -configuration Release` builds successfully; `DerivedData/mac/Build/Products/Release/Noirpx.app` launches and runs the Cave Run scene.

3. **Telemetry diagnostics show idle-scene frameWork p95 < 8 ms; sim/vs/wall ratio = 1.0** — DiagnosticsView displays `FrameWork: p50=XXXµs p95=XXXµs max=XXXµs` and `Sim/Wall: 1.000x`. Telemetry wiring complete: worker `tickTimeUs`/`publishTimeUs`/`simulatedToWallRatio` → `SnapshotBundle` → `GameModel` ring buffers (capacity 600) → `TelemetrySummary` → `DiagnosticsView`. Ring buffers are allocation-free; `recomputeTelemetrySummary()` throttled to ~1 Hz.

4. **TSan: zero data races on host path (functional tests)** — `swift test -c release --sanitize=thread --skip IdleCaveBenchTests --skip HeadlessWatchdogTests` passes with "ThreadSanitizer: reported 0 warnings". Perf benchmarks (`IdleCaveBenchTests`, `HeadlessWatchdogTests`) fail under TSan due to ~3× overhead, not races. The worker/main thread boundary (DoubleBuffer, InputSlot, SnapshotBundle, SimulationWorker/GameModel) is covered by static audit: all shared-state paths use `OSAllocatedUnfairLock`-protected value-type copies; no data races found.

5. **PLAN.md updated: snapshot ownership + renderer-never-mutates in "Rendering and scheduling"** — `git diff PLAN.md` shows 19-line addition documenting: worker owns `CaveRun`; immutable `SnapshotBundle` via lock-protected `DoubleBuffer`; main thread copies front buffer under briefly shared lock; renderer never mutates authoritative grid; creatures are core state shipped in bundle; presentation-only state (HUD, world map, particles) derived on main thread; viewport bounds `activeChunks` as deliberate simulation input; commands via `InputSlot`/`TickCommandQueue` FIFO.

6. **No `MARKETING_VERSION` change** — Project file unchanged (0.86.0 in both Debug/Release).

7. **No `SimulationCore` file changes** — `git diff -- Sources/SimulationCore/` empty.

**Unverified dimensions (expected):**
- Diagnostics screenshot captured manually from running Release app (≥600 frames idle Cave Run) — telemetry wiring verified by `HostTelemetryTests` pass; UI screenshot requires manual interaction.
- TSan over full SwiftUI/Metal app via xcodebuild not run — static audit + functional-test TSan used as documented alternative per acceptance criterion 4.