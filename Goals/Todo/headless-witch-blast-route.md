---
id: headless-witch-blast-route
runner: claude
title: Headless route that blows the witch's hat off
status: todo
priority: 40
complexity: 4
track: tooling
depends: [ragdoll-hat-detach]
blocked-by: []
areas: [tooling, app-host]
---

## Why

`ragdoll-hat-detach` merged without the free hat being seen in the running app. Two blasts in the streamed attempt
missed the witch and no route in `scripts/headless-states/` aims one at her. `ragdoll-wand-detach` needs the same
evidence.

## Scope

- A route `scripts/headless-states/witch-hat-off.script` that starts a fixed-seed streamed run, uses the existing
  Explosion brush within reach of her body, and captures at a zoom where the hat is readable.
- If the pointer cannot be aimed at her reliably, a headless-only command that places the blast relative to her.
- The `state` output says whether the hat is worn or free.
- The route is listed in `docs/game-states.md`.
- Non-goals: simulation rules, blast damage, hat visibility, tick-pinned capture (`headless-tick-pinned-capture`).

## Acceptance

- `scripts/noirpx-headless goto witch-hat-off` succeeds three times in a row, and `state` reports the hat free.
- Its PNG shows her bareheaded with the hat apart from her (opened and described in `## Result`).
- After walking to the hat, `state` reports it worn before 1800 ticks have passed, with a second PNG.
- `HeadlessStateRouteTests` covers the route; replay goldens and scenario fingerprints are unchanged.

## Result

Written at delivery.
