---
id: render-frame-contract-unblock
title: Render frame contract (unblocked)
status: inprogress
priority: 48
complexity: 3
track: infra
depends: [host-sim-thread-infra, simulation-worker-input]
blocked-by: []
areas: [rendering]
---

## Why

`render-frame-contract` (id `render-frame-contract`) was merged at 0.119.0. The `RenderFrame` struct (`Sources/GamePresentation/RenderFrame.swift`), `RenderFrameBuilder`, `SnapshotBundle.renderFrame`, `DoubleBuffer` publishing, and `MetalRenderer` consumption all exist and work. The contract is live but not codified in `INTERFACES.md`. Without a documented contract, dependent goals (dirty-chunk tracking, incremental renderer merge, GPU particles) lack a stable interface and each re-derives ownership/lifetime rules ad hoc.

This goal codifies the existing contract: document it in `INTERFACES.md`, add the missing GPU-completion-before-recycle contract test, verify all existing `RenderFrameContractTests` pass, and confirm `MetalRenderer` + `GameModel` conform without behavior change.

## Scope

**Files modified:**

- `docs/interfaces/host-and-input.md` — add a "RenderFrame publish contract" section:
  - `RenderFrame` fields: `materialDirtyRects`, `creatures`, `particleEmitters`, `lightSources`, `cameraTarget`, `tick`, `projectiles`, `debris`, `blastFlash`
  - Ownership: renderer owns the frame for one display cycle; must not mutate simulation state
  - Lifetime: `SnapshotBundle` carries `renderFrame`; `DoubleBuffer` swaps front/back atomically; reader gets a consistent immutable copy under `os_unfair_lock`
  - Synchronization: GPU completion handler (`MTLCommandBuffer.addCompletedHandler`) must run before the corresponding snapshot is recycled/reused
  - Determinism: same seed + same inputs → identical `RenderFrame` sequence (verified by `RenderFrameContractTests`)

- `Tests/GamePresentationTests/RenderFrameContractTests.swift` — add `testGpuCompletionBeforeSnapshotRecycle`:
  - Verify `MTLCommandBuffer.addCompletedHandler` fires before `DoubleBuffer` reuses/recycles the snapshot slot
  - Verifies renderer does not read a recycled frame

**Files verified (no changes):**

- `Sources/GamePresentation/RenderFrame.swift` — contract struct, already `Equatable, Sendable`, no mutation capability
- `Sources/GamePresentation/RenderFrameBuilder.swift` — pure function, no side effects, deterministic
- `AppleHost/SnapshotBundle.swift` — carries `renderFrame: RenderFrame?`, `Sendable`
- `AppleHost/DoubleBuffer.swift` — lock-protected front/back swap
- `AppleHost/SimulationWorker.swift` — publishes bundle each tick via `from` / `fromIncremental`
- `AppleHost/MetalRenderer.swift` — consumes `bundle.renderFrame`, executes `RenderGraph`, presents via command buffer with completion handler
- `AppleHost/GameModel.swift` — reads `currentBundle`, non-mutating consumer

## Non-goals

- Changing `RenderFrame` struct fields or adding new fields
- Implementing dirty-rect pixel tracking or partial GPU uploads
- Implementing GPU particle system or incremental texture atlas
- Changing `MetalRenderer` rendering behavior

## Acceptance

- [ ] Contract document section added to `docs/interfaces/host-and-input.md` (architect sign-off)
- [ ] `RenderFrameContractTests` pass: all existing tests + new `testGpuCompletionBeforeSnapshotRecycle`
- [ ] `MetalRenderer` + `GameModel` conform without behavior change (app builds and launches)
- [ ] Unblocks `dirty-chunk-tracking`, `renderer-incremental-merge`, `gpu-particle-system`

## Evidence required

- `xcodebuild test` output showing all `RenderFrameContractTests` pass
- `git diff` showing `INTERFACES.md` contract section added
- Confirmation no production source changed (only test + docs)
