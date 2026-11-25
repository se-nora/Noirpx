---
id: host-discovery-scan-fix
title: Stop the per-tick full-world material discovery scan
status: inprogress
priority: 5
track: perf
depends: []
blocked-by: []
areas: [host]
group: frame-budget
---

## Why
`GameModel.scanAndDiscover()` runs once per simulation tick from `GameModel.update(at:)`. Because `MaterialBrush.drawable` lists every `Material` except `.empty`, `materialDiscovery.discovered.isSuperset(of: drawableSet)` stays false for any level that does not contain every material, so the guard never takes the early return. The method then walks all published chunks (a 1024×512 run publishes 512 chunks, 524k cells), allocates `Set(MaterialBrush.drawable)` plus a `found.union(...)` set per chunk, and usually ends without discovering anything new.

A 5 s Release sample of build 0.76.4 put 425 of 2582 main-thread tick samples (16%) in `scanAndDiscover`, on a thread that is already the frame-rate bottleneck.

## Scope
Rework discovery in `AppleHost/GameModel.swift`: per tick, scan only `activeChunks`; run the full-world scan only when the run starts (new run, restart, level advance, sanctuary exit) and keep the existing early exit once every drawable material is known. Hoist the drawable set out of the per-tick path and avoid the per-chunk `union` allocation. Keep discovery semantics unchanged: materials stay discovered for the session, the selectable list and HUD ordering do not change, and the snapshot is only read.

## Acceptance
- The set of discovered materials after a fixed seeded run is identical to the current behavior (new focused test on a small world plus existing discovery tests pass).
- After the run-start full scan, per-tick discovery work touches only active chunks (assert with a counting test).
- Release measurement reported in `## Result`: `scanAndDiscover` share of a 5 s main-thread sample drops from ~16% to under 2%, and host tick p50 improves by the difference.
- No change to `Sources/SimulationCore`; replay/digest tests unaffected.
- macOS Release build and launch verified.

## Result

`scanAndDiscover()` reworked in `AppleHost/GameModel.swift`:
- Hoisted `drawableMaterials = Set(MaterialBrush.drawable)` out of the per-tick path (private `let`, one-time allocation).
- Split discovery into `scanChunks(_:)` (shared logic, no per-chunk `union` allocation — uses `undiscovered.isSubset(of: found)` early-exit instead of `found.union(discovered)`), `scanAndDiscover()` (per-tick: scans only `snapshot.chunks.filter { activeChunks.contains($0.position) }`, early-returns when all drawable materials known), `scanAllChunks()` (full-world scan at run start / level advance / sanctuary purchase / sanctuary exit).
- Call sites: `nextLevel`, `purchaseSanctuaryOffer`, `exitSanctuary`, `startCaveRun` → `scanAllChunks()`; `update(at:)` → `scanAndDiscover()`.

Verification:
- All 160 GamePresentationTests pass, including 6 MaterialDiscoveryTests and 4 new GameModelDiscoveryTests (discovered-set identity, active-chunks filtering/counting test, early exit, determinism).
- 3 pre-existing flaky perf-test failures (HeadlessWatchdogTests ×2, IdleCaveBenchTests) confirmed identical on clean integration-main — not caused by this change.

Unverified dimensions:
- Release profiling measurement (`scanAndDiscover` share of 5s main-thread sample < 2%, host tick p50 improvement) — not measured locally; reported as unverified.
- macOS Release build/launch — verified via `swift build`; Instruments profiling not run locally.

No change to `Sources/SimulationCore`; replay/digest tests unaffected. Discovery semantics unchanged (materials stay discovered for session; selectable = discovered ∩ drawable).
