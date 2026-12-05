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
