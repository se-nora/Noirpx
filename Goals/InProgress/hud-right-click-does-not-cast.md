---
id: hud-right-click-does-not-cast
title: A right-click on a HUD control never casts into the world
status: inprogress
priority: 5
track: noita
depends: []
blocked-by: []
areas: [input-adapters-macos, app-host]
complexity: 2
runner: claude
---

## Why

A left press that lands on the HUD never reaches the world, but a right-click on a HUD
control still casts. The same click goes to two different places depending on the button.

## Scope

- In the macOS input view, a right `mouseDown` whose position hits a HUD region is
  consumed: it neither casts nor activates the control, and the drag and up of that press
  are swallowed too.
- Right-clicks on the world during a run still cast.
- If the iOS cast path has the same issue, record it as a separate goal.

## Acceptance

- A macOS host test, first shown failing on `main`: during a run, a right
  `mouseDown`/`mouseUp` on a HUD control produces zero cast calls (spy on the cast
  callback) and does not change model state.
- The same test: a right-click on the world during a run still produces at least one cast
  call.
- In Settings opened from the pause menu, a right-click on a slider changes no volume and
  casts nothing.
- Existing host tests pass unmodified.
- `## Result` says whether a showcase scenario fits; expected: none, because it is an
  input-routing change with no simulation effect.

## Result

A macOS right press that begins on a HUD region (checked with `hudTag(for:)`) is now
consumed by the HUD: it neither aims nor casts, activates no control, and its drag and
release are swallowed too, wherever they end. A right press that begins on the world still
aims and casts, including when it is released over the HUD. `AppleHost/InputMetalView_macOS.swift`
holds the press owner in `hudOwnsRightPress` (reset when the view moves to a window and
when the window resigns key); the left-button path is unchanged. `docs/interfaces/hud.md`
and `docs/interfaces/host-and-input.md` describe the rule.

Evidence: three new host tests in `AppleHostTests/HeadlessHostTests.swift` (126 added
lines, none removed, existing tests unmodified). RED ON MAIN:
`python3 scripts/hosted-test-watchdog.py ... xcodebuild ... test-without-building
-only-testing:AppleHostTests/HeadlessHostTests/<the 3 tests>` on a detached main worktree
with only the new test file copied in -> `HeadlessHostTests.swift:493: error:
testARightClickOnAHudControlDuringARunNeverCastsButOnTheWorldItDoes : XCTAssertEqual
failed: ("[true, false]") is not equal to ("[]")` (`Executed 3 tests, with 6 failures`).
With the fix: hosted `AppleHostTests/HeadlessHostTests` + `InputMetalViewAcceptsFirstMouseTests`
-> `Executed 19 tests, with 0 failures`; `NOIRPX_WARNING_GATE=1 scripts/checks.sh
<worktree> --quick` -> exit 0. Visual check PASS (headless Release): a right-click on the
Erase swatch leaves Sand selected with no cast readout, a held world right press shows the
`cd7` cast readout, a right-click on the Master slider leaves it at 100%.

Showcase scenario: none fits. This is an input-routing change with no simulation effect,
so there is nothing for a time-boxed scenario to show.

iOS: no follow-up goal. The iOS input view has no right button and hit-tests the HUD
first, so it cannot cast from a HUD touch; this was read from the code, not run.

Not verified: real AppKit right-button, trackpad two-finger click and control-click events
(the tests and the visual check drive synthesized view calls); the `hudOwnsRightPress`
resets on window move and key resign have no test; the Settings screenshot cannot show a
volume change (Master was already 100%) and the no-volume-change assertion also held on
main, so the Settings test guards "casts nothing"; the cast in the visual check is seen as
a cooldown readout, not a projectile; no iOS build and no physical device.
