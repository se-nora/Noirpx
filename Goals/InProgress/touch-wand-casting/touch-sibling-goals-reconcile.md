---
id: touch-sibling-goals-reconcile
title: Make TouchAdapter follow the fire-button control scheme
status: inprogress
priority: 43
complexity: 5
track: platform
depends: [touch-adapter]
blocked-by: []
areas: [input-adapters, input-adapters-ios]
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

PLAN.md pillar 5 (responsive input). `TouchAdapter` on main casts on a 21-tick
long press, paints on world tap and drag, and moves with invisible zones in the
bottom 30%, which contradicts the owner's decision. Nothing on iOS feeds it, so
it can change with no player-visible effect, before touch-adapter-host-wiring
connects it.

The queued touch goals were reconciled with this decision in refinement; this
goal is the source change. Its id keeps the old name because other goals depend
on it.

## Scope

Platform-free code and its docs only.

- `Sources/InputAdapters/TouchAdapter.swift`: remove the bottom zones, tap and
  drag-slop paint, and long-press casting. Implement the control rules below.
- New adapter inputs, typed on `InputAction` so that no legacy input type is
  named: press and release a control by touch id, a one-shot pulse (for
  accessibility activation), `paintMode`, a fallback-aim closure, `clearAim()`.
- Delete `TouchAimDrag.swift` and `TouchAimDragTests.swift` (no open goal uses
  the type once touch-aim-drag-routing is dropped; grep `Goals/` again first).
- `BindingStore`: the touch defaults become empty and the `touch` JSON key
  stays. The app does not read a bindings file, so nothing migrates.
- Rewrite `TouchAdapterTests` and the touch cases of `InputParityTests` for the
  new scheme; keyboard and gamepad assertions stay.
- Rewrite the Touch, aim drag and Bindings text in
  docs/interfaces/host-and-input.md, with the control rules, and the touch
  adapter entry in PLAN.md.

Non-goals: `AppleHost`, HUD, worker, replay format. No virtual stick, no
left-handed layout.

## Control rules

- A finger's role (control, or world) is fixed when it lands. Fire, movement
  and one world finger are independent; further world fingers are ignored.
- Fire: `castPressed` once when the first fire finger lands, `castHeld` while
  any fire finger is down. A world touch never sets either.
- A button stays held until its finger lifts, even if the finger slides off. A
  world finger that slides onto a button never presses it. Two fingers on one
  control release it when both have lifted.
- Aim is the screen point of the last world touch, resolved through
  `cellResolver` on every tick (not once at event time), and it persists after
  the finger lifts.
- With no world touch yet, `castAim` is the fallback the host supplies
  (horizontally ahead of the witch), so it is never nil during play.
- Paint mode on: a world touch paints from touch-down (`paintPressed` once,
  `paintHeld` and `paintCell` following) and does not move the aim. Fire and
  movement keep working.
- Changing `paintMode` ends the current world touch.
- `reset()` drops fingers and pending edges and keeps the aim; later events for
  dropped touch ids do nothing. `clearAim()` returns to the fallback (the host
  calls it on new run, restart, level change and view resize).
- The adapter leaves `paintClicks` and `paintStrokes` empty: paint strokes have
  one path, the host's stroke queue.

## Acceptance

- A world touch of any duration never sets `castHeld` or `castPressed`.
- After `cellResolver` changes with no new touch event, `castAim` changes on the
  next tick.
- Before any world touch `castAim` equals the fallback; after a lift it
  persists; `clearAim()` restores the fallback.
- Fire held plus a second finger moving in the world updates the aim while
  `castHeld` stays true.
- With paint mode on, `paintPressed` fires once, `paintHeld` and `paintCell`
  follow the finger, and the aim does not change.
- Two fingers on one control release it only when both lift.
- After `reset()`, events from the old touch ids change nothing.
- `grep -rnE "TouchAimDrag|longPressTicks|touch:(leftThird|centerBottom|rightThird|longPress|drag)" Sources Tests AppleHost AppleHostTests docs INTERFACES.md PLAN.md`
  returns nothing outside cutover records.
- No UIKit type reaches SimulationCore, GamePresentation or the platform-free
  InputAdapters files.
- Nothing visible changes, so there is no showcase scenario and the visual check
  is recorded UNVERIFIED with that reason.

## Result

`TouchAdapter` now follows the fire-button control rules above. A host is to
send on-screen control fingers to `press`, `release` and `pulse`, and world
fingers to `handle`. A world finger never casts: it sets the aim, or paints when
`paintMode` is on. The aim is a screen point resolved on every tick, with `fallbackAim` and
`clearAim()` as above. The bottom zones, tap and drag painting, long-press
casting and `TouchAimDrag` are gone, the touch binding defaults are empty, and
`TouchAdapter` reads no bindings. docs/interfaces/host-and-input.md and PLAN.md
describe the new rules.

Checks: `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` passed
(5270 XCTest passed, 61 skipped, 67 Swift Testing tests passed, macOS and iOS
Simulator builds, warning gate).

No showcase scenario: nothing feeds the adapter, so nothing visible or playable
changes. The visual check is recorded UNVERIFIED for the same reason.

Unverified: touch behaviour on a device or in a running app, and the UIKit touch
bridge at run time (it is compiled only). Held-to-fire and the paint switch rest
on the assumptions under "Owner decision".

For touch-adapter-host-wiring: the adapter no longer has `viewSize`, so that
goal's instruction to set it is obsolete; the host sets `cellResolver` and
`fallbackAim`. The adapter emits no `paintClicks`, and of two paint taps between
ticks only the second press is kept, so the host's stroke queue has to place
material for every tap. `castAim` is filled on every tick, so a non-nil aim is
not a sign of casting.
