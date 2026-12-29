---
id: spell-impact-effects
title: Every magic impact effect has a purpose
status: planning
priority: 39
complexity: 7
track: noita
depends: [projectile-impact-light-publication]
blocked-by: []
areas: [sim-rules, spells, rendering]
runner: claude
---

## Why

Owner rule (2026-12-29): effects are welcome, but none may be without effect. A magic effect gives
light, adds heat, takes heat away or does whatever fits its type. Serves PLAN.md pillars 2 and 6.

## Scope

- List every spell with what its impact does today (footprint material, blast, digging) and what its
  visual effect does.
- Give each magic type a purpose that fits it, for example fire and lava add heat and can ignite,
  ice takes heat away, water wets and cools, every glowing effect lights its surroundings.
- A particle that does more than give light is simulation state.
- Refinement proposes the per-spell table and asks the owner where the purpose of a type is unclear.

## Acceptance

- Every spell that shows an impact effect has a row in the table naming its purpose.
- A test per purpose shows the effect on the world or on the light (for example ice lowers the heat
  of nearby cells).
- Same-seed replay is identical and saved runs restore the same state.
- Showcase: impacts of at least a heating and a cooling spell; its MP4 path is part of the QA
  evidence.

## Result
