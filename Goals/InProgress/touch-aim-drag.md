---
id: touch-aim-drag
title: Touch right-half drag for cast aim (iOS)
status: inprogress
priority: 42
complexity: 4
track: platform
depends: [input-adapters-module, input-snapshot-contract]
blocked-by: []
areas: [input-adapters-ios]
runner: claude
group: touch-wand-casting
---

## Why

iOS needs a cast-aim gesture equivalent to macOS mouse movement. The right half of the screen becomes an aim zone: dragging updates `castAim` continuously toward the touch point in world space, so the player can aim before pressing the cast button. This is the aim half of the move/aim/cast split.

## Scope

Create `Sources/InputAdapters/TouchAimDrag.swift`:

1. **Zone definition** — right half (x ≥ 0.5 × width) is the aim zone; touches here update aim, not paint or move
2. **Aim output** — on touch move in aim zone, convert touch point to `CellPosition` via the provided viewport closure and set `castAim`; on touch lift, keep last aim (do not clear)
3. **Viewport conversion** — accept `(CGPoint) -> CellPosition?` closure in `init`; host (`InputMetalView_iOS`) supplies viewport-based mapping
4. **InputSnapshot fields** — populate `castAim` every tick while a touch is active in the aim zone; leave `horizontal`/`jump`/`castHeld` unchanged from previous snapshot
5. **Edge/level tracking** — `tick(previous:)` pattern; aim follows finger continuously, no rising edge needed for aim itself
6. **reset()** — clears `castAim` to nil and active touch state
7. **No UIKit in GamePresentation/SimulationCore** — touch types inside `#if os(iOS)` boundary only

Wire into `GameModel.setCastAim(_:)` via the host (`InputMetalView_iOS` → `onAim` callback, existing path).

## Acceptance

- `TouchAimDrag` compiles for iOS only (`#if os(iOS)`)
- `tick(previous:)` returns valid `InputSnapshot` with `castAim` populated from touch position
- Unit test: `testTouchAimDrag_aimFollowsFinger` — drag across right half → `castAim` updates to cells under finger; left-half touch does not change `castAim`
- Unit test: `testTouchAimDrag_aimPersistsAfterLift` — touch ends → `castAim` retains last value
- No UIKit types leak into `SimulationCore` or `GamePresentation`
- Right-half drag does not trigger paint or castHeld

## Result

Delivered a first slice only: the unrouted, platform-free `TouchAimDrag` component (`Sources/InputAdapters/TouchAimDrag.swift`) and its tests (`Tests/InputAdaptersTests/TouchAimDragTests.swift`, 10 tests including `testTouchAimDrag_aimFollowsFinger` and `testTouchAimDrag_aimPersistsAfterLift`), plus one "Aim drag (not routed)" sub-bullet in `docs/interfaces/host-and-input.md`. Nothing in the app uses it yet. Wiring to `GameModel.setCastAim` / `onAim` and the in-app behaviour "right-half drag does not paint or cast" are not delivered; both moved to `Goals/Planning/touch-aim-drag-routing.md`, blocked by `touch-sibling-goals-reconcile`.

Why a slice: the goal text (iOS-only right-half aim zone, aim kept after lift) conflicts with the landed `TouchAdapter` (bottom-30% thirds, tap or drag paints, 21-tick long press casts, `castAim` only while `castHeld`), and no owner decision on the touch scheme exists. The component is reversible and decides nothing about composition.

Deviations from the goal text:
- Platform-free instead of `#if os(iOS)`: matches the landed split where only the UIKit bridge is iOS-only, and lets the type be tested on macOS. It compiles on macOS and iOS (both app builds succeeded).
- A settable `cellResolver` (and `viewSize`) instead of an init closure, like `TouchAdapter`.
- "Right-half drag does not trigger paint or castHeld" holds for the component alone (`tick` replaces only `castAim`; `testTouchAimDrag_tickOnlyReplacesCastAim`). With `TouchAdapter` still active in the right half it is not true in the app.
- Keeping the aim after the finger lifts differs from `TouchAdapter`, which clears `castAim` when the cast ends. Which rule wins is undecided until the owner answers `touch-sibling-goals-reconcile`.

Drop rule: if the landed scheme is kept, drop `touch-aim-drag-routing` and delete `Sources/InputAdapters/TouchAimDrag.swift` and `Tests/InputAdaptersTests/TouchAimDragTests.swift`.

Stale pointers left for `touch-sibling-goals-reconcile` (sibling edits were out of scope): `Goals/Todo/touch-cast-button.md` (lines 23, 35) and `Goals/Todo/touch-wand-casting.md` (line 24) say `setCastAim` is already wired from `touch-aim-drag`, which is no longer accurate; the reconcile goal's item 2 points at `Goals/Todo/touch-aim-drag.md`, which now lives in `Goals/Merged/`.

Checks: `TouchAimDragTests` 10 passed; `TouchAdapterTests` 18 passed; `InputAdapterFactoryTests` 6 passed; `NOIRPX_WARNING_GATE=1 scripts/checks.sh <wt> --quick` exit 0 (3767 XCTest passed, 47 skipped, 0 failed; Swift Testing 65 passed; macOS and iOS Simulator builds succeeded; warning gate PASS, only the baselined AppIntents warning). `rg TouchAimDrag Sources AppleHost` hits only the new file; no UIKit, AppKit, `#if os` or clock in it. Code review APPROVE (two optional extra tests deferred: `ended`/`cancelled` of an ignored id while the aim touch is down; the same id beginning again inside the zone). QA PASS-WITH-GAPS (gaps listed above); PO ACCEPT.

QA ran; visual check recorded UNVERIFIED: the type is unrouted, `rg -i touch docs/game-states.md scripts/headless-states/` has no hits, so no visible criterion can be driven and there are no captures. Showcase scenario skipped: nothing consumes the type, so no scenario can exercise it. App launch skipped for the same reason (`checks.sh --quick` built both apps).

UNVERIFIED: how the gesture feels in the app or iOS Simulator; a real `UITouch` stream; behaviour on resize, camera movement and backgrounding; how the aim composes with `TouchAdapter`'s long-press aim.
