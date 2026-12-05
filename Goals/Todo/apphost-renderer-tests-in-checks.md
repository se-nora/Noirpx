---
id: apphost-renderer-tests-in-checks
title: Run the Metal renderer test in the routine checks
status: todo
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

## Scope

`scripts/checks.sh` runs `AppleHostTests/MetalRendererTests` through
`xcodebuild test` in Release (`ENABLE_TESTABILITY=YES`) and records its time.

## Acceptance

- The checks fail when the app shader is deliberately broken and pass on main.
- The added wall time is recorded.

## Result
