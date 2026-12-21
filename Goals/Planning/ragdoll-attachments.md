---
id: ragdoll-attachments
title: Hat and wand as separate bodies that detach
status: planning
priority: 60
complexity: 7
track: noita
depends: [ragdoll-publish, player-knockback]
blocked-by: []
areas: [character, sim-rules, persistence-core]
runner: claude
group: ""
---

## Why

Decision 1 (Nora): does a dropped wand stop casting until picked up? Default: visual only.

The hat and wand are separate entities so they can be blown off, knocked away and picked up. This is where the
ragdoll first affects the simulation, so it enters `sessionDigest` (CaveRun.swift:671-688) and both saves
(`SaveCodec` rulesVersion 32; `StreamedRunCodec` characterByteCount 35).

## Scope

- Hat: worn or free; free state is a body with its own joints (base, front, back, tip) that collides and rests.
- Wand: held or free; whether a free wand stops casting until picked up is decision 1.
- Triggers: knockback, explosions, wind, hits. Pickup reuses `creature-carried-wand-drop` if the wand drops.
- Digest and both codecs include the attachment state and rig; bump `rulesVersion`; wire into CaveRun and StreamedRun.

## Acceptance

- Replay and save/load round trips reproduce identical attachment state.
- Existing saves migrate or are rejected per the project rule for `rulesVersion` bumps.
- A free hat comes to rest on the ground and does not sink into cells.
- Showcase scenario: an explosion blows the hat off; rendered MP4 path is part of the QA evidence.
