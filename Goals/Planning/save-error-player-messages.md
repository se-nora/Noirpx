---
id: save-error-player-messages
title: Load and save errors read as short player-facing messages
status: planning
priority: 30
track: noita
depends: [run-load-transition]
blocked-by: []
areas: [app-host, ui]
runner: claude
---

## Why

PLAN.md pillar 4 (run structure and saves). `run-load-transition` made load
and save errors visible on the title and pause screens, but a damaged save
shows the raw system text "Failed to load run from slot 1: The operation
couldn?t be completed. (SimulationCore.SaveError error 19.)": a type name, an
error code, and the bitmap font drawing the typographic apostrophe as "?".

## Scope

- Map `SaveError`, `SaveStoreError` and `RunSaveRefusal` cases to short
  player-facing messages for the status-error line (GameModel, AppleHost).
- Make the HUD bitmap font draw or normalize typographic punctuation (’ “ ”)
  instead of "?".
- Out of scope: marking or deleting damaged slots (`save-corrupted-handling`),
  the save format.

## Acceptance

- A draft for the refinement pass: Continue on a damaged save shows a short
  message with no type names, error codes or "?" substitutions; refused and
  failed saves keep their readable messages; layout tests still pass.

## Result

Written at delivery.
