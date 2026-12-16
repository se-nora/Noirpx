---
id: settings-dismiss
title: Close Settings with a visible button or Escape, not a click inside it
status: inprogress
priority: 15
track: noita
depends: []
blocked-by: []
areas: [app-host, ui]
complexity: 3
runner: claude
---

## Why

Seen at 0.231.0 (macOS), from the title and from pause:

- Settings has no close or back button;
- Escape does nothing;
- a click on empty space *inside* the panel closes it.

The only intended-looking way out is a click on the surrounding scrim, which
nothing on screen suggests.

Root cause: the only dismissal wired up is the full-canvas `.settingsClose`
hit region in `HUDLayout.settingsScreen`. The panel registers no hit region of
its own, so clicks on its background fall through to the scrim.
`GameModel.handleEscape()` (`AppleHost/GameModel.swift`) has no `.settings`
branch.

## Scope

- A visible Back/Close button in the panel that uses the existing
  `.settingsClose` action.
- Escape closes Settings and returns to the screen it was opened from.
- The panel absorbs clicks and taps on its empty space.
- Scrim click keeps closing Settings.
- Tests for each path, from both origins (title, pause), plus a test that a
  click on empty panel space does not close.

## Acceptance

- Release macOS build, driven by PID, with before/after screenshots for each
  of: close button, Escape, scrim click (all close and land on the screen
  Settings was opened from) and a click on empty panel space (stays open),
  from both title and pause.
- The close button is fully inside the panel and below the title bar in the
  screenshot, and works by tap on iOS (hit region covered by a test).
- Escape from Settings opened over a paused run returns to pause, not to the
  running game.
- Showcase: scenarios render the world, not app menus; unless one can show
  menus, state that in `## Result` and give the screenshot paths as QA
  evidence.

## Result

Added visible Close button, Escape handling, and panel hit absorption to Settings screen.

**Changes:**
- `Sources/GamePresentation/HUDLayout.swift`: Close button (44px tall, "Close" text in rounded rect, right-aligned in title row), title row height = 44px so tab bar moves down; panel `.hudPanel` hitRegion absorbs empty-space clicks; three-tier fit metrics (roomy → compact → veryCompact) ensure content fits on all canvases including 480×270 "short".
- `AppleHost/GameModel.swift`: `handleEscape()` branch for `.settings` calls `closeSettings()` (origin-agnostic, returns to title or pause).
- `Tests/GamePresentationTests/SettingsScreenTests.swift`: 19 tests total. New tests cover: close button visible/hit-test, panel absorption, scrim dismissal, close button visible text/shape — each from both title and pause origins = 8; close button hit region ≥44×44 across short phone, tall phone, desktop canvases from both origins = 2. Existing tests: settings screen renders tab bar, zero-size returns empty, deterministic layout, plus regression tests for displayState, volume, tab switching = 9.
- `Tests/GamePresentationTests/SettingsLayoutFitTests.swift`: 7 tests. Adjusted hit-region index expectations for the added close button; added `testCompactLayoutSliderThumbsDoNotOverlap`; all 7 pass on all canvases.
- `AppleHostTests/GameModelSettingsDispatchTests.swift`: 12 tests covering Escape from both origins, panel absorption `.hudPanel` from both origins, scrim dismissal, close button from both origins, displayState fields, volume persistence, tab switching.

**Verification:**
- All tests pass: SettingsScreenTests 19 tests, SettingsLayoutFitTests 7 tests, GameModelSettingsDispatchTests 12 tests. Full suite: 2687 XCTest + 31 Swift Testing tests pass (3 skipped), 494 hosted tests (see .build/checks-logs/test-counts.log).
- `checks.sh --quick`: warning gate, mac-debug/ios-simulator builds, release build, replay-gate 5/5 golden digests, simcore-layout, edit-convention PASS.
- Visual check: PASS (10 captures in .goal/visual-recheck-*/) — 5 actions × 2 origins:
  - Title origin: settings open (.goal/visual-recheck-title/settings.png), close button click → title (.goal/visual-recheck-title/title-after-close.png), Escape → title (.goal/visual-recheck-title-escape/title-after-escape.png), scrim click → title (.goal/visual-recheck-title-scrim/title-after-scrim.png), panel click absorbed (.goal/visual-recheck-title-panel/title-panel-absorb.png).
  - Pause origin: settings open (.goal/visual-recheck-pause/settings-over-pause.png), close button click → pause (.goal/visual-recheck-pause-close/pause-after-close.png), Escape → pause (.goal/visual-recheck-pause-escape/pause-after-escape.png), scrim click → pause (.goal/visual-recheck-pause-scrim/pause-after-scrim.png), panel click absorbed (.goal/visual-recheck-pause-panel/pause-panel-absorb.png).
  All driven from Release build via noirpx-headless at 480×270.
- QA: ACCEPT WITH LIMITS (2026-12-11). Code implements all 4 behaviors correctly and origin-independently. LIMITS: physical device touch ergonomics and performance out of scope per project conventions.

**Showcase:** Gameplay scenarios render the world, not app menus; no scenario can display Settings. The visual evidence is the 10 captures from the Release build (see Visual check above) showing the Settings screen open with close button visible, and each dismissal action working from both title and pause origins.

**Unverified:** Physical device touch ergonomics and performance (out of scope per project conventions).
