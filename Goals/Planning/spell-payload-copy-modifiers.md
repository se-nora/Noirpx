---
id: spell-payload-copy-modifiers
title: Apply copy modifiers in a payload gap to that payload
status: planning
priority: 40
depends: [spell-payload-modifier-application]
blocked-by: []
areas: [spell-system]
track: noita
runner: claude
---

## Why

Stat modifiers in the gap before a payload apply to that payload, but the copy
modifiers (`double_cast`, `multicast`, `divide_by`) are inert there: they are
neither charged nor honoured. A payload that splits on release is part of
Noita-like wand building.

## Scope

- Decide how a released payload multiplies: copy count, spread and angle offsets
  at the release point, and whether the draws come from a new seeded stream or
  stay deterministic without RNG (payloads draw none today).
- Charge the copy modifiers once, in slot order, at the carrier's fire.
- Bound the number of projectiles one carrier can release.

Out of scope: `draw_many` in a gap, the depth cap, recipes and balance.

## Acceptance

- [ ] A copy modifier in the gap before a payload releases the decided number of
      copies of that payload only, at every chain hop.
- [ ] Mana and cooldown are charged exactly once at the carrier's fire.
- [ ] Deterministic replay of such a chain is bit-identical.
