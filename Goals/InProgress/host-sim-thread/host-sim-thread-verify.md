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
To be written at delivery.