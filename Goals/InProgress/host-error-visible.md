---
id: host-error-visible
title: Host errors are readable without the debug panel
status: inprogress
priority: 40
track: infra
depends: [level-request-failure-fail-closed]
blocked-by: []
areas: [app-host, hud]
runner: claude
complexity: 4
---

## Why

PLAN.md pillar 4 (run structure): a failure the run cannot recover from is
reported explicitly. The host error message (`GameModel.errorMessage`) is drawn
only as the last row of the debug panel (`DebugPanelComponent.lines`,
`Sources/GamePresentation/InGameComponents.swift`), so a player with the panel
closed sees nothing. A failed next-level build hides the problem by opening
the panel itself (`handleNextLevelFailed` sets `debugPanelOpen = true`), which
also covers the sanctuary panel (`SanctuaryPanel.isSanctuaryUncovered` needs a
closed debug panel) and will do so for the failed sanctuary exit of
`sanctuary-exit-failure-fail-closed`.

## Scope

- A new `HostErrorBannerComponent` in `Sources/GamePresentation/InGameComponents.swift`,
  added in `GameUI.standard` after `WandAssemblyPanelComponent` and before
  `SandboxPlaybackComponent`: one line in `HUDPanelStyle.error` via
  `HUDPanelLine.panel`, cut to fit by `HUDLayout.fittedLine`, top-centre inside
  the safe area, at most the safe width minus `HudBar.rowWidth` plus padding on
  each side (symmetric) so it never reaches the `HudBar` or the touch-control
  corners. It has no hit regions: taps pass through.
- It draws while `state.errorMessage` is non-empty, `HudBar.isInGameHudContext`,
  `!state.runEnded` and no sandbox playback is active. It sits under the death,
  crafting, pause and settings screens.
- The error row leaves `DebugPanelComponent.lines`: the banner draws in every
  state the panel does, so one source shows the message. Update the doc comments
  that describe the panel's content.
- `AppleHost/GameModel.swift`: `handleNextLevelFailed` no longer sets
  `debugPanelOpen = true`. The message, its clearing on run start and its
  last-writer-wins rule are unchanged; the `errorMessage == nil` input guards
  (flask, paint, dig) are unchanged.
- `HUDRender`: `RunScene` gains `errorMessage: String?` passed through
  `buildState`, and `UICatalog.entries()` gains two entries: `host-error`
  (default 1343x767 canvas, the text "Next level failed. Start a new run.",
  debug panel closed) and `host-error-phone` (`phoneCanvas`, touch controls on,
  the safe-area insets the phone entries use, a long "Metal frame failed: ..."
  message that shows the cut-off).
- `docs/game-states.md`: one line saying host errors show top-centre during play.

Non-goals: showing `errorMessage` on the title, settings or death screens;
failures where nothing can draw (renderer init, HUD texture); a dismiss button,
a timeout, or merging with `statusError` (the save/load line); message wording;
accessibility elements; moving the renderer's non-fatal "using CPU lighting
fallback" warnings out of `errorMessage` (they would now show as a banner;
file a follow-up goal for that).

## Acceptance

- `GamePresentationTests` (`StandardHUDTests`): with `errorMessage` set, the debug
  panel closed and an in-game HUD context, the display list holds a text run in
  `HUDPanelStyle.error`; on the phone canvas the banner frame lies inside the
  safe area and overlaps none of the `HudBar`, wand slot strip and touch-control
  frames. It is absent when `runEnded`, on the title, in settings and during
  sandbox playback. The debug panel's lines no longer contain the error
  (`testDebugPanelShowsTheErrorAndFormatsFPS` updated accordingly).
- `AppleHostTests/LevelBuildFailureTests`: after a failed next-level build the
  error message is set and `debugPanelOpen` is false (the existing assertions
  that expected true are updated); the other tests there still pass.
- `UICatalogTests`: both new entries draw a text run in `HUDPanelStyle.error`
  with `debugPanelOpen == false`. The `debug-panel` picture and the
  `CaveRunDisplayListPinTests` pins are unchanged.
- `HUDRender --catalog <dir>` writes `host-error` and `host-error-phone`
  pictures; open them and say what they show. Their paths are in the QA evidence.
- A macOS Release `--headless` run that reaches a play state and sets an error
  shows the banner with the debug panel closed (path in the QA evidence);
  `## Result` names it unverified if the error cannot be injected headless.
- Showcase: the sandbox never sets `errorMessage`, so no scenario fits;
  `## Result` says so.
- `swift test` passes; the macOS app builds and launches.

## Result

Host errors now show during play as one orange line at the top centre
(`HostErrorBannerComponent`), without the debug panel. The banner has no hit
regions, so taps pass through. It is hidden once the run has ended, on the title
and settings screens, and during sandbox playback. The debug panel no longer
lists the error, and a failed next level no longer opens that panel.
`HUDRender --catalog` has two new pictures, `host-error` and `host-error-phone`.

Geometry differs from `## Scope`, approved in architecture review: reserving
`HudBar.rowWidth` alone was too narrow. Each side reserves the larger of the
left side (touch buttons or safe inset, plus padding) and the right side (safe
inset, two paddings and `HudBar.clusterWidth`). If the centre gap is at least
224 logical pixels the banner sits on the top row; otherwise it uses the full
safe width below the wand slot strip. It is always below a visible boss bar.

Evidence: the new banner test fails without the change (RED ON MAIN,
`StandardHUDTests.swift:527`). `scripts/checks.sh --quick` passed (5060 XCTests,
56 skipped; 67 Swift Testing tests), `LevelBuildFailureTests` passed 10 of 10,
and the macOS Release app built and launched headless. The `debug-panel` picture
is unchanged.

Known limits:
- The banner draws over open panels. It can cover the first rows of the
  inventory and, on a portrait canvas, the header of the sanctuary perk panel.
  Filed as `host-error-banner-panel-overlap`.
- The renderer's non-fatal CPU lighting fallback warning also shows as this
  banner until `renderer-lighting-fallback-not-host-error` lands.

Unverified:
- The banner in the running app: no headless command can set `errorMessage`, so
  the pictures are HUDRender renders. The headless cave run shows play without
  an error.
- The banner with a non-zero top safe-area inset, and its look over the
  sanctuary, perk and wand assembly panels.
- A windowed launch (denied by the session's permission mode), the iOS build,
  and a physical iPhone.
- The `--full` checks and the app-build warning gate were not run in this pass;
  `merge-goal.sh` runs the delivery checks.

Showcase: none. The sandbox never sets `errorMessage`, so no scenario fits.
