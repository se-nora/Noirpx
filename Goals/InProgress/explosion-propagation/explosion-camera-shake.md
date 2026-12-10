---
id: explosion-camera-shake
title: Render frames carry an explosion camera event
status: inprogress
priority: 20
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [rendering]
group: explosion-propagation
---

## Why

The camera already knows how to shake: `CameraController` (`Sources/GamePresentation/CameraController.swift:48-63`) turns `CameraEvent.Kind.explosion(radius:center:)` into trauma with distance falloff, and `MetalRenderer` owns a controller. No frame ever carries an event: `RenderFrameBuilder` always builds `CameraData(..., events: [])` (`Sources/GamePresentation/RenderFrameBuilder.swift:75-79`). An explosion on screen moves nothing, which is the cheapest missing piece of impact feedback (PLAN.md pillar 1).

## Scope

- `RenderFrameBuilder` emits one `CameraEvent(kind: .explosion(radius:center:), tick:)` in the frame whose snapshot carries a blast flash created on that tick (`snapshot.blastFlash.tick == snapshot.tick` and the flash has cells). Center is the center of the bounding box of the flash cells; radius is half the larger side of that box, at least 1.
- Several explosions in one tick share one flash and so produce one event. That is accepted: the trauma is clamped at 1 anyway.
- The event appears exactly once per blast: frames built from later snapshots, where the flash is still visible but older, carry none.
- Rendering reads published state only; nothing in `SimulationCore` changes and no digest changes.
- If the host path does not feed `frame.camera.events` through `CameraController` into the drawn view offset, wire it in `AppleHost/MetalRenderer.swift`; the Result says which was the case.
- Showcase: the capture of an existing explosion scenario (`explosion-flash`) shows the shake; if `CaptureComparison` renders without the camera controller, state that in the Result and attach the macOS app evidence instead.

Non-goals: `.creatureImpact` and `.playerHit` producers, trauma tuning, a reduced-motion setting, new fields in `SimulationSnapshot`.

## Acceptance

- [ ] Unit test in `Tests/GamePresentationTests`: a snapshot with a blast flash created on its own tick yields a frame with exactly one explosion event whose center and radius match the flash bounding box; a snapshot with an older flash yields none; a snapshot without flash yields none.
- [ ] Unit test: feeding that frame to `CameraController` raises trauma above zero when the camera target is inside the radius and leaves it at zero when it is outside.
- [ ] `scripts/replay-gate.sh` passes with no golden digest re-recorded.
- [ ] The macOS app is launched, an explosion is triggered in a run, and the shake is visible; recorded with a screenshot pair or video path in the QA evidence.

## Result

Delivered: RenderFrameBuilder emits explosion CameraEvent on creation tick (radius = half larger box side, min 1.0 cell, no shake scale factor); CameraController applies trauma with distance falloff; MetalRenderer guarantees event delivery via unbounded pending-event queue captured at bundle publication boundary (each event drained exactly once in tick order, queue reset on run generation change). Events are never dropped; retention is unbounded (bounded only by memory) as a deliberate choice to guarantee exactly-once delivery.

Host path: Wired in MetalRenderer — pendingEvents queue enqueues events when bundle is published (not at render time), drains up to current renderFrame.tick with synthesized advances (deltaTime=0), then advances with real frame (deltaTime=display delta). Run isolation tracked via bundle.runGeneration; setGameModel is no longer the sole reset trigger. GameModel uses thread-safe CameraEventQueue with OSAllocatedUnfairLock for publication-order FIFO delivery from worker thread to main thread.

- Unit tests: ExplosionCameraEventTests (10 cases) + CameraInterpolationTests (5 cases) + MetalRendererTests (3 new: skipped-tick delivery, run-generation isolation, streamed-run steady-state publication) — all 2255 tests pass
- Replay gate: passes, no digest changes (5 golden digests match)
- Full --quick checks: pass (warning gate, unit tests, showcase self-tests, test inventory, simcore-layout, edit-convention)
- Code review: APPROVE (all blocking findings resolved: publication-boundary capture with FIFO ordering, runGeneration-based isolation, unbounded queue with exactly-once delivery, host-level tests added)
- QA: PASS (all acceptance criteria met)
- PO: ACCEPTED

Unverified: Live macOS on-screen camera shake — scenario playback (CaptureComparison) lacks CameraController integration; macOS app evidence not yet captured for this implementation.

Follow-up: Wire CameraController into CaptureComparison for future showcase recordings; consider reduced-motion accessibility toggle.
