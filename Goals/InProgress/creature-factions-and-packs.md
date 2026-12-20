---
id: creature-factions-and-packs
title: Factions, infighting, pack alerts, and morale
status: inprogress
priority: 39
complexity: 7
track: noita
depends: [creature-species-framework, creature-pathfinding-unblock]
blocked-by: []
areas: [entities]
runner: claude
---

## Why
Noita creatures belong to factions and fight each other; packs retaliate together, and some wildlife is neutral until provoked. Noirpx creatures only know the player.

## Scope
Add a faction id and a relation matrix (hostile, neutral, allied), pack and group ids, alert propagation when a member is attacked, and morale rules (flee at low health, enrage on ally death). Include neutral wildlife and at least two mutually hostile factions. Creature-vs-creature damage uses the same damage/status path as player damage.

Default relations between species, without any faction setup: different species attack each other on proximity, creatures of the same species do not. Friendly fire stays a separate setting.

## Acceptance
- Two hostile factions fight when placed in range; same-faction creatures do not damage each other unless friendly fire is enabled. - Attacking one pack member alerts nearby allies within a radius; a neutral creature ignores the player until attacked. - Low-health morale causes retreat for cowardly species and enrage for aggressive species. - Pack fights replay identically and do not stall the tick loop.
- Two creatures of different species fight on proximity under the default relations; two of the same species do not.
