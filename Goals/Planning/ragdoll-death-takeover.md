---
id: ragdoll-death-takeover
title: Death hands the body to the ragdoll
status: planning
priority: 64
complexity: 5
track: noita
depends: [ragdoll-publish]
blocked-by: []
areas: [character, rendering]
runner: claude
group: ""
---

## Why

Decision 2 (Nora): does the world keep simulating after death? Default: presentation only.

Death ends the tick at once and the run freezes (CaveRun.swift:834-843), so a death ragdoll cannot be
authoritative. Decision 2 (does the world keep simulating after death) picks between a presentation-only
takeover and a rule change.

## Scope

- On death, the rig is released from the box pinning and collapses under its own physics.
- Presentation-only unless decision 2 allows the world to keep advancing.
- Blend from the animated pose into the ragdoll over a fixed number of ticks.

## Acceptance

- Death plays a collapse that settles on the ground; replay hashes are unchanged if presentation-only.
- Showcase scenario: death by hazard; rendered MP4 path is part of the QA evidence.
