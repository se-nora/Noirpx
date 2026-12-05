---
id: apphost-renderer-tests-in-checks
title: Run the Metal renderer test in the routine checks
status: inprogress
priority: 25
complexity: 3
track: infra
depends: [surface-light-penetration-soft-shadows]
blocked-by: []
areas: [test]
group: ""
runner: claude
---

## Why

The app's Metal shader compiles only at run time and has broken only in Release
before. `AppleHostTests/MetalRendererTests` guards against that, but
`scripts/checks.sh` never runs it.

Because nothing runs it, it has rotted: on `main`
`testRendererDrawsLitFrameWithoutErrors` fails with "The frame did not reach
the lighting pass" (`litFrames` stays 0 after one `renderer.draw(in:)`), and
it failed the same way before `one-metal-hud` merged.

## Scope

- Find why one `draw(in:)` of the test never reaches the lighting pass, and
  fix the test or `AppleHost/MetalRenderer.swift` at the root.
- `scripts/checks.sh` runs `AppleHostTests/MetalRendererTests` through
`xcodebuild test` in Release (`ENABLE_TESTABILITY=YES`) and records its time.

## Acceptance

- `xcodebuild ... test -only-testing:AppleHostTests/MetalRendererTests`
  passes on the branch; `swift test` passes.
- A Release build of the macOS app still renders lit frames.
- The checks fail when the app shader is deliberately broken and pass on main.
- The added wall time is recorded.

## Result

Root cause: the test, not the renderer. `61fa55d2` (later the same day as the
test) made the loading screen stay up until `GameModel.update(at:)` sees the
run's first frame. The test never called `update`, so `loadingProgress` stayed
set and `MetalRenderer.draw(in:)` correctly drew the loading screen, never the
lighting pass. The test now drives the model like the app does (`HostView`
wires `onUpdate` to `update(at:)`): it calls `update` while waiting for the
first frame, asserts the loading screen is gone, and passes
`onUpdate: { gameModel.update(at: $0) }` to the renderer.

`scripts/checks.sh --full` gains the step `MetalRendererTests macOS Release`
(`xcodebuild -configuration Release ENABLE_TESTABILITY=YES test
-only-testing:AppleHostTests/MetalRendererTests`, `DerivedData/mac-release`).
README.md and PLAN.md describe it.

Evidence (local M3 Mac):
- Before the fix the test failed on the branch base exactly as reported
  (`litFrames` 0); after it, it passes (Debug and Release).
- `checks.sh --full`: all steps pass; total 473 s; `swift test` 442 s; the new
  step 12 s warm. A cold Release build plus test run took about 146 s.
- Negative check: a syntax error inserted into the app fragment shader makes
  the new step fail (`onError` carries the shader compile error, and
  `litFrames` is 0); the change was reverted, not committed.
- A plain Release build of the app started a run and rendered a lit cave
  (surface light shafts and soft shadows visible); the instance was closed.
- The whole `AppleHostTests` target in Release: 165 of 166 pass. The failure is
  `AudioEngineTests.testInterruptionHandlerNoDeadlock`, a wall-clock bound
  (1.34 ms against 1 ms), so the routine step runs only `MetalRendererTests`
  rather than the target.
