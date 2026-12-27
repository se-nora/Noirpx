---
id: beacon-run-docs-match-code
title: Correct the remaining false Beacon Run statements in the interface docs
status: planning
priority: 75
complexity: 1
track: infra
depends: []
blocked-by: []
areas: [docs-interfaces, beacon-run]
runner: claude
---

## Why

The closing pass of `ragdoll-render-layer` removed false drawing and app-control claims about Beacon Run. Other
statements in the interface docs about that run are still wrong or incomplete.

## Scope

Docs only: `docs/interfaces/host-and-input.md` and `docs/interfaces/beacon-run.md`. No source, test or behavior change.

## Acceptance

- `grep -n "runs .BeaconRun" docs/interfaces/host-and-input.md` finds nothing, and the opening names the runs the app
  does start, each checked at file:line.
- `beacon-run.md` lists every cell material that damages the player, including lava, and says lava has no hazard mark,
  checked against `BeaconRun.touchesFire`.
- `beacon-run.md` states the warden's shield, its fire, lava and acid damage, and the blood it writes, checked against
  `ChimeWarden.swift` and `BeaconRun.swift`; `git diff --stat` shows only files under `docs/`.
