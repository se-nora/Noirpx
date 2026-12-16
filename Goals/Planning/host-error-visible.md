---
id: host-error-visible
title: Host errors are readable without the debug panel
status: planning
priority: 40
track: infra
depends: [level-request-failure-fail-closed]
blocked-by: []
areas: [app-host, hud]
---

## Why

The host error message is drawn only inside the debug panel. A failed next-level
build opens that panel to be seen, and other errors stay hidden until the player
opens it.

## Scope

- Design where a run-ending or host error appears for a player, and add its UI
  catalog entry.

## Acceptance

- An error message is visible during play with the debug panel closed, shown in
  a UI catalog picture.
