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

Delivered: RenderFrameBuilder emits explosion CameraEvent on creation tick; CameraController applies trauma with falloff; MetalRenderer guarantees event delivery via skipped-frame synthesis.

- Unit tests: ExplosionCameraEventTests (8 cases) + CameraInterpolationTests (2 cases) — all pass
- Replay gate: passes, no digest changes
- Code review: APPROVED
- QA: ACCEPT WITH LIMITS (visual dimension unverified)
- PO: ACCEPT WITH LIMITS

Unverified: Live macOS on-screen camera shake — scenario playback lacks CameraController; macOS app evidence captured (cave-run-shake-live PNG frames, explosion-shake-live.mp4) but not independently verified as showing discernible shake.

Follow-up: Wire CameraController into CaptureComparison for future showcase recordings; consider reduced-motion accessibility toggle.
