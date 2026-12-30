---
id: spell-payload-copy-modifiers
title: Apply copy modifiers in a payload gap to that payload
status: todo
priority: 40
complexity: 5
depends: [spell-payload-modifier-application]
blocked-by: []
areas: [spell-system, sim-engine]
epic: spells-and-wands
runner: claude
refinement-costs: 2.83
refinement-costs-architect: 1.17
refinement-costs-manager: 1.66
---

## Why

Stat modifiers in the gap before a payload apply to that payload, but the copy
modifiers (`double_cast`, `multicast`, `divide_by`) are inert there: they are
neither charged nor honoured. A payload that splits on release is part of
Noita-like wand building.

## Scope

Rules:
- A ready copy modifier in the gap joins the hop's charged slots: paid and put
  on cooldown once, in slot order, at the carrier's fire. A cooling one is
  ignored. A hop that does not attach copies and charges nothing.
- `double_cast` doubles, `multicast` and `divide_by` triple; they multiply
  within a gap. No damage reduction.
- Copies fan out around the payload's normal release direction with no RNG.
  Start with offsets [0]; `double_cast` duplicates each offset `o`, `multicast`
  maps it to `o - 2, o, o + 2`, `divide_by` to `o - 1, o, o + 1`. Each unit is
  3 steps of `IntegerAngle.rotate` (about 4.2 degrees; a tuning constant)
  applied to the release velocity. A zero release velocity still spawns nothing.
- At most 9 copies per release, a named constant. A copy modifier that would
  exceed it is inert: not charged and not put on cooldown.
- Every copy carries the rest of the chain and releases once. Spawn order is
  carrier order, then copy index. Each copy plays its own cast sound.

Code: each hop gains a list of copies (`WandController.resolvePayloadChain`,
`ProjectileBlueprint`, `ProjectileEntity`, `PayloadLink`, a small `CopyModifier`
beside `StatModifier`), and the release loop in `Simulation` spawns more than one
payload. No save, digest or snapshot format change. A wand that already holds a
copy modifier in a gap fires differently, so this is a rules change: bump
`SaveCodec.rulesVersion` once, as other deterministic rule changes do.

Out of scope: `draw_many` in a gap, the depth cap, recipes, costs and balance,
the carrier's own copy offsets and jitter (`spell-carrier-copy-cap` covers its
missing cap), and creature casters.

## Acceptance

- [ ] In the gap before a payload, `double_cast` releases 2 and `multicast` and
      `divide_by` release 3 copies of that payload, at hop 1 and at hop 2, and
      only that hop's payload changes.
- [ ] Release directions match exact expected values for trigger, bounce, timer
      and expiry releases; `multicast` and `divide_by` fans are symmetric about
      the uncopied direction within rounding.
- [ ] Two `multicast` in one gap release 9; a third copy modifier there is
      inert, uncharged and not on cooldown.
- [ ] With non-zero test costs, mana and cooldown of a gap copy modifier are
      charged once per fire whatever the copy count; a cooling modifier and a
      hop that does not attach add no copies and no charge.
- [ ] Stat modifiers in the same gap apply to every copy.
- [ ] `draw_many` in a gap stays inert (the pinned test
      `testCopyModifiersAndDrawManyInAGapAreInert` narrows to it).
- [ ] The wand's RNG state equals that of the same layout with an inert modifier
      in the gap, and two runs with the same seed and inputs give identical
      digests.
- [ ] `SaveCodec.rulesVersion` is bumped, and the other payload tests pass
      unmodified apart from version literals.
- [ ] `docs/interfaces/spells-crafting.md` ("Payload modifiers") states the
      behaviour.
- [ ] A showcase scenario shows a payload splitting within its time box.
