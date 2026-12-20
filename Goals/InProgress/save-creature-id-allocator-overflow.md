---
id: save-creature-id-allocator-overflow
title: Reject saves whose next creature id would wrap
status: inprogress
priority: 60
complexity: 2
track: infra
depends: [creature-pathfinding-waypoints]
blocked-by: []
areas: [persistence]
runner: claude
---

## Why
Decode and restore reject duplicate creature ids and ids not below
`nextCreatureId`, but a crafted save with `nextCreatureId` near `UInt64.max`
passes and the next spawns or splits wrap into a repeated id.

## Scope
- Fail closed with `invalidGameplayField(.nextCreatureId)` when the allocator
  could wrap, in decode and restore.
- No save format change.

## Acceptance
- A hardening test in `SaveDecodeHardeningTests` shows such a save is rejected
  and a normal save still loads.
