---
id: touch-sibling-goals-reconcile
title: Reconcile touch and input sibling goals with the landed TouchAdapter
status: planning
priority: 43
complexity: 3
track: infra
depends: [touch-adapter]
blocked-by: []
areas: [input-adapters-ios, input-adapters]
runner: claude
---

## Owner decision (2026-12-23)

Nora: firing on iPhone is a button. Touching the game world does not fire, and
holding a finger still does not fire.

Assumed until she says otherwise: the fire button is held to fire, the existing
movement buttons stay, a world touch sets the aim, and a paint switch turns
world touch back into placing material. No virtual stick.

This answers the one owner question below: do not ask it again. Apply the
decision to the touch goals (including touch-adapter-host-wiring, which must
drop long-press casting, and touch-aim-drag-routing), then remove their
`blocked-by` on this goal.

## Why

touch-adapter landed a platform-free `TouchAdapter` with a scheme that differs
from what the queued touch goals assume: bottom-30% left/centre/right zones
(move left, jump, move right), and world gestures (tap -> paint click, drag past
a 10-point slop -> paint, long press of 21 ticks -> cast), with `cellResolver`
and `viewSize` as settable properties and only a UIKit bridge under
`#if os(iOS)`. Dispatching the sibling goals as written would build a second,
conflicting control scheme, or repeat work that exists. It shares files with
input-sibling-goals-reconcile (areas `input-adapters`), so the two never run
together.

## Scope

Goal-file edits only (refinement), no source changes. The landed behaviour is in
`Sources/InputAdapters/TouchAdapter.swift`, `TouchInput.swift`,
`TouchAdapterUIKit.swift` and docs/interfaces/host-and-input.md (Touch).

Two control schemes now exist on paper. touch-virtual-stick, touch-aim-drag and
touch-cast-button (and their parent touch-wand-casting) describe a left-half
stick, a right-half aim drag, a cast button, a paint-mode toggle and a layout
mirror. The landed adapter uses bottom thirds plus long-press casting and
drag-to-paint. The reconcile pass lists both side by side (zones, move, jump,
aim, cast, paint, left-handed support) and puts ONE question to the project
owner (Nora): keep the landed scheme, keep the half-screen scheme, or merge
them. It does not rewrite those four goals quietly; it records the question and
the choice in them once Nora answers, and until then fixes only the statements
that are plainly false against main.

Per file:

1. Goals/Todo/touch-virtual-stick.md: the left-half stick zone (~line 23), the
   `#if os(iOS)` types (~29), the `setKeyboard` wiring (~31) and the separate
   `TouchVirtualStick.swift` overlap the landed bottom-thirds zones and the
   platform-free core.
2. Goals/Todo/touch-aim-drag.md: the right-half aim zone (~23) conflicts with
   drag-to-paint and long-press cast; "aim persists after lift" (~24) differs
   from the adapter, where `castAim` clears when the cast ends; the init
   closure (~25) is now the `cellResolver` property.
3. Goals/Todo/touch-cast-button.md: the cast button, paint toggle and layout
   mirror sit on top of the same choice; its `depends` and paint-mode text
   must follow the answer.
4. Goals/Todo/touch-wand-casting.md: the Why (~17) says no touch goal
   delivers casting; long-press casting exists now, and the acceptance
   (~32) names the half-screen scheme.
5. Goals/Todo/gamemodel-adapter.md: "Pass closure to `TouchAdapter` init"
   (~49) becomes setting `cellResolver` and `viewSize`; the overlap with
   touch-adapter-host-wiring (~57) is split: host wiring owns view
   forwarding, `viewSize` and `cellResolver`, this goal owns ticking.
6. Goals/Todo/integration-tests.md: lines ~22 and ~31-33 ask for
   `TouchAdapterTests` and its tests, which exist; "hold > 0.35s" is 21 ticks.
7. Goals/Todo/input-controls.md: "No platform types (NSEvent, UITouch,
   GCController) in SimulationCore or InputAdapters" (~48) becomes: allowed
   only in the `*AppKit` / `*UIKit` bridge files under `#if`; the Phase 2
   TouchAdapter line (~32) describes the landed core plus bridge.
8. Goals/Planning/input-sibling-goals-reconcile.md: item 7 (~47) still lists
   touch-adapter as queued; drop it from that list.
9. Goals/Todo/deprecate-gameplayinput.md: line ~40 says the views forward to
   `TouchAdapter` through `GameModel`; that is touch-adapter-host-wiring.
10. Goals/Todo/character-paint-input-ios.md: its premise (paint mode from
    touch-cast-button, `paint(touch)` in `InputMetalView_iOS`) is stale once
    touch-adapter-host-wiring lands; restate it against the adapter's
    drag-to-paint, or add the dependency.

## Acceptance

- Each file listed has its stale statements fixed, or the goal is split or
  dropped with a recorded reason (a dropped goal follows the Dropped rules).
- touch-virtual-stick, touch-aim-drag, touch-cast-button and touch-wand-casting
  carry the side-by-side comparison and the single owner question; none is
  rewritten to either scheme before Nora answers.
- No Todo goal names `TouchAdapter` init parameters, `#if os(iOS)` around the
  whole adapter, or a wall-clock long press as current behaviour.
- `goalq.py validate` passes.

## Result

Written at delivery.
