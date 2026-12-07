---
id: headless-capture
title: Run the macOS app headless with injected input and captures
status: todo
priority: 5
complexity: 7
track: infra
depends: []
blocked-by: [held by an attended interactive session in agent/headless-capture - do not dispatch]
areas: [app-host]
group: ""
runner: claude
---

## Why

Unattended passes need visual proof while the Mac is locked. The window-based
check needs a visible app, and the CLI renderers use a different drawing path.

## Scope

`Noirpx --headless` runs the same binary, host view, renderer and input
handlers with no window on screen. It takes a command script or a socket
session (click, move, drag, keys, UI listing, capture, record) and writes PNG,
MP4, trace and manifest files. It never touches the player's saves, settings or
audio device.

## Acceptance

- Title, pause, settings, inventory and an in-run world frame are captured
  from clicks and keys, without any window appearing or taking focus.
- An unknown command or bad argument fails with a non-zero exit.
- The manifest records per capture whether the screen was locked.
- Launch without `--headless` is unchanged.
