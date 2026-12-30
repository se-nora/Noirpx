---
id: spell-carrier-copy-cap
title: Cap stacked copy modifiers at 9 copies per fired spell
status: todo
priority: 35
complexity: 3
epic: spells-and-wands
depends: [spell-payload-copy-modifiers]
blocked-by: []
areas: [spell-system]
runner: claude
refinement-costs: 1.81
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.46
---

## Why

`multicast`, `double_cast` and `divide_by` cost 0 mana, have no cooldown and
multiply without a limit. In `WandController` (`fireSlot`, `applyModifier`),
seven `multicast` and one spell in an 8-slot wand make 2187 projectiles from one
cast, and `Simulation` has no projectile limit. After this change one fired
spell makes at most 9 projectiles from copy modifiers. This serves the spell
system in PLAN.md.

## Scope

- Use the same named constant (9) that spell-payload-copy-modifiers adds for
  payload copies, so the two limits cannot drift.
- Modifiers apply in queue order. A copy modifier that would take the count
  above 9 is inert: it makes no copies, draws no random numbers and leaves the
  aim offsets already set by an earlier modifier. Its cost and cooldown are 0
  today, so nothing is charged. The modifier queue still empties.
- The limit is per fired spell. `draw_many` and chain casts fire separate
  spells, each with its own limit. The always-cast firebolt stays extra.
- The rule lives in `WandController`, so Cave Run and the streamed run both get
  it.
- `SaveCodec.rulesVersion` moves. No save layout change. No measurement is
  needed: 9 is already the settled limit.

Out of scope: a total projectile limit in `Simulation`, changes to modifier
cost or cooldown, payload copies.

## Acceptance

- [ ] A test: a full 8-slot wand of `multicast` and one spell fires exactly 9
      projectiles from that spell.
- [ ] A test with mixed modifiers: a skipped `multicast` draws no random
      numbers, and a later `double_cast` that still fits applies (for example
      `multicast`, `double_cast`, `multicast`, `double_cast` on one spell; the
      test states the expected count).
- [ ] Stacks of at most 9 copies behave as before: existing
      `ModifierSpellTests` and `PayloadModifierTests` pass unchanged.
- [ ] Replay, save/restore with queued modifiers and different worker counts
      give the same digest.
- [ ] A time-boxed showcase scenario with a stacked wand, and a test that one
      cast fires 9 projectiles within the time box. Its fingerprint is
      recorded and the MP4 path is in the QA evidence.
- [ ] Zero new warnings.

## Result

Written at delivery.
