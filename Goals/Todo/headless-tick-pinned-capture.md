---
id: headless-tick-pinned-capture
title: Capture headless frames at an exact simulation tick
status: todo
priority: 45
complexity: 4
epic: tooling
depends: []
blocked-by: []
areas: [app-host, tooling]
runner: claude
group: ""
---

## Why

The headless host runs the simulation on a live 60 Hz timer and has no pause or
step command, so two captures cannot be pinned to the same tick. A render-only
change cannot prove before/after pixel equality and has to argue from a
same-build noise floor (`renderer-frame-resource-ring`).

## Scope

A pause-and-step or capture-at-tick option in `AppleHost/Headless/` and
`scripts/noirpx-headless`, plus its line in `docs/game-states.md`. Simulation
rules and the normal app loop do not change.

## Acceptance

- The tool reports the tick it captured, and that tick equals the requested one.
- Two captures of the same build, seed 42, at the same requested tick of the
  cave-run state differ by at most 2/255 everywhere; any wall-clock animation
  that must be excepted is named.
- Existing headless routes and their outputs are unchanged.

## Result
