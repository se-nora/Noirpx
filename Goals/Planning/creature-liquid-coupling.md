---
id: creature-liquid-coupling
title: Creatures pushed by liquid currents
status: planning
priority: 55
complexity: 5
track: noita
depends: [character-liquid-coupling]
blocked-by: []
areas: [creature, sim-rules]
runner: claude
---

## Why

Only the player is pushed by liquid currents after `character-liquid-coupling`; creatures standing or flying in the same current ignore it, which breaks the shared-world feel of PLAN.md pillar 1. The drag formula and the snapshot query already exist.

## Scope

- Apply the same drag (flow times 64/256, clamp 4 quarter-cells per tick per axis) to non-grounded creatures through one shared helper rather than a copy of the character code; read only the snapshot argument and add no RNG.
- Decide whether flying creatures are excluded and say so in the interface doc.
- Save compatibility: bump `SaveCodec.rulesVersion` if creature state changes; keep any carry unsaved and cleared on load as the character does.
- Ideally lands after `liquid-flow-subchunk-resolution`, but does not depend on it.

## Acceptance

- A test shows an airborne creature moves with the flow and a grounded one does not.
- Replay digests agree between scan and phased workers; goldens that move are re-recorded with the reason.
- A showcase scenario shows a creature carried by a current.

## Result
