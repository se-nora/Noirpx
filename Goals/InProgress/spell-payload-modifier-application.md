---
id: spell-payload-modifier-application
title: Apply stat modifiers in a payload gap to that payload
status: inprogress
priority: 33
complexity: 5
track: noita
depends: [spell-modifier-nested-payloads]
blocked-by: []
areas: [spell-system]
runner: claude
---

## Why

`spell-modifier-nested-payloads` skips every non-payload modifier that stands in
the gap before a payload spell (for example `damage_plus` between a `trigger`
and its payload): it is neither applied nor queued
(`testNonPayloadModifierInAGapIsSkipped`). Only the carrier receives the
modifiers in front of it, so the Noita loop "Damage Plus -> Trigger -> Spark Bolt"
works only for the carrier's damage. Applying a gap's stat modifiers to the
payload it precedes closes that gap in wand building.

## Scope

- In `WandController.resolvePayloadChain`, the stat modifiers in the gap before
  a payload (not the payload modifier that becomes its trigger) are applied to
  that payload's blueprint, using the same `applyModifier` rules the carrier
  uses, so a payload's blueprint is no longer always the plain registry entry.
- The payload link carries the modified blueprint (or the modifier list) to
  `Simulation`; the session-only rule stands (nothing in `ProjectileSnapshot`,
  saves or the digest), and payloads still draw no RNG.
- Update `docs/interfaces/spells-crafting.md`, where it says gap modifiers are
  skipped.
- Strengthen `testTruncationFallbacks` check (a) in `NestedPayloadTests` so it
  proves the sequence reached and skipped slot 4.
- Showcase: update `nested-payload-chain` or add one scenario where a stat
  modifier visibly changes a payload; the MP4 path goes in the QA evidence.

Out of scope: the depth cap value, perk-driven depth, draw-many edge cases.

## Acceptance

- [ ] A stat modifier in the gap before a payload changes that payload's
      blueprint (a test per modifier kind used) and leaves the carrier and
      other payloads unchanged.
- [ ] A payload modifier in the gap still becomes the payload's own trigger and
      its slot cost and cooldown are still charged at the carrier's fire.
- [ ] Mana and cooldown for the applied modifiers are charged exactly once, in
      slot order, at the carrier's fire.
- [ ] Deterministic replay of a chain with modified payloads is bit-identical,
      with no extra RNG draws.
- [ ] Existing payload, draw-many and nested-payload tests stay green.
- [ ] No presentation-layer mutation of simulation state.
