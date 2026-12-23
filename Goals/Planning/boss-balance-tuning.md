---
id: boss-balance-tuning
title: Tune the boss fight and keep its reward from being lost
status: planning
priority: 32
complexity: 4
track: noita
depends: [creature-boss-encounters]
blocked-by: []
areas: [entities, sim-rules]
runner: claude
---

## Why

The Facet Regent is only shown to be killable; its numbers are untuned.

- Two 140-power explosion recipes kill the 240 HP boss.
- A phase change restarts the pattern with a recovery, so hits at least every
  28 ticks can mean adds never appear.
- A player who falls into the exit band after the kill can leave without the
  reward.
- With 24 wand parts carried, a kill from the exit band loses the core part.

## Scope

Measure fight length and damage taken across starting and crafted wands, then
adjust health, blast damage, attack timing and phase handling, and make the
reward reach the player on both loss paths. A change to the saved boss values
follows the save format's compatibility policy.

Owner decision needed before this moves to Todo: how long the fight should last
and how hard it should be.

## Acceptance

- Tests: no two explosion recipes kill the boss from full health, and steady
  fire still meets a summon.
- Tests: neither loss path loses the reward.
- The `boss-facet-regent` showcase and its fingerprint are updated.

## Result

Not started.
