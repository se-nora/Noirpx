---
id: level-build-indicator
title: Show that the next level is being built
status: planning
priority: 25
complexity: 3
track: noita
depends: [creature-boss-encounters]
blocked-by: []
areas: [app-host, hud]
runner: claude
---

## Why

Level 8 places a boss arena and takes up to about 4.7 s to build on the
development Mac; iPhone is unmeasured. Nothing may tell the player the game is
still working.

## Scope

A visible indication while a level is being built (sanctuary exit, next level
without a sanctuary, run start), using the build progress the worker already
reports. Out of scope: making generation faster.

## Acceptance

- A host test: the indication is published while a level builds and clears on
  success and on failure.
- A headless capture shows it on the way into level 8.
- The build time is measured again and recorded; physical-iPhone timing stays
  unclaimed until the owner asks for a device run.

## Result

Not started.
