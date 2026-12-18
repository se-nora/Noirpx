---
id: camera-title-bar-clearance
title: Keep the character visible below the title bar at the world's top edge
status: inprogress
priority: 28
track: noita
depends: []
blocked-by: []
areas: [renderer, app-host]
runner: claude
complexity: 4
---

## Why

Seen at 0.231.0 (macOS), New Run, seed 1: the character spawns about one cell
below the window title bar, and one jump (`w`) hides most of the body behind
it. The top of the spawn chamber is never visible.

Root cause: the world is drawn edge to edge under the title bar
(`HostView` `.ignoresSafeArea()`), and the camera clamp in `FixtureViewport`
(applied in `AppleHost/MetalRenderer.swift`) keeps the view inside the world
bounds without counting the safe-area inset. At the world's top edge, the
first rows of the world are therefore always covered. Away from the edges the
character is centered and unaffected. The same applies to an iOS status bar
or notch.

Not part of this defect: the view staying still while the character walks near
the left or top edge, and the character appearing in the top-left corner. That
is the intended world-bounds clamp (PLAN.md, camera bounds) combined with a
spawn at the leftmost open cell.

## Scope

- The camera accounts for the safe-area inset, so the world's top row can be
  seen below it (for example by letting the view extend above the world by the
  inset, or by drawing the world inside the safe area). Record the choice in
  PLAN.md.
- Aim and paint mapping from pointer to world cell stays consistent with what
  is drawn.
- The simulation is unchanged, including the streamed run's focus clamp;
  seeded replays stay identical.
- Tests for the viewport with non-zero insets at the top edge and in the
  middle of the world, and for the pointer-to-cell round trip.

## Acceptance

- Release macOS build, New Run, seed 1: screenshots at spawn and during a held
  jump show the whole character below the title bar.
- A screenshot with the character far from every world edge shows it centered
  as before.
- Painting at a clicked point lands under the cursor at the top edge
  (screenshot).
- Cave Run and the streamed run (`-noirpx.settings.debug.streamedRun`) both
  covered.
- Showcase: scenarios use a fixed camera without window chrome; unless one can
  show the inset, state that in `## Result` and give the screenshot paths as
  QA evidence.

## Result

The camera clamp in `FixtureViewport` now lets the view run past a world edge by the safe-area inset (converted to whole cells, rounded up, measured past the letterbox margin), so at the world's top the first world row is drawn just below the title bar, status bar or notch. Only the clamp changes; scale, the 509 long edge, `LightingPass.projectionCamera`, HUD and simulation (including the streamed focus clamp and seeded replays) are unchanged. The renderer passes per-frame drawable insets (`MetalRenderer.drawableSafeAreaInsets`) and shares the one viewport with input, so pointer-to-cell mapping stays consistent; the band above the world maps to no cell. The streamed unloaded-fill is clipped to the world bounds (`UnloadedChunkFill.unloadedChunks`) so the band is dark cave background, not magenta. The choice and the rejected alternative (drawing the world inside the safe area) are in PLAN.md "Camera clamp and safe area"; docs/interfaces/host-and-input.md, hud.md and docs/game-states.md are updated.

Tests: FixtureViewportTests (top edge, mid-world, reference clamp over more than 1000 combinations), InputViewportTests (round trips, band gives nil), UnloadedChunkFillTests, MetalRendererTests (worldViewport insets for runs, zero for scenarios).

Verification: code review APPROVE; focused GamePresentation tests 1079 passed, 3 skipped; `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` exit 0 (3621 xctest passed, 47 skipped, 65 swift-testing passed, warning gate passed); xcodebuild Release build-for-testing OK and AppleHostTests/MetalRendererTests 19 tests, 0 failures. Red on main: `python3 scripts/run-unit-tests.py --filter TitleBarClearanceRedTests --scratch-path .build` gives `TitleBarClearanceRedTests.swift:20: error: testTopWorldRowClearsTitleBar : XCTAssertGreaterThanOrEqual failed: ("0.5") is less than ("56.0")`. The red test lives only in a detached main worktree; the branch carries the viewport tests above. The full delivery checks run in merge-goal.sh.

Screenshots (headless, 2686x1534, manifest safeAreaInsets top 32 pt at scale 2, so the band is the inset rounded up to whole cells, about 68 px at scale 2, and covers the region the title bar covers; the capture itself does not draw the title bar), QA evidence paths:

- build/launch/cave-seed1-spawn/spawn.png: Cave Run seed 1 spawn, empty dark band of about 68 px, world top edge about row 68, whole character below it.
- build/launch/streamed-spawn/streamed-run.png: streamed run spawn, camera clamped at the top, band mean RGB 2,3,5, min G/R 1.33, not magenta.
- build/launch/cave-jump-2/after-walk-left.png: after walking left, band still dark, character at the far left.

build/launch/cave-seed1-spawn/jump.png is identical to spawn and does not show a jump.

Showcase: no scenario added. Scenarios use a fixed camera with zero inset and no window chrome, so none can show the inset (`MetalRenderer.worldViewport` passes zero for scenarios; pinned by testWorldViewportIgnoresInsetsForScenarios). Scenario playback with a fixed camera clamped at the world's top therefore still sits under a title bar; that is deliberate parity with the headless scenario render.

Accepted behavior: the camera snaps by n rows when the inset changes (full-screen toggle, rotation, first frame).

The first delivery run failed only on HeadlessStateRouteTests.testEveryRouteReachesItsScreen: scripts/headless-states/died.script pours lava with fixed window-pixel drags at the spawn, which now sits one title-bar inset band lower. The drags were shifted by the band (y 35 to 67 at scale 1, 70 to 134 at scale 2); the died route reached the died screen at both scales (build/launch/died-fix1/died.png and build/launch/died-fix1-s1/died.png, lava-filled top-left chamber, cause: lava) and the focused route test passed (log .goal/route-test.log).

Unverified:

1. Headless capture draws no window chrome, so nobody saw the real title bar over the band; clearance rests on the manifest inset and unit tests.
2. No screenshot of a held jump; the "below the title bar" claim covers spawn only (key w, up, space left y unchanged at spawn headless).
3. No screenshot of the character centered far from every world edge (unit tests only).
4. No screenshot of painting at the top edge (InputViewportTests round trips only).
5. No before/after capture on main.
6. iOS status bar, notch, home indicator, left/right/bottom insets are unit-tested only, with no device or simulator check, and no performance claim.
7. The inset-change camera snap was not observed in the app.
8. docs/interfaces/world-streaming.md:767 still says the reveal is clamped as the renderer clamps it (differs by at most n rows).
9. AppleHost app builds are left to merge-goal.sh.

Follow-up suggestion: a headless route that holds keys for a number of ticks and injects a click at a pixel, so jump and paint states can be captured.
