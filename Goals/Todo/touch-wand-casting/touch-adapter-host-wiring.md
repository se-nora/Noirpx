---
id: touch-adapter-host-wiring
title: Wire TouchAdapter into the iOS host so fire, aim and paint work
status: todo
priority: 46
complexity: 6
epic: controls
depends: [touch-sibling-goals-reconcile, touch-cast-button, touch-adapter, input-slot-migration, simulation-worker-input, gamemodel-adapter]
blocked-by: []
areas: [input-adapters-ios, host, app-host]
group: touch-wand-casting
runner: claude
refinement-costs: 1.60
refinement-costs-architect: 0.45
refinement-costs-manager: 1.08
refinement-costs-po: 0.07
---

## Owner decision (2026-12-23)

Nora: firing on iPhone is a button. Touching the game world does not fire, and
holding a finger still does not fire.

Assumed until she says otherwise: the fire button is held to fire, the existing
movement buttons stay, a world touch sets the aim, and a paint switch turns
world touch back into placing material. No virtual stick.

## Why

PLAN.md pillar 5 (responsive input). iOS cannot cast: `InputMetalView_iOS`
declares cast callbacks and never calls them, and a world touch always paints.
This goal connects the adapter and the HUD buttons, which gives iOS firing.

## Scope

- `HostView.makeWindowModel()` injects `TouchAdapter` on iOS.
  `GameModel.update(at:)` already ticks the injected adapter while playing.
- `InputMetalView_iOS` forwards world touches, the movement buttons and FIRE to
  the adapter with their touch ids (through `TouchInput(_:in:)`), after the HUD
  hit-test, and sets `viewSize` and `cellResolver`. Multiple touch is enabled.
  The per-finger decision (control, HUD tap, world) is platform-free so macOS
  tests can drive it with two touch ids. Map controls with an inferred
  `switch`: `scripts/legacy-input-check.sh` rejects new lines naming
  `GameplayControl`.
- `GameModel`, which a plain adapter swap would break in four places:
  - `setTouch`, `setKeyboard` and `activateControl` do nothing without the
    shim: HUD movement and jump, and accessibility activation (the adapter's
    one-shot pulse), must reach the adapter.
  - `pushSelectionsToShim()` never reaches another adapter: seed its `previous`
    snapshot with the current material, explosion brush and radius.
  - The brush outline reads `heldInput`: read `lastInputSnapshot`.
  - A cast with a nil `castAim` spawns nothing: supply the fallback aim from the
    published witch facing, and call `clearAim()` on new run, restart, level
    change and view resize.
- `GameModel` owns the paint switch: off by default and off again on new run
  and restart. Suspend the adapter outside `.playing` and in the background.
- `onPaintStroke` (the gap-filling stroke path) runs only while paint is on. The
  two-finger radius tap counts only while paint is on and both fingers are in
  the world, so fire plus an aim tap cannot resize the brush.
- Update the touch text in README.md and docs/interfaces/host-and-input.md.
- If pointer-cell-follows-camera has landed, keep its remapping of a still
  touch and its strokes.

Non-goals: macOS input, worker or replay changes, deleting the shim
(remove-legacy-gameplay-input), new HUD drawing (touch-cast-button), other
actions (touch-remaining-actions).

## Acceptance

Host tests inject `TouchAdapter` into `GameModel` (`AppleHostTests` runs on
macOS).

- A world touch with paint off queues no paint stroke and fires nothing, however
  long it is held.
- Holding FIRE spawns projectiles toward the aim, also before any world touch.
- With paint on, a world touch places the selected material, and material and
  radius survive pause and new run.
- Left, right and jump work by touch and by accessibility activation.
- A second finger aiming while FIRE is held moves the aim without releasing
  fire, shown with two distinct touch ids.
- Pausing or backgrounding while FIRE is held stops the cast, and it does not
  resume by itself.
- macOS input tests pass unmodified and the iOS Simulator app builds without
  warnings (`scripts/checks.sh <worktree> --ios`; the merge checks do not build it).
- The Result lists what was not observed on iOS; real two-finger play stays
  unverified until someone tries it on a device (does not block delivery).
- No showcase scenario: sandbox playback has no touch input; the Result says so.

## Result

Written at delivery.
