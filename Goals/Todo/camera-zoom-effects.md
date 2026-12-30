---
id: camera-zoom-effects
title: Remove the unused camera zoom
status: todo
priority: 40
complexity: 2
epic: graphics
depends: [rendering-pipeline-foundation, noita-view-width]
blocked-by: []
areas: [rendering, renderer, app-host]
runner: claude
refinement-costs: 6.14
refinement-costs-architect: 1.69
refinement-costs-manager: 3.87
refinement-costs-po: 0.58
---

## Why

Camera zoom is dead code that reads as a feature. `startZoomAnimation` has no caller, the frame
builder always publishes 1.0 and the world projection ignores `zoom`, so no player has ever seen a
zoom. Removing it changes nothing on screen and leaves pillar 6 (readable presentation) with one
view scale.

Decision: delete, do not implement. A 1.2x pulse would draw the pixel art through changing
non-integer cell sizes (about 4.5 screen pixels per cell before any zoom), undo the Noita view
size while it lasts, move the cell under a still pointer, and rebuild the atlas at every change of
the visible cell count. No trigger was ever wired. This supersedes the zoom-on-level-transition
and boss requirement of the merged `camera-follow-interpolation`.

## Scope

- `Sources/GamePresentation`: in `CameraController` remove the zoom animation state, its step in
  `advance`, `startZoomAnimation`, the zoom interpolation and `animatedZoomFactor`. Remove `zoom`
  from `CameraData` and `RenderCamera` and their pass-through in `RenderFrameBuilder` and
  `LightingPass`. The `CameraState` struct is never constructed: delete it and rename
  `CameraState.swift` to `RenderCamera.swift`. Fix comments that mention zoom (check
  `SanctuaryPanel`, which `noita-view-width` may already have changed).
- `AppleHost`: remove `zoom` from the camera event queue in `GameModel.swift`, and `cameraZoom`
  and the zoom comment in `MetalRenderer.swift`.
- Tests (`Tests`, `AppleHostTests`): delete the zoom interpolation and zoom animation tests; in
  the others drop only the zoom arguments and assertions.
- Docs: `docs/interfaces/host-and-input.md` (the `CameraData` fields and the sandbox playback
  wording), the same wording in `PLAN.md`, and a new entry under "Consequential decisions".

Out of scope: view width, follow, shake, camera events, scroll rounding
(`camera-subpixel-follow`), sanctuary panel placement, `FixtureViewport.longEdgeCells` and the
scenarios' `cameraLongEdgeCells` (framing, not zoom), the other `RenderCamera` fields, the
explored map's "no scrolling or zoom" wording, a zoom setting, a replacement transition effect.

No showcase scenario: a pure refactor.

## Acceptance

- `PLAN.md` records the removal, its reason and that it supersedes the earlier zoom requirement.
- `git grep -niE zoom -- Sources AppleHost Tests AppleHostTests iOSDeviceTests` prints nothing.
- `git grep -nw CameraState -- Sources AppleHost Tests AppleHostTests` prints nothing.
- `git grep -niE zoom -- PLAN.md README.md INTERFACES.md docs/interfaces` prints only the two
  explored-map lines (`hud.md`, `world-streaming.md`) and the new `PLAN.md` decision.
- The remaining camera tests pass with their position, shake and event assertions unchanged.
- No golden value and no file under `Tests/ScenarioFingerprints/` changes.
- `scripts/checks.sh <worktree> --full` passes with no new warning; its pixel parity and hosted
  drawn-frame tests are the evidence that nothing looks different.

## Result
