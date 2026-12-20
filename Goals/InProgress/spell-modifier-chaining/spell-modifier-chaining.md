---
id: spell-modifier-chaining
title: Spell modifier chaining
status: inprogress
priority: 35
complexity: 2
track: noita
depends: [spell-modifier-payloads, spell-modifier-divide-by]
blocked-by: []
areas: [spell-system]
group: spell-modifier-chaining
runner: claude
---

## Why

`Spell.isModifier` exists but full chaining logic is incomplete. Modifier chaining (Damage Plus → Trigger → Spark Bolt) is the core emergent gameplay loop of Noita-like wand editing. The stat modifier foundation (`spell-modifier-core-effects`) and multicast (`spell-modifier-multicast`) are already landed. The missing pieces are payload spells (Trigger/Timer/Death) and slot-sequence modifiers (DrawMany/DivideBy). This parent goal organizes the four children that complete chaining.

## Scope

Orchestrates four independently deliverable sub-goals:
- `spell-modifier-payloads`: Trigger/Timer/Death spells that carry a payload blueprint and resolve it on impact/timer/death (single-level lookahead).
- `spell-modifier-divide-by`: DivideBy modifier that splits a carrier into several copies fanned out on cast.
- `spell-modifier-nested-payloads`: Transitive payload resolution — a payload spell can itself carry a payload (Trigger → Trigger → Spark Bolt), bounded by `maxPayloadDepth = 2`.
- `spell-modifier-draw-many`: DrawMany consumes N following slots in one cast so modifiers drawn apply to spells drawn after them.

No code changes in this parent goal; delivery is the merge of the sub-goals.

Out of scope: wand UI, sanctuary integration, character recoil application, copy-multicast beyond N=3 (hard cap), true multi-slot multicast (follow-up goal `spell-multicast-consume-slots`, depends on `spell-modifier-draw-many`).

## Acceptance

- [ ] All four sub-goals merged (`spell-modifier-payloads`, `spell-modifier-divide-by`, `spell-modifier-nested-payloads`, `spell-modifier-draw-many`)
- [ ] Deterministic replay across chained modifiers: same seed + wand + inputs = bit-identical resolution (covered per-child, verified once at parent level)
- [ ] No presentation-layer mutation of simulation state
- [ ] `swift test --parallel -c release` passes on final integration