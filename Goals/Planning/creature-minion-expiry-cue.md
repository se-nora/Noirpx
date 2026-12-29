---
id: creature-minion-expiry-cue
title: Show when a minion is about to expire
status: planning
priority: 80
complexity: 4
track: noita
depends: [creature-summoner-cave-placement]
blocked-by: []
areas: [rendering, entities]
runner: claude
---

## Why

A called minion vanishes into remains without warning, so the player cannot
tell expiry from a death they missed, or decide to wait it out.

## Scope

Give a minion a visible cue, such as a flicker or fade, over roughly its last
60 ticks, derived from published creature state. Presentation only: expiry
timing, digests and saves do not change. Show it in the
`summoner-calls-minions` showcase.

## Acceptance

- To be fixed by refinement.

## Result
