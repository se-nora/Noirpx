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

Written at delivery.
