---
id: streamed-run-flask
title: Flask in the streamed run
status: inprogress
priority: 19
complexity: 6
runner: claude
track: noita
depends: [world-continuous-descent]
blocked-by: []
areas: [sim-rules, persistence-core, app-host, hud]
---

## Why
Cave Run's flask (collect material, pour it) is missing from the continuous world, so a streamed run cannot carry liquids between depths.

## Scope
Collect and pour in the streamed run under Cave Run's rules, with the same input on macOS and iOS, shown in the HUD and saved with the run.

## Acceptance
- A test collects and pours in a streamed run under Cave Run rules.
- The HUD shows the flask.
- Flask contents are equal after save and load; older saves are refused if the format changes, and docs/interfaces/save-format.md says so.
