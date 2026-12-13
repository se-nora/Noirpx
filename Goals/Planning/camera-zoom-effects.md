---
id: camera-zoom-effects
title: Decide and implement camera zoom, or remove it
status: planning
priority: 20
complexity: 5
track: noita
depends: [rendering-pipeline-foundation]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

The rendering pipeline parent goal lists zoom, but `startZoomAnimation` has no caller, the
projection ignores `zoom` and the frame builder always publishes 1.0.

## Scope

- Decide whether zoom is wanted on an integer pixel grid and which events use it.
- Either apply it in the projection with those triggers, or delete the unused zoom code, including
  the unused `zoom` value carried by the camera event queue in `GameModel`.

## Acceptance

- The decision and its reason are recorded in PLAN.md.
- If kept: a test shows each trigger changes the projected view and returns to 1.0.
- If removed: no zoom symbol remains and `scripts/checks.sh <worktree> --full` passes.

## Result
