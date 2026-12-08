---
id: showcase-legacy-scenario-merge
title: Move TestAnimationRenderer scenarios onto SandboxScenario
status: inprogress
priority: 40
track: feature
runner: claude
complexity: 4
depends: [sandbox-showcase-mode]
blocked-by: []
areas: [tooling]
---

## Why

There should be one scenario abstraction, not two parallel ones:
`TestAnimationRenderer` still has its own `Scenario` model next to
`SandboxScenario`.

## Scope

- Migrate the legacy built-in and custom JSON scenarios still worth keeping, or
  delete them with a stated reason.
- Remove the old `Scenario`, `AutoPolicy` and `BuiltInScenario` types.
- Retire `TestAnimationRenderer` if `CaptureComparison` fully replaces it.
- Update tests and docs.

## Acceptance

- A grep finds no references to the removed types outside history.
- Every legacy scenario id is listed as migrated or removed, with a reason.
- The renderer tests pass or are replaced with equivalent coverage.
- `scripts/checks.sh --quick` passes.
