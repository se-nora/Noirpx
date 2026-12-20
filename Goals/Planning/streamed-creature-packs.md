---
id: streamed-creature-packs
title: Group streamed creatures into packs
status: planning
priority: 42
complexity: 5
track: noita
depends: [creature-factions-and-packs]
blocked-by: []
areas: [entities, streaming]
runner: claude
---

## Why
Pack alerts need a pack id, but streamed creatures spawn without one, so a hit streamed creature never alerts its neighbours in real runs.

## Scope
Assign pack ids to creatures spawned together by the streamed spawn ecology (one pack per spawn group), keep the assignment deterministic and independent of chunk load order, and carry the id through streamed save and resume if it is not derivable. Decide and record in PLAN.md whether the streamed save format needs a change. Out of scope: morale, ranged infighting, new species.

## Acceptance
- Creatures spawned in the same group share a pack id and alert each other when one is hit; creatures of different groups do not.
- Pack assignment is identical for the same seed regardless of the order chunks stream in.
- Existing streamed save fixtures load unchanged unless a format change is recorded in docs/interfaces/save-format.md.
