---
id: app-world-frame-autoverify
title: Verify an in-app world frame without UI scripting
status: todo
priority: 26
complexity: 5
track: infra
depends: []
blocked-by: []
areas: [app-host]
group: ""
runner: claude
---

## Why

Without UI scripting an unattended pass cannot confirm that the Release app
renders a world frame: the renderer is created only after a run starts.

## Scope

An opt-in launch argument starts a run with a given seed, renders N frames,
writes the drawable to a PNG and one log line (tick, chunk count, renderer
errors), then quits. It is off by default and has no effect otherwise.

## Acceptance

- The Release binary with the argument exits 0, the PNG shows a non-black
  world, and the log has no renderer, fallback or failure text.
- A test or check shows the launch without the argument is unchanged.

## Result
