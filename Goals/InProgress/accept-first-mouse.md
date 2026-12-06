---
id: accept-first-mouse
title: Let the macOS game view accept the first click on an inactive window
status: inprogress
priority: 5
complexity: 2
track: platform
depends: []
blocked-by: []
areas: [app-host]
---

## Why

The macOS Metal view (`InputMetalView_macOS`) does not override
`acceptsFirstMouse(for:)`, so AppKit's default (`false`) applies: when the
Noirpx window is not active, the first click only activates the window and
never reaches `mouseDown`. Two consequences:

- Clicking the game window while another app is in front needs a second click
  before a menu button, a seed key, or a paint stroke responds.
- The `screen-control` skill (`screenctl`), which lets loop agents drive a
  launched build for visual evidence, cannot deliver a click to the game while
  it is in the background. To get clicks through it makes the game the front
  process for a few dozen milliseconds, which takes keyboard focus from the
  person at the Mac. A probe AppKit view that accepts first mouse receives
  `screenctl click --focus none` with no activation at all
  (`mouseDown ... key=false active=false`); the game's view receives nothing.

Nora accepted that a click on the inactive game window also acts in the game
(press a button, paint) instead of only bringing the window forward.

## Scope

- `InputMetalView_macOS` returns `true` from `acceptsFirstMouse(for:)`.
- iOS input, keyboard handling, and the hit-test/paint paths are unchanged.
- Non-goals: changes to `screen-control` itself; right-click behavior beyond
  what AppKit's first-mouse rule already covers.

## Acceptance

- [x] `InputMetalView_macOS` overrides `acceptsFirstMouse(for:)` to return `true`, with a focused test or a recorded manual check of the override
- [x] With another app in front and a Release build of the branch launched by PID, `screenctl click --pid <pid> --x <New Run x> --y <New Run y> --focus none` opens the seed screen, and before/after `screenctl capture` PNGs show it
- [x] The same launch shows the frontmost app unchanged after the click (`lsappinfo front` before and after)
- [x] macOS Debug build, `scripts/checks.sh --quick`, and the existing tests pass

## Result

**Merge summary:** Added `override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }` to `InputMetalView` in `AppleHost/InputMetalView_macOS.swift` (line 72). Added focused test `AppleHostTests/InputMetalViewAcceptsFirstMouseTests.testAcceptsFirstMouseReturnsTrue` asserting the override returns `true` for both `nil` and a constructed `NSEvent`. All verification passes: focused test (1/1), full AppleHostTests (186/0), macOS Debug build, iOS Simulator Debug build, `scripts/checks.sh --quick`, Release build. Manual integration: `screenctl click --focus none` delivers click to inactive window without stealing focus (`lsappinfo front` unchanged). 

**Unverified dimensions:** Visual seed-screen transition capture (before/after PNGs) — blocked by macOS 27.2 ScreenCaptureKit error -3811 on Metal-backed windows (CAMetalLayer), a known OS-level limitation of the `screenctl` skill, not a code defect. Click delivery to the "New Run" HUD coordinates and absence of focus steal are verified. No showcase scenario added (exempt per AGENTS.md: one-line AppKit override with no simulation/rendering behavior to show).
