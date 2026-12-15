---
id: menu-vitals-hidden
title: Hide the in-game vitals bars on menu screens
status: inprogress
priority: 34
track: noita
depends: []
blocked-by: []
areas: [hud, ui]
complexity: 2
---

## Why

Seen at 0.231.0 (macOS): a lone `MP` bar shows at the top right of Settings,
opened from the title (no run exists) and from pause (where HP, LV and FL
vanish and only MP stays).

Root cause: `HudBar` (`Sources/GamePresentation/HudBar.swift`) renders in
every screen state and relies on missing meters to skip rows.
`DisplayListState.manaPool` has a default value, so MP always draws; the title
screen merely paints over it. `HudBar`'s own comment says it is "drawn
whenever the in-game HUD is".

## Scope

- Make `HudBar` draw only when an in-game HUD is on screen, decided from the
  screen state, not from which meters happen to be nil. Check the other
  in-game components in `GameUI.standard` for the same leak.
- Pause and death summary keep the dimmed vitals they show today.
- A test that loops over the menu screen states (title, seed entry, settings,
  slot picker) and asserts no vitals items in the display list.

## Acceptance

- Release macOS build: screenshots of Settings from title and from pause show
  no `HP`/`MP`/`LV`/`FL` bar.
- Screenshots of play, pause and death summary still show the four bars.
- The display-list test passes.
- Showcase: scenarios render the world, not app menus; unless one can show
  menus, state that in `## Result` and give the screenshot paths as QA
  evidence.

## Result

`HudBar` now draws only in an in-game HUD context. A pure helper `HudBar.isInGameHudContext(state:)` is false on the title, seed entry, settings (including settings opened from pause, where `pauseOpen` stays true), slot picker and sandbox list, and `renderScaled` zeroes the frame there. The pause overlay alone and the death summary keep their dimmed vitals. No visual-style change, no new `DisplayListState` fields, no default changes. `docs/interfaces/hud.md` updated.

Evidence:
- Test `GameUITests.testMenuScreensHideVitalsBars`: 7 menu states show no HP/MP/LV/FL and an empty HudBar display list; playing, pause overlay and death still draw the four bars. RED ON MAIN: `cd /Users/nora/Noirpx-worktrees/menu-vitals-hidden-redcheck && python3 scripts/run-unit-tests.py --filter GameUITests --scratch-path .goal/build-red` -> `DisplayListTests.swift:554: error: testMenuScreensHideVitalsBars : XCTAssertEqual failed: ("["HP", "MP", "LV", "FL"]") is not equal to ("[]") - title: no vitals on a menu screen` (1 failed, 8 passed).
- `scripts/checks.sh --quick`: 3168 xctest passed, 31 swift-testing passed, warning gate PASS.
- Code review (opus): APPROVE, no findings. QA (sonnet): ACCEPT.
- Release screenshots (headless), under `/Users/nora/Noirpx-worktrees/menu-vitals-hidden/build/launch/vitals-1/`: `settings-title/settings.png` and `paused/settings-from-pause.png` (no vitals); `cave-run/cave-run.png` (four bars), `paused/paused.png` and `died/died.png` (four bars, dimmed).

Showcase: no scenario added. Showcase scenarios render the world, not menu screens, so none can show this change; the screenshots above are the evidence.

Not verified: dimming level judged by eye, not measured; Settings reached from the death screen was not driven; seed entry, slot picker and sandbox list covered by the unit test only (no screenshots); no physical device.
