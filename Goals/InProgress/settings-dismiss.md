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

Settings now has a visible Close button, Escape closes it back to the screen it
was opened from (title or pause, without resuming the run), and a click or tap
on empty panel space no longer closes it. The scrim click still closes it.
VoiceOver keeps a single Close element.

Verification:

- Focused suites 67 passed; `checks.sh --quick` exit 0 (3338 XCTest, 47
  skipped, 32 Swift Testing, 0 warnings).
- Red on main: `run-unit-tests.py --filter SettingsScreenTests` with the
  branch's test file on `main` fails
  `testCloseButtonPresentAndHitTestReturnsSettingsClose` ("1" is less than
  "2") and `testPanelHitRegionAbsorbsClicks` ("0" is not "1"). The Escape fix
  has no red-on-main run: its tests are hosted app tests, and `main` has no
  `.settings` branch in `handleEscape()`.
- Visual check PASS on a Release macOS build, headless
  (`scripts/noirpx-headless`). The tick did not change across any pause-origin
  action.
- Code review APPROVE, QA ACCEPT WITH LIMITS, PO ACCEPT.

Showcase: scenarios render the world, not app menus, so none is added. The QA
evidence is these screenshots under
`/Users/nora/Noirpx-worktrees/settings-dismiss/build/launch/` (removed with the
worktree after the merge):

| Action | From title (before, after) | From pause (before, after) |
|---|---|---|
| Close button | `s1-title-open/settings.png`, `s1-title-open/after-close.png` | `p-pause-a/before-close.png`, `p-pause-a/after-close.png` |
| Escape | `s1b-title-escape/settings.png`, `s1b-title-escape/after-escape.png` | `p-pause-b2/before-escape.png`, `p-pause-b2/after-escape.png` |
| Scrim click | `s1c-title-scrim/settings.png`, `s1c-title-scrim/after-scrim.png` | `p-pause-c2/before-scrim.png`, `p-pause-c2/after-scrim.png` |
| Empty panel click (stays open) | `s1d-title-inside/settings.png`, `s1d-title-inside/after-inside.png` | `p-pause-d2/before-inside.png`, `p-pause-d2/after-inside.png` |

Unverified:

- The first delivery attempt ran the hosted app tests: 662 tests, 1 failure,
  `HeadlessStateRouteTests` route `explosion-brush` ended "died" instead of
  "playing". The route takes a random seed and never opens Settings. It did not
  reproduce on this branch or on `main` (3 runs and 1 traced run each, plus 40
  traced runs on `main`, 3 of which lost 15 or 16 health during the first
  wait). What killed the player in the failing run is not established.
- Click routing in a real window (all captures were headless).
- No iOS build, simulator tap or device touch.
- No test reaches the tightest of the three layout fit levels.
- Performance was not measured.

Follow-ups: `settings-scrim-explicit-role`,
`headless-explosion-brush-route-seed`.
