---
id: player-sprite-render-interpolation
title: Draw the player sprite between tick positions
status: planning
priority: 23
complexity: 5
track: noita
depends: [entity-render-interpolation]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

entity-render-interpolation moved creatures and projectiles with the camera's alpha, but the player
sprite is drawn in the material layer from the current tick's camera target
(`Sources/GamePresentation/MaterialPassCPU.swift`). The camera glides toward the player while the
player jumps a whole tick, so the player is the one thing that jitters beside smoothly moving
creatures.

## Scope

- Draw the player sprite with the same previous frame and alpha the camera uses.
- A new run or a teleport draws the sprite at the current position, with no blend from the old one.
- The pass watches the running app and records how creature and projectile motion looks against the
  player (camera-subpixel-follow also requires watching the app).
- Out of scope: projectile spawn points and entity lights (projectile-origin-and-light-interpolation).

## Acceptance

- A headless test moves the player 4 cells per tick and, at alpha 0.5, finds the sprite at the
  midpoint between the two tick positions.
- At alpha 1 the layers match today's output byte for byte.
- A test shows the player's screen position stays consistent while the camera follows, at alphas 0
  to 1.
- A new run and a teleport draw the sprite at the current position at every alpha.
- `scripts/checks.sh --full` passes.

## Result
