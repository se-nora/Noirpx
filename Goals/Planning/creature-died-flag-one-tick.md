---
id: creature-died-flag-one-tick
title: A creature reports that it died for one tick only
status: planning
priority: 40
complexity: 6
track: noita
depends: [creature-oneshot-animation-phase]
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

In a cave run `diedThisTick` appears to stay true on a dead creature (`Creature.advance` returns
before clearing it), so anything that reacts to it, such as the blood emitters, repeats for as long
as the corpse is listed. The sprite pass no longer depends on the flag.

## Scope

- Confirm with a failing test, then make the flag true for the death tick only.
- Design question to settle first: the change may move saves, digests and scenario fingerprints.

## Acceptance

- To be fixed by refinement.

## Result
