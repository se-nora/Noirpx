---
id: character-dig-input
title: Wire the dig action to macOS and iOS input
status: planning
priority: 45
complexity: 5
track: noita
depends: [character-dig]
blocked-by: []
areas: [app-host, simulation-worker]
runner: claude
---

## Why

`character-dig` added `CaveRun.dig(at:)` and tested it in the simulation core, but no host calls it, so a player still cannot dig. PLAN.md pillar 2 (the player character and its tools).

## Scope

- macOS: a dig key or mouse button aims with the pointer cell, clamped by the core's flask reach, and reaches `CaveRun.dig(at:)` through a `SimulationWorker` command beside the paint commands. Follow `character-paint-input-macos` for the worker path and key choice.
- iOS: right stick or touch drag aims, same worker command (follow `character-paint-input-ios`).
- A `SandboxStep.dig` (or equivalent) so a showcase scenario can dig, plus one time-boxed scenario in `Sources/SandboxScenarios/Scenarios/` that shows the character carving through rock to reach a pocket (`character-dig` is exempt only because nothing could reach the action).
- Decide with the owner whether a dug gold cell should credit gold (today `dig` removes it without credit).
- Out of scope: recoil, knockback, dig speed or cooldown, tool tiers.

## Acceptance

- On macOS, with the dig input held on a rock cell in reach, the cell is removed within a few ticks; out of reach, sanctuary wall and body cells do nothing.
- The same on iOS (simulator evidence is enough; no device claim).
- A headless test drives the new worker command and reads the cell.
- The showcase scenario's test shows the carve happens within its time box.
- `dig` remains a plain command with `isSpellCommand = false`.
