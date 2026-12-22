---
id: ragdoll-death-summary-delay
title: The death summary waits for the collapse
status: todo
priority: 9
complexity: 6
track: noita
depends: [ragdoll-death-collapse]
blocked-by: []
areas: [app-host, simulation-worker, host, hud, rendering, renderer]
runner: claude
group: ragdoll-death-takeover
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the app switches to the death screen on the first died
bundle, which pauses the worker (GameModel.swift:2059-2076, 2172-2177) and draws a scrim and centred panel over
the witch (HUDLayout.swift:954). The collapse would never be seen.

## Scope

- The app stays on the playing screen until the collapse reports finished (at most 120 steps, 2 seconds), then
  moves to the death screen once, as now. No skip key; the panel stays where it is.
- Worker: a dead Cave Run already advances only the body. A dead streamed run calls the body-only step, so its
  world stays frozen (the hold at SimulationWorker.swift:1246-1248), publishes until finished, then holds. Dead
  steps take no wand, cast or paint input; the replay record order is unchanged. Saves are still deleted on the
  death step.
- The summary is withheld through `DisplayListState` (default: visible), because `DeathSummaryComponent` tests the
  outcome, not the screen (GameUI.swift). Add the withheld state to `UICatalog`.
- Toggles that test only `appScreen == .playing` (inventory, material picker, debug panel) also test the outcome.
- Joint interpolation after death has its own step counter and alpha: the world tick is frozen, so the tick pair
  in `CameraController` and `EntityInterpolation` never advances.
- A blast flash fades by the world tick (RenderFrameBuilder.swift); it must not stay lit through the collapse.
- The `new_best` stinger compares best depth when the death screen appears (MusicMomentDetector.swift); carry the
  value from before the death to that later frame.
- Update the streamed host test that pins a single died publish, and `docs/interfaces/world-streaming.md`,
  `docs/interfaces/hud.md` and `docs/game-states.md`.
- Non-goals: the session-best latch (`session-best-death-latch`, same code lines), a richer summary screen.

## Acceptance

- AppleHostTests, Cave Run and streamed run: after death `appScreen` stays `.playing` and the display list has no
  summary until the collapse finishes; then it becomes `.died` exactly once.
- The streamed world tick does not change during the collapse.
- Saves are deleted on the death step: quitting mid-collapse leaves no loadable slot for that run.
- Pause, resume and Restart work mid-collapse; inventory, material picker and debug toggles do nothing.
- A new best depth plays `new_best`; otherwise `death` plays.
- A unit test shows joints interpolated between two collapse steps at a fractional alpha.
- After a death by blast no flash stays lit while the body falls.
- `scripts/noirpx-headless goto died` and `goto streamed-died` pass; captures mid-collapse (body visible, no
  panel) and at the summary are part of the QA evidence.
- No new showcase scenario: sandbox playback never opens a death screen; `ragdoll-death-collapse` shows the fall.
