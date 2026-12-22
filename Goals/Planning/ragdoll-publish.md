---
id: ragdoll-publish
title: Character rig in CaveRun and StreamedRun, published and interpolated
status: planning
priority: 9
complexity: 7
track: noita
depends: [witch-pose]
blocked-by: []
areas: [character, rendering]
runner: claude
group: ""
---

## Why

The player is not in `RenderFrame`; it is a flat block drawn in the material layer (MaterialPassCPU.swift:49-51,
102-110, copy in FixturePixels.swift:231-252) and hazard contrast marks depend on it. This goal puts the rig
into the simulation and the published frame. It supersedes `player-sprite-render-interpolation`.

## Scope

- Own the rig in both `CaveRun` (CaveRun.swift:12, 886) and `StreamedRun` (StreamedRun.swift:81, 273); step it
  after `character.advance`, after the material tick.
- Build the collision closure `ragdoll-core` takes, one per run type: `CaveRun` from the material alone;
  `StreamedRun` also reports a non-resident chunk as blocked (raw reads return empty there, and `isResident` is
  false everywhere in a non-streamed world, so the two cannot share one). Copy joint values into the frame; keeping
  the body's own array makes the next step allocate.
- While alive the root is pinned to the 5x9 box; the box stays authoritative for damage, pickups and knockback.
  Limbs, hat, hair and hem are secondary motion.
- New `RenderFrame` field: joints (Q8), flags (hat worn, wand held, facing). Per-joint interpolation through
  `EntityInterpolation.blendedPoint`, teleport check on the root only.
- Remove both block draws in the same change (hard cutover) and re-anchor the hazard contrast marks to the box.
- Cosmetic state stays out of `sessionDigest` and both save codecs (like the jump buffer); document this.

## Acceptance

- The block draws are gone (grep clean); hazard marks still appear at the same cells (existing tests unmodified).
- The rig is published and interpolated across ticks in both run types; the box and every existing digest are unchanged
  (replay hashes byte-identical to before).
- In a streamed run a joint stops at a non-resident chunk (test).
- Showcase scenario: the witch walks, steps up and jumps; its rendered MP4 path is part of the QA evidence.

## Open point for this refinement

The body is first drawn by `ragdoll-render-layer`, which depends on this goal. Removing the block draws here would
leave the player invisible between the two merges and the showcase without a witch. Either move the removal to
`ragdoll-render-layer` or draw something from the joints here.
